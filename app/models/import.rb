# A file imported into a new or existing table, from its preview to its report.
#
#   upload   keeps the file after the cheap checks (Import::Source.check),
#            in the request; nothing else is read there.
#   read!    in the background (ImportReadJob): reads the file once, as a
#            stream with every limit enforced (Import::Source), keeping the
#            first rows for the preview and a guess per column
#            (Import::Guess); nothing is created yet.
#   change   the member's choices on the preview: which row is the header,
#            the primary field, the table's name, and each column's name,
#            type, date format, or that it is skipped.
#   start!   makes the table and its fields (Page.add_table, Fields::Shape)
#            and a BulkTask of kind "import" (Import::Run) that adds the rows
#            through Rows::Write in chunks, in the background.
#   cancel!  asks the task to stop; it removes the table it made.
#
# A value its field refuses is left blank, and the cell is listed in the
# report by line and column with the sentence; the row's other values are
# imported. The change log shows the import as one event: every change it
# makes carries its id (changes.import_id), and the activity panel shows one
# entry per import (Activity, Activity::Sentences). Cancellation or failure
# removes only a newly created table. Appends keep committed chunks.
class Import < ApplicationRecord
  # Raised with a sentence for the member when a file or a choice is refused.
  class Refused < StandardError; end

  MAXIMUM_ROWS = 10_000
  HEADER_CHOICES = 5 # the first rows that may be chosen as the header
  PREVIEW_ROWS = 10
  REPORT_MAXIMUM = 10_000 # refused cells listed; the rest are counted
  SHOWN_TEXT = 200 # characters of a cell kept for the preview and the report
  STATES = %w[reading refused preview queued running done cancelling cancelled failed].freeze
  # A read left this long with no progress was lost (its process ended).
  READ_STALE = 1.minute
  # The types a column may be given.
  TYPES = %w[text long_text number currency percent date checkbox single_select email url phone].freeze
  DATE_FORMATS = { "ymd" => "Year first (2026-03-04)", "mdy" => "Month first (03/04/2026 is March 4)", "dmy" => "Day first (03/04/2026 is 3 April)" }.freeze

  belongs_to :member
  belongs_to :parent, class_name: "Page", optional: true
  belongs_to :table, class_name: "Page", optional: true
  has_one_attached :file

  attribute :settings, :json, default: -> { {} }
  attribute :preview, :json, default: -> { {} }
  attribute :report, :json, default: -> { [] }

  validates :state, inclusion: { in: STATES }

  scope :underway, -> { where(state: %w[queued running cancelling]) }

  # Keeps an uploaded file after the cheap checks (its name, size, and that
  # it is text or a workbook of parts that fit) and reads it in the
  # background. Raises Access::Denied when the member may not add a table
  # under parent, and Refused with a sentence for a file it will not take.
  def self.upload(member, parent: nil, table: nil, file:)
    raise Access::Denied if table && !table.table?
    raise Access::Denied unless Access.new(member).allow?(:edit, table || parent)
    raise Refused, "Choose a file to import." unless file.respond_to?(:path) && file.respond_to?(:original_filename)

    filename = File.basename(file.original_filename.to_s.scrub).unicode_normalize.first(255)
    format = Import::Source.format_for(filename) or raise Refused, "datum imports .csv, .tsv and .xlsx files; #{filename.truncate(60)} is not one."
    Import::Source.check(file.path, format)
    import = new(member: member, parent: parent, table: table, filename: filename, format: format, state: "reading",
      settings: { "append" => table.present?, "name" => table&.name || File.basename(filename, ".*").squish.first(Page::TITLE_MAXIMUM) })
    File.open(file.path, "rb") do |io|
      import.file.attach(io: io, filename: filename, content_type: "application/octet-stream")
      import.save!
    end
    ImportReadJob.perform_later(import)
    import
  end

  # Reads the file once, in the background: the first rows, how many there
  # are, and a guess per column. A file it will not read leaves the import
  # refused, with the sentence.
  def read!
    return unless state == "reading"

    raise Refused, "The table is no longer available." if appending? && !table

    top = []
    long = []
    guesses = []
    count = 0
    width = 0
    styled = local_file do |path|
      source = Import::Source.new(path, format)
      source.each_row do |line, cells|
        last = cells.rindex { !it.empty? }
        width = [ width, last.to_i + 1 ].max if last
        if count < HEADER_CHOICES + PREVIEW_ROWS
          top << [ line, cells.map { it.truncate(SHOWN_TEXT) } ]
          long << cells.each_index.select { Import::Guess.long?(cells[it]) }
        end
        cells.each_with_index { |cell, index| (guesses[index] ||= Import::Guess.new).add(cell) } if count >= HEADER_CHOICES
        count += 1
        touch if (count % 1_000).zero?
      end
      source.styled?
    end
    width = [ width, 1 ].max
    top = top.map { |line, cells| [ line, (cells + [ "" ] * width).first(width) ] }
    self.preview = { "top" => top, "long" => long, "count" => count, "width" => width, "styled" => styled,
      "guesses" => Array.new(width) { (guesses[it] || Import::Guess.new).to_h } }
    prepare(header: 1, name: name)
    self.state = "preview"
    save!
  rescue Refused => refused
    update!(state: "refused", message: refused.message)
    file.purge_later
  end

  # A read whose process ended starts again when the import is looked at.
  def read_again_if_lost
    ImportReadJob.perform_later(self) if state == "reading" && updated_at < READ_STALE.ago
  end

  def columns = Array(settings["columns"])
  def header = settings["header"].to_i
  def name = settings["name"].to_s

  # Both flows have a table once started. Only a new table belongs to the import.
  def appending? = settings["append"] == true
  def primary = appending? ? nil : settings["primary"].to_i

  def target_fields = table.fields.where(type: TYPES + %w[multi_select person]).index_by(&:key)

  # Appending: whether the values of a select column that are not choices
  # yet are added as choices ("Add these choices" on the preview, ticked
  # unless the member unticks it), or left blank and reported (B19).
  def add_choices? = !appending? || settings.fetch("add_choices", true)

  # Appending: { field key => the names its column has that are not choices
  # yet }, for each select field a column goes into, in the file's order.
  def new_choices
    return {} unless appending?

    fields = target_fields
    mapped_keys.each_with_object({}) do |(index, key), found|
      field = fields[key]
      next unless field&.type.in?(Fields::Shape::SELECTS)

      known = field.value_type.choices.map { it["name"].downcase }
      names = Array(columns[index.to_i]["names"])
      names = names.flat_map { it.split(",") }.map(&:squish).reject(&:empty?) if field.type == "multi_select"
      names = names.uniq(&:downcase).reject { known.include?(it.downcase) }
      found[key] = names if names.any?
    end
  end

  def check_destination!
    return unless appending?

    raise Access::Denied unless table&.table? && Access.new(member).allow?(:edit, table)
  end

  def preview? = state == "preview"
  def reading? = state == "reading"
  def refused? = state == "refused"
  def underway? = state.in?(%w[queued running cancelling])
  def finished? = state.in?(%w[done cancelled failed refused])

  # Whether a workbook's dates read as dates (a workbook without styles keeps
  # them as numbers).
  def dates_read? = preview["styled"] != false

  # The rows above the header that may be chosen as it: [line, cells].
  def header_choices = Array(preview["top"]).first(HEADER_CHOICES)

  # The first data rows, as the table will get them.
  def preview_rows = Array(preview["top"]).drop(header).first(PREVIEW_ROWS)

  # How many rows the table will get.
  def row_count = preview["count"].to_i - header

  # The member's choices on the preview: { header, primary, name, columns:
  # { index => { name, type, date_format, skip } } }, each a piece of text.
  # Answers the problems (sentences). A choice of the wrong shape, or one
  # that is refused, raises Refused and changes nothing. Another header row
  # works the guesses out again from those the read kept, without the file.
  def change(choices)
    return with_lock { change_mapping(choices) } if appending?

    raise Refused, "This import is no longer being set up." unless preview?

    choices = Import::Choices.new(choices, columns: columns.size)
    if (chosen = choices.header) && chosen != header
      kept = columns.map { it.slice("skip") }
      prepare(header: chosen, name: name)
      columns.each_with_index { |column, index| column.merge!(kept[index]) if kept[index] }
    end
    update_columns_from(choices.columns)
    settings["primary"] = choices.primary if choices.primary
    settings["name"] = choices.name if choices.name
    save!
    problems
  end

  # What stops the import from starting, as sentences.
  def problems
    found = appending? ? mapping_problems : new_table_problems
    found << "There are no rows to import below the header." if row_count <= 0
    found << "The file has more than #{MAXIMUM_ROWS.to_fs(:delimited)} rows. Split it into smaller files." if row_count > MAXIMUM_ROWS
    found
  end

  def new_table_problems
    found = []
    kept = columns.each_with_index.reject { |column, index| column["skip"] && index != primary }
    found << "The primary field is a row's title, so its column cannot be skipped." if columns[primary]&.dig("skip")
    kept.each do |column, index|
      found << "Each field needs a name: give column #{index + 1} one." if column["name"].blank?
      if column["type"] == "date" && column["date_format"].blank? && index != primary
        found << "Choose how the dates in #{column["name"]} are written: month first or day first."
      end
    end
    duplicate = kept.map { it.first["name"].to_s.downcase }.tally.find { |name, count| name.present? && count > 1 }
    found << "Two fields would be called #{duplicate.first}: give one of them another name." if duplicate
    found
  end

  # Makes the table and its fields and starts adding the rows. The import is
  # claimed first, in one conditional update, so of several starts at once
  # one makes the table and the others find it already started (and change
  # nothing). The file is not read here. Raises Refused with a sentence, or
  # Access::Denied.
  def start!
    task = transaction do
      claimed = self.class.where(id: id, state: "preview").update_all(state: "queued", updated_at: Time.current)
      reload
      next if claimed.zero?

      check_destination!
      raise Access::Denied unless appending? || Access.new(member).allow?(:edit, parent)
      found = problems
      raise Refused, found.first if found.any?

      made = appending? ? table : Page.add_table(parent: parent, created_by: member, title: name)
      keys = appending? ? mapped_keys : make_fields(made)
      Change.create!(page: made, field_key: made.primary_field.key, member: member, import_id: id) # the import, on the table's log
      task = BulkTask.create!(kind: "import", table: made, member: member, items: (0...row_count).to_a, total: row_count, options: { "import" => id })
      update!(table: made, bulk_task_id: task.id, total: row_count, settings: settings.merge("keys" => keys))
      task
    end
    task&.enqueue
    self
  rescue Page::Tree::InvalidMove => error
    reload
    raise Refused, "#{error.message}."
  rescue Access::Denied, Refused
    reload
    raise
  end

  # Asks a running import to stop. Its task removes the table it made.
  def cancel!
    stopping = self.class.where(id: id, state: %w[queued running]).update_all(state: "cancelling", updated_at: Time.current)
    reload
    task = BulkTask.find_by(id: bulk_task_id)
    task.enqueue if stopping == 1 && task&.stale?
    stopping == 1
  end

  # What happened, in a sentence, once it is over (or as it goes).
  def summary
    case state
    when "reading" then "Reading the file…"
    when "preview" then "Not started yet."
    when "queued", "running" then "Importing… #{rows_done.to_fs(:delimited)} of #{total.to_fs(:delimited)} rows done."
    when "cancelling" then appending? ? "Cancelling… rows already imported will stay." : "Cancelling… the table will be removed."
    else message.to_s
    end
  end

  # The report as CSV, through the one CSV writer (Export::Csv), which
  # neutralises every cell: one line per refused value, by line and field.
  def report_csv
    lines = [ Export::Csv::BOM + Export::Csv.line([ "Line", "Field", "Value", "Problem" ]) ]
    report.each { |line, field, value, sentence| lines << Export::Csv.line([ line, field, value, sentence ]) }
    lines << Export::Csv.line([ "", "", "", "…and #{(refused_count - report.size).to_fs(:delimited)} more" ]) if refused_count > report.size
    lines.join
  end

  # Yields a path to the file on this machine (a copy, removed after).
  def local_file(&)
    file.open(&)
  end

  # For Import::Run: a chunk is done. Saved in the chunk's transaction.
  # Of a value it keeps its start, so one long text repeated in every row
  # does not make a report of gigabytes.
  def record_chunk(last:, imported:, refusals:)
    room = [ REPORT_MAXIMUM - report.size, 0 ].max
    update!(rows_done: last, imported: self.imported + imported, refused_count: refused_count + refusals.size,
      report: report + refusals.first(room).map { |line, *texts| [ line, *texts.map { it.truncate(SHOWN_TEXT) } ] }, state: state == "queued" ? "running" : state)
  end

  # For Import::Run: every chunk is done (or was skipped once cancelled).
  def finish
    reload
    return if finished?

    if state == "cancelling"
      return stop_append("cancelled") if appending?

      removed = remove_table
      update!(state: "cancelled", message: removed ? "You cancelled the import. The table was removed, so nothing was imported." : removed_failed_message)
    else
      blanks = refused_count.zero? ? "" : " #{refused_count.to_fs(:delimited)} #{refused_count == 1 ? "value was" : "values were"} not imported and #{refused_count == 1 ? "was" : "were"} left blank: see the report."
      update!(state: "done", message: "Imported #{imported.to_fs(:delimited)} #{imported == 1 ? "row" : "rows"} into #{name.presence || "Untitled"}.#{blanks}")
      file.purge_later
    end
  end

  # For Import::Run: the task stopped and will not finish.
  def failed
    reload
    return if finished?

    return stop_append("failed") if appending?

    removed = remove_table
    update!(state: "failed", message: removed ? "The import stopped after #{rows_done.to_fs(:delimited)} of #{total.to_fs(:delimited)} rows and could not finish. The table was removed, so nothing was imported. Try again." : removed_failed_message)
  end

  private
    def stop_append(state)
      reason = state == "cancelled" ? "You cancelled the import." : "The import stopped before it could finish."
      update!(state: state, message: "#{reason} #{imported.to_fs(:delimited)} #{imported == 1 ? "row was" : "rows were"} added to #{name} and kept.")
      file.purge_later
    end

    def change_mapping(given)
      check_destination!
      raise Refused, "This import is no longer being set up." unless preview?

      choices = Import::Choices.new(given, columns: columns.size)
      if choices.header && choices.header != header
        # The form still contains the old header's targets.
        prepare(header: choices.header, name: name)
      else
        fields = target_fields
        choices.columns.each do |index, choice|
          column = columns[index]
          if choice.key?("target")
            key = choice["target"].presence
            raise Refused, "Choose an editable field in this table." if key && !fields.key?(key)

            map_column(column, fields[key])
          end
          column["date_format"] = choice["date_format"].presence_in(DATE_FORMATS.keys) if choice.key?("date_format")
        end
      end
      settings["add_choices"] = choices.add_choices unless choices.add_choices.nil?
      save!
      problems
    end

    # A date field takes the order the column's dates read in, when they
    # read only one way (B28); otherwise the member is asked.
    def map_column(column, field)
      column.merge!("target" => field&.key, "type" => field&.type, "skip" => field.nil?)
      column["date_format"] = column["date_format"].presence || column["date_hint"] if field&.type == "date"
    end

    def mapped_keys
      columns.each_with_index.to_h { |column, index| [ index.to_s, column["target"] ] }.compact
    end

    def mapping_problems
      fields = target_fields
      keys = mapped_keys
      return [ "Choose at least one field to import." ] if keys.empty?

      found = []
      keys.each do |index, key|
        field = fields[key]
        column = columns[index.to_i]
        if !field || field.type != column["type"]
          found << "The field for column #{index.to_i + 1} changed. Choose a field again."
        elsif field.type == "date" && column["date_format"].blank?
          found << "Choose how the dates in #{field.name} are written."
        end
      end
      keys.values.tally.each do |key, count|
        found << "Only one column can go into #{fields[key].name}. Skip or remap the other column." if count > 1 && fields[key]
      end
      found
    end

    # Sets the columns for a header row from what the read kept: the names
    # from that row, and each guess from the rows the read guessed over
    # (those below the first HEADER_CHOICES) and the kept rows below the header.
    def prepare(header:, name:)
      top = Array(preview["top"])
      long = Array(preview["long"]) # the columns of each of those whose whole text is long (top holds its start)
      width = preview["width"].to_i
      titles = header.zero? ? [] : top[header - 1]&.last.to_a
      names = unique_names(width.times.map { |index| titles[index].to_s.squish.first(Field::NAME_MAXIMUM).presence || "Field #{index + 1}" })
      columns = width.times.map do |index|
        guess = Import::Guess.from_h(preview["guesses"][index])
        (header...[ top.size, HEADER_CHOICES ].min).each { guess.add(top[it].last[index], long: long[it]&.include?(index)) }
        result = guess.result
        { "name" => names[index], "type" => result["type"], "options" => result["options"], "date_format" => result["date_format"],
          "guessed" => result["type"], "skip" => false, "names" => guess.names, "date_hint" => guess.date_hint }
      end
      if appending?
        fields = target_fields.values.index_by { it.name.downcase }
        columns.each_with_index { |column, index| map_column(column, fields[titles[index].to_s.squish.downcase]) }
      end
      self.settings = settings.merge("header" => header, "primary" => 0, "name" => name, "columns" => columns)
    end

    # Names unique ignoring capitals: "Name", "Name 2".
    def unique_names(names)
      taken = Set.new
      names.map do |name|
        candidate = name
        number = 1
        candidate = "#{name.first(Field::NAME_MAXIMUM - 4)} #{number += 1}" while taken.include?(candidate.downcase)
        taken << candidate.downcase
        candidate
      end
    end

    def update_columns_from(given)
      given.each do |index, choice|
        column = columns[index]
        column["name"] = choice["name"].squish.first(Field::NAME_MAXIMUM) if choice.key?("name")
        column["skip"] = ActiveModel::Type::Boolean.new.cast(choice["skip"]) || false if choice.key?("skip")
        if choice.key?("type")
          raise Refused, "#{choice["type"].truncate(40)} is not a type an import can make." unless choice["type"].in?(TYPES)

          column["options"] = {} unless column["type"] == choice["type"]
          column["type"] = choice["type"]
        end
        column["date_format"] = choice["date_format"].presence_in(DATE_FORMATS.keys) if choice.key?("date_format")
        column["date_format"] = column["date_format"].presence || column["date_hint"] if column["type"] == "date" # B28
      end
    end

    # Adds a field per column kept (the primary column renames the primary
    # field) and answers { column index => field key }. A select starts with
    # no choices: the import adds one per different value, in the order they
    # come (Import::Run).
    def make_fields(table)
      shape = Fields::Shape.new(member, table, import: self)
      primary_field = table.primary_field
      keys = { primary.to_s => primary_field.key }
      if (column = columns[primary]) && column["name"] != primary_field.name
        result = shape.rename(primary_field, column["name"])
        raise Refused, result.problems.first unless result.ok?
      end
      columns.each_with_index do |column, index|
        next if index == primary || column["skip"]

        result = shape.add(name: column["name"], type: column["type"], options: column["options"] || {})
        raise Refused, result.problems.first unless result.ok?

        keys[index.to_s] = result.field.key
      end
      keys
    end

    # The table this import made, deleted for good by datum itself.
    # Answers whether it is gone.
    def remove_table
      raise Refused if appending?

      file.purge_later if file.attached?
      made = Page.find_by(id: table_id)
      made&.destroy_for_good(by: nil)
      true
    rescue StandardError => error
      Rails.logger.error("Could not remove the table of import #{id}: #{error.class}: #{error.message}")
      false
    end

    def removed_failed_message
      "The import did not finish, and the table #{name.presence || "Untitled"} it made could not be removed. It holds only some of the rows: delete it, then try again."
    end
end
