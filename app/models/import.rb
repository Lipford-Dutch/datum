# A file imported into a new table (M13), from its preview to its report.
#
#   upload   reads the file (Import::Source) and guesses a field type for
#            each column (Import::Guess); nothing is created yet.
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
# entry per import (Activity, Activity::Sentences). A cancelled or failed
# import removes the table it made, so there is the whole table or none,
# and its message says which.
class Import < ApplicationRecord
  # Raised with a sentence for the member when a file or a choice is refused.
  class Refused < StandardError; end

  MAXIMUM_ROWS = 10_000
  HEADER_CHOICES = 5 # the first rows that may be chosen as the header
  PREVIEW_ROWS = 10
  REPORT_MAXIMUM = 10_000 # refused cells listed; the rest are counted
  STATES = %w[preview queued running done cancelling cancelled failed].freeze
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

  # Reads an uploaded file and makes the import's preview. Raises
  # Access::Denied when the member may not add a table under parent, and
  # Refused with a sentence for a file it will not read.
  def self.upload(member, parent:, file:)
    raise Access::Denied, "#{member.name} may not add a table here" unless Access.new(member).allow?(:edit, parent)
    raise Refused, "Choose a file to import." unless file.respond_to?(:path) && file.respond_to?(:original_filename)

    filename = File.basename(file.original_filename.to_s).unicode_normalize.scrub.first(255)
    format = Import::Source.format_for(filename) or raise Refused, "datum imports .csv, .tsv and .xlsx files; #{filename.truncate(60)} is not one."
    rows = Import::Source.read(file.path, format)
    import = new(member: member, parent: parent, filename: filename, format: format)
    import.send(:prepare, rows, header: 1, name: File.basename(filename, ".*").squish.first(Page::TITLE_MAXIMUM))
    import.file.attach(io: File.open(file.path), filename: filename, content_type: "application/octet-stream")
    import.save!
    import
  end

  def columns = Array(settings["columns"])
  def header = settings["header"].to_i
  def primary = settings["primary"].to_i
  def name = settings["name"].to_s

  def preview? = state == "preview"
  def underway? = state.in?(%w[queued running cancelling])
  def finished? = state.in?(%w[done cancelled failed])

  # The rows above the header that may be chosen as it: [line, cells].
  def header_choices = Array(preview["top"]).first(HEADER_CHOICES)

  # The first data rows, as the table will get them.
  def preview_rows = Array(preview["top"]).drop(header).first(PREVIEW_ROWS)

  # How many rows the table will get.
  def row_count = preview["count"].to_i - header

  # The member's choices on the preview. Answers the problems (sentences);
  # a choice that is refused changes nothing.
  def change(choices)
    raise Refused, "This import has already started." unless preview?

    choices = choices.to_unsafe_h if choices.respond_to?(:to_unsafe_h)
    choices = choices.to_h.stringify_keys
    if choices.key?("header") && choices["header"].to_i != header
      chosen = choices["header"].to_i
      raise Refused, "Choose one of the first #{HEADER_CHOICES} rows as the header, or none." unless chosen.between?(0, HEADER_CHOICES)

      kept = columns.map { it.slice("skip") }
      prepare(read_rows, header: chosen, name: name)
      columns.each_with_index { |column, index| column.merge!(kept[index]) if kept[index] }
    end
    update_columns_from(choices["columns"]) if choices["columns"].present?
    settings["primary"] = choices["primary"].to_i if choices.key?("primary") && choices["primary"].to_i.between?(0, columns.size - 1)
    settings["name"] = choices["name"].to_s.squish.first(Page::TITLE_MAXIMUM) if choices.key?("name")
    save!
    problems
  end

  # What stops the import from starting, as sentences.
  def problems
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
    found << "There are no rows to import below the header." if row_count <= 0
    found << "The file has more than #{MAXIMUM_ROWS.to_fs(:delimited)} rows. Split it into smaller files." if row_count > MAXIMUM_ROWS
    found
  end

  # Makes the table and its fields and starts adding the rows. Raises
  # Refused with a sentence, or Access::Denied.
  def start!
    found = problems
    raise Refused, found.first if found.any?

    rows = read_rows.drop(header)
    task = transaction do
      claimed = self.class.where(id: id, state: "preview").update_all(state: "queued", updated_at: Time.current)
      raise Refused, "This import has already started." unless claimed == 1

      reload
      raise Access::Denied, "#{member.name} may not add a table here" unless Access.new(member).allow?(:edit, parent)

      made = Page.add_table(parent: parent, created_by: member, title: name)
      keys = make_fields(made, rows)
      Change.create!(page: made, field_key: made.primary_field.key, member: member, import_id: id) # the import, on the table's log
      task = BulkTask.create!(kind: "import", table: made, member: member, items: (0...rows.size).to_a, total: rows.size, options: { "import" => id })
      update!(table: made, bulk_task_id: task.id, total: rows.size, settings: settings.merge("keys" => keys))
      task
    end
    task.enqueue
    self
  rescue Page::Tree::InvalidMove => error
    self.class.where(id: id, state: "queued", table_id: nil).update_all(state: "preview")
    raise Refused, "#{error.message}."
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
    when "preview" then "Not started yet."
    when "queued", "running" then "Importing… #{rows_done.to_fs(:delimited)} of #{total.to_fs(:delimited)} rows done."
    when "cancelling" then "Cancelling… the table will be removed."
    else message.to_s
    end
  end

  # The report as CSV: one line per refused value, by line and field.
  def report_csv
    CSV.generate do |csv|
      csv << [ "Line", "Field", "Value", "Problem" ]
      report.each { |line, field, value, sentence| csv << [ line, field, Export::Csv.safe(value), sentence ] }
      csv << [ "", "", "", "…and #{(refused_count - report.size).to_fs(:delimited)} more" ] if refused_count > report.size
    end
  end

  # The rows of the file, as Import::Source reads them.
  def read_rows
    file.open { Import::Source.read(it.path, format) }
  end

  # For Import::Run: a chunk is done. Saved in the chunk's transaction.
  def record_chunk(last:, imported:, refusals:)
    room = [ REPORT_MAXIMUM - report.size, 0 ].max
    update!(rows_done: last, imported: self.imported + imported, refused_count: refused_count + refusals.size,
      report: report + refusals.first(room), state: state == "queued" ? "running" : state)
  end

  # For Import::Run: every chunk is done (or was skipped once cancelled).
  def finish
    reload
    if state == "cancelling"
      removed = remove_table
      update!(state: "cancelled", message: removed ? "You cancelled the import. The table was removed, so nothing was imported." : removed_failed_message)
    elsif state != "done"
      blanks = refused_count.zero? ? "" : " #{refused_count.to_fs(:delimited)} #{refused_count == 1 ? "value was" : "values were"} not imported and #{refused_count == 1 ? "was" : "were"} left blank: see the report."
      update!(state: "done", message: "Imported #{imported.to_fs(:delimited)} #{imported == 1 ? "row" : "rows"} into #{name.presence || "Untitled"}.#{blanks}")
      file.purge_later
    end
  end

  # For Import::Run: the task stopped and will not finish. The table goes.
  def failed
    reload
    return if finished?

    removed = remove_table
    update!(state: "failed", message: removed ? "The import stopped after #{rows_done.to_fs(:delimited)} of #{total.to_fs(:delimited)} rows and could not finish. The table was removed, so nothing was imported. Try again." : removed_failed_message)
  end

  private
    # Sets the columns and preview from rows read from the file.
    def prepare(rows, header:, name:)
      data = rows.drop(header)
      raise Refused, "The file has more than #{MAXIMUM_ROWS.to_fs(:delimited)} rows. Split it into smaller files." if data.size > MAXIMUM_ROWS

      width = rows.first.last.size
      titles = header.zero? ? [] : rows[header - 1].last
      names = unique_names(width.times.map { |index| titles[index].to_s.squish.first(Field::NAME_MAXIMUM).presence || "Field #{index + 1}" })
      columns = width.times.map do |index|
        guess = Import::Guess.call(data.map { it.last[index].to_s })
        { "name" => names[index], "type" => guess["type"], "options" => guess["options"], "date_format" => guess["date_format"],
          "guessed" => guess["type"], "skip" => false }
      end
      self.settings = { "header" => header, "primary" => 0, "name" => name, "columns" => columns }
      self.preview = { "top" => rows.first(HEADER_CHOICES + PREVIEW_ROWS), "count" => rows.size }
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
      given = given.to_unsafe_h if given.respond_to?(:to_unsafe_h)
      given = given.to_h.transform_keys(&:to_s)
      columns.each_with_index do |column, index|
        choice = given[index.to_s] or next
        choice = choice.to_unsafe_h if choice.respond_to?(:to_unsafe_h)
        choice = choice.to_h.stringify_keys
        column["name"] = choice["name"].to_s.squish.first(Field::NAME_MAXIMUM) if choice.key?("name")
        column["skip"] = ActiveModel::Type::Boolean.new.cast(choice["skip"]) || false if choice.key?("skip")
        if choice.key?("type")
          raise Refused, "#{choice["type"].to_s.truncate(40)} is not a type an import can make." unless choice["type"].in?(TYPES)

          column["options"] = {} unless column["type"] == choice["type"]
          column["type"] = choice["type"]
        end
        if choice.key?("date_format")
          column["date_format"] = choice["date_format"].presence_in(DATE_FORMATS.keys)
        end
      end
    end

    # Adds a field per column kept (the primary column renames the primary
    # field) and answers { column index => field key }. A select gets one
    # choice per different value, in the order they come.
    def make_fields(table, rows)
      shape = Fields::Shape.new(member, table, import: self)
      primary_field = table.primary_field
      keys = { primary.to_s => primary_field.key }
      if (column = columns[primary]) && column["name"] != primary_field.name
        result = shape.rename(primary_field, column["name"])
        raise Refused, result.problems.first unless result.ok?
      end
      columns.each_with_index do |column, index|
        next if index == primary || column["skip"]

        options = column["options"] || {}
        options = options.merge("choices" => choices_for(rows, index, column)) if column["type"] == "single_select"
        result = shape.add(name: column["name"], type: column["type"], options: options)
        raise Refused, result.problems.first unless result.ok?

        keys[index.to_s] = result.field.key
      end
      keys
    end

    def choices_for(rows, index, column)
      names = rows.map { it.last[index].to_s.squish }.reject(&:empty?).uniq(&:downcase)
      if names.size > Field::Types::Choices::MAXIMUM
        raise Refused, "#{column["name"]} has more than #{Field::Types::Choices::MAXIMUM} different values, more than a select can hold. Make it text."
      end
      if (long = names.find { it.length > Field::Types::Choices::NAME_MAXIMUM })
        raise Refused, "#{column["name"]} has a value longer than a choice can be (#{long.truncate(40)}). Make it text."
      end
      names
    end

    # The table this import made, deleted for good by datum itself.
    # Answers whether it is gone.
    def remove_table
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
