# Changing a table's shape: adding, renaming, reordering, deleting and
# retyping fields, and editing a select field's choices. The one object for
# all of it; each change asks Access whether the member may edit the table
# (a viewer may not), runs in one transaction, and is logged on the table
# page with the field's definition before and after. Values in rows change
# only through Rows::Write. Deleting or retyping a field, or removing a
# choice, leaves every view of the table valid (Page::Table#fit_views!).
#
# M6: a link field comes with its partner on the other table, and goes with
# it (Fields::Shape::Links); lookups, rollups and formulas are checked for
# loops across every table when saved, and whatever reads a field that
# changes in every row is worked out again (Fields::Shape::Computed).
class Fields::Shape
  include Fields::Shape::Links
  include Fields::Shape::Computed

  # choice: the choice add_choice added or found. tasks: the BulkTasks
  # working computed values out again in the background, for the grid to show.
  # renamed and formulas: the choices update_choices renamed ([from, to]
  # names) and the formulas it rewrote to match (Fields::Shape::ChoiceRenames),
  # named for the member: "Deal won in Tasks" on another table; one on a
  # table the member may not see is only counted (hidden_formulas).
  # to_check and hidden_to_check: likewise, the formulas that read a renamed
  # field another way and were not, or not wholly, rewritten (#126).
  # skipped: the names add_choices left alone, each with a sentence saying why.
  # notices: what the change did to views' public links (#103), as
  # sentences for the member: a link switched off, a new field kept hidden.
  Result = Data.define(:field, :problems, :choice, :tasks, :renamed, :formulas, :hidden_formulas, :to_check, :hidden_to_check, :skipped, :notices) do
    def initialize(field:, problems:, choice: nil, tasks: [], renamed: [], formulas: [], hidden_formulas: 0, to_check: [], hidden_to_check: 0, skipped: [], notices: [])
      super
    end

    def ok? = problems.empty?

    # What to tell the member when formulas were rewritten, or read a
    # renamed field another way, or nil.
    def notice
      updated = formulas.size + hidden_formulas
      left = to_check.size + hidden_to_check
      return if updated.zero? && left.zero?

      them = renamed.size == 1 ? "it" : "them"
      parts = []
      parts << "updated #{updated} #{"formula".pluralize(updated)} that named #{them}: #{named(formulas, hidden_formulas)}" if updated.positive?
      if left.positive?
        reads = left == 1 ? "reads" : "read"
        parts << "left #{left} #{"formula".pluralize(left)} that #{reads} #{field.name} another way: #{named(to_check, hidden_to_check)}. Check #{left == 1 ? "it" : "them"}"
      end
      "Renamed #{renamed.map { "#{it.first} to #{it.last}" }.to_sentence}, #{"and " if parts.size == 1}#{parts.join(", and ")}."
    end

    private
      def named(labels, hidden)
        return labels.join(", ") unless hidden.positive?

        unseen = "#{hidden} #{"formula".pluralize(hidden)} in a table you cannot see"
        labels.empty? ? unseen : "#{labels.join(", ")}, and #{unseen}"
      end
  end

  # What a retype would do: of the rows with a value, how many will not
  # convert (and so become blank).
  Preview = Data.define(:field, :type, :with_value, :will_not_convert)

  attr_reader :member, :table

  # import (M13): the Import making this table's fields; their changes
  # carry its id, so the log shows the import as one event.
  def initialize(member, table, import: nil)
    raise ArgumentError, "not a table" unless table&.table?

    @member = member
    @table = table
    @import = import
    @access = Access.new(member)
  end

  def add(name:, type:, options: {})
    in_transaction do
      field = table.fields.new(name: name, type: type.to_s, position: next_position)
      next refused(field, field.errors.full_messages.map { "#{it}." }) unless field.validate

      field.options = field.value_type.clean_options(options)
      target = link_target!(field) if field.link?
      check_sources!(field, field.options)
      check_loops!(field, field.options) if field.computed?
      field.save!
      notice(Sharing.hide_in_shared_views(field))
      add_partner(field, target) if field.link?
      number_rows(field) if field.type == "autonumber"
      log(field, nil, field.definition)
      done(field, tasks: field.computed? ? Array(writer.recalculate_table(table, [ field.key ])) : [])
    rescue Field::Type::Invalid, Formula::LoopError => invalid
      refused(field, [ invalid.message ])
    end
  end

  def rename(field, name)
    in_transaction do
      before = field.definition
      field.name = name
      next refused(field, field.errors.full_messages.map { "#{it}." }) unless field.save

      log(field, before, field.definition) unless before == field.definition
      done(field)
    end
  end

  SELECTS = %w[single_select multi_select].freeze

  # A select field's choices: names, or { id, name } to keep or rename one.
  # Renaming touches no row; a removed choice is taken out of every row.
  # shown: the choice ids the member's form listed. A choice it did not
  # list (added by someone else since) is kept, after the others, and only
  # a listed one left out counts as removed. Without shown, choices is the
  # whole list. remove: false (the API unless it sends remove_choices)
  # refuses a list that would remove a choice, naming each and the rows
  # that have it, and changes nothing (#98).
  def update_choices(field, choices, shown: nil, remove: true)
    allow!
    raise ArgumentError, "not a select field" unless field.type.in?(SELECTS)

    in_transaction do
      field.reload
      before = field.definition
      if shown
        given = Array(choices).filter_map { it.is_a?(Hash) ? it.stringify_keys["id"].presence : nil }
        choices = Array(choices) + field.value_type.choices.reject { it["id"].in?(Array(shown)) || it["id"].in?(given) }
      end
      field.options = field.value_type.clean_options({ "choices" => choices }, current: field.options)
      kept = field.value_type.choices.map { it["id"] }
      gone = Array(before.dig("options", "choices")).reject { it["id"].in?(kept) }
      next refused(field.reload, [ removal_sentence(field, gone) ]) if gone.any? && !remove

      field.save!
      renames = ChoiceRenames.new(field, before)
      rewritten = renames.rewrite_formulas { |formula, was| log(formula, was, formula.definition, on: formula.table) }
      Rules::Breaks.choices_removed(field, gone)
      old = values_of(field, Page.rows.where(parent_id: table.id))
      new = old.transform_values { |value| Array(value).select { kept.include?(it) }.then { field.type == "single_select" ? it.first : it.presence } }
      writer.replace_field(table, field, new, old: old)
      fit_views
      Search::Index.table(table) unless before == field.definition # M13: a renamed choice reads differently
      log(field, before, field.definition, rows_changed: changed_count(old, new)) unless before == field.definition
      tasks = before == field.definition ? [] : reread_by_readers(field)
      tasks += recalculate_elsewhere(rewritten)
      seen, unseen = rewritten.partition { access.allow?(:view, it.table) }
      check_seen, check_unseen = renames.to_check.partition { access.allow?(:view, it.table) }
      done(field, tasks: tasks, renamed: renames.pairs, formulas: seen.map { formula_label(it) }, hidden_formulas: unseen.size,
        to_check: check_seen.map { formula_label(it) }, hidden_to_check: check_unseen.size)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # Adds one choice, by name, after the others; when the field already has
  # a choice of that name (ignoring capitals) nothing changes. No other
  # choice is touched, so two members adding at once both keep theirs.
  # The result's choice is the one with that name.
  def add_choice(field, name)
    allow!
    raise ArgumentError, "not a select field" unless field.type.in?(SELECTS)

    return refused(field, [ "A choice needs a name." ]) unless name.is_a?(String) && name.squish.present?

    in_transaction do
      field.reload
      name = name.squish
      existing = field.value_type.choices.find { it["name"].casecmp?(name) }
      next done(field, choice: existing) if existing

      before = field.definition
      field.options = field.value_type.clean_options({ "choices" => field.value_type.choices + [ name ] }, current: field.options)
      field.save!
      log(field, before, field.definition)
      done(field, choice: field.value_type.choices.last)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # Adds choices after the others: names, or { name, color }. A name the
  # field already has (ignoring capitals, however its accents are encoded),
  # or one listed twice, is left alone and reported in the result's
  # skipped. No other choice is touched, so no row changes (#98).
  def add_choices(field, list)
    allow!
    raise ArgumentError, "not a select field" unless field.type.in?(SELECTS)

    in_transaction do
      field.reload
      type = field.value_type
      added = []
      skipped = []
      Array(list).each do |given|
        given = given.is_a?(String) ? { "name" => given } : given
        raise Field::Type::Invalid, "Each choice to add is a name, or a name and a color." unless given.is_a?(Hash) && (given.keys - %w[name color]).empty?

        name = given["name"].to_s.squish
        raise Field::Type::Invalid, "Each choice needs a name." if name.empty?

        same = type.choice_like(name) || added.find { it["name"].unicode_normalize(:nfc).casecmp?(name.unicode_normalize(:nfc)) }
        next skipped << { "name" => given["name"], "message" => "#{field.name} already has a choice called #{same["name"]}." } if same

        added << given.merge("name" => name)
      end
      next done(field, skipped: skipped) if added.empty?

      before = field.definition
      field.options = type.clean_options({ "choices" => type.choices + added }, current: field.options)
      field.save!
      log(field, before, field.definition)
      done(field, skipped: skipped)
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  # Puts field just before the field before (nil: last). The primary field
  # stays first.
  def move(field, before: nil)
    allow!
    return refused(field, [ "The primary field is always first." ]) if field.primary?

    in_transaction do
      field.reload # the log's "before" is where it is now
      others = table.fields.reload.reject { it.id == field.id }
      index = others.index { it.id == before&.id } || others.size
      index = 1 if index.zero? # never before the primary field
      before_position = field.position
      others.insert(index, field)
      others.each_with_index { |each, position| each.update_column(:position, position) if each.position != position || each == field }
      log(field, { "position" => before_position }, { "position" => field.reload.position }) unless before_position == field.position
      done(field)
    end
  end

  # A link field goes with its partner. Formulas, lookups and rollups that
  # read it are left showing an error that names it (readers lists them, for
  # the warning before).
  def delete(field)
    allow!
    return refused(field, [ "The primary field cannot be deleted: its value is each row's title." ]) if field.primary?

    in_transaction do
      partner = delete_partner_of!(field)
      affected = break_readers(field) + Array(partner && break_readers(partner))
      affected.compact.each { @touched << it.id } # their readers now show an error
      with_value = values_of(field, Page.rows.where(parent_id: table.id)).count { |_, value| !value.nil? }
      writer.remove_field(table, field)
      log(field, field.definition, nil, rows_changed: with_value)
      field.destroy!
      fit_views(names: { field.key => field.name })
      remove_partner(partner) if partner
      done(field, tasks: recalculate_after_delete(affected))
    rescue Access::Denied => denied
      refused(field, [ denied.message ])
    end
  end

  # How many rows have a value in field, and how many of those will not
  # convert to type with options. Changes nothing.
  def preview_retype(field, type:, options: {})
    allow!
    refuse_computed_retype!(field, type)
    target = retyped(field, type, options)
    old = values_of(field, Page.rows.where(parent_id: table.id))
    new = convert(field, target, old)
    Preview.new(field: field, type: target, with_value: old.count { |_, value| !value.nil? },
      will_not_convert: old.count { |id, value| !value.nil? && new[id].nil? })
  end

  # Converts every value to type with options, blanking those that will not
  # convert, all logged. The primary field keeps its type.
  def retype(field, type:, options: {})
    allow!
    return refused(field, [ "The primary field is always text: its value is each row's title." ]) if field.primary?

    in_transaction do
      refuse_computed_retype!(field, type)
      before = field.definition
      source = field.value_type
      searched = Search::Text.searched?(field) # M13: before the type changes
      target = retyped(field, type, options)
      old = values_of(field, Page.rows.where(parent_id: table.id))
      new = convert(field, target, old)
      field.update!(type: target.field.type, options: target.field.options)
      Rules::Breaks.field_retyped(field, from: before["type"])
      new = autonumbers_for(field, old.keys) if field.type == "autonumber"
      new = old.transform_values { nil } if target.system? && field.type != "autonumber"
      writer.replace_field(table, field, new, old: old, files: source.is_a?(Field::Types::Attachment))
      fit_views
      Search::Index.table(table) if searched || Search::Text.searched?(field) # M13
      log(field, before, field.definition, rows_changed: changed_count(old, new))
      done(field, tasks: reread_by_readers(field))
    rescue Field::Type::Invalid => invalid
      refused(field.reload, [ invalid.message ])
    end
  end

  private
    attr_reader :access

    def allow!
      raise Access::Denied, "#{member&.name || "Nobody"} may not change the fields of #{table.name}" unless access.allow?(:edit, table)
    end

    # Its recalculations add no event for this table: the field event says it (Recalc).
    def writer = @writer ||= Rows::Write.new(member).tap { it.field_event_on = table }

    # One IMMEDIATE transaction, read uncached, that first asks Access about
    # the table as it is now.
    def in_transaction
      @notices = []
      @breaks = {}
      @touched = Set.new
      Field.transaction do
        Field.uncached do
          table.reload
          allow!
          yield
        end
      end
    end

    def done(field, choice: nil, tasks: [], renamed: [], formulas: [], hidden_formulas: 0, to_check: [], hidden_to_check: 0, skipped: [])
      signal_fields(table)
      Result.new(field: field, problems: [], choice: choice, tasks: tasks, renamed: renamed, formulas: formulas, hidden_formulas: hidden_formulas,
        to_check: to_check, hidden_to_check: hidden_to_check, skipped: skipped, notices: (@notices.to_a + checked_view_links).uniq)
    end

    # #103: the view links this change can reach (those read from a table it
    # touched), checked in its transaction. A change that touched no table's
    # views (a rename, a move, a choice added) changes no link's guard and
    # checks none; every link is still checked on each request.
    def checked_view_links
      return [] if @touched.blank?

      Sharing.check_view_links(member, breaks: @breaks.to_h, tables: @touched.to_a)
    end

    # Every view of on fits its fields again. What a view link is drawn by
    # that this drops names the reason its link is switched off with, when
    # done checks every view link (#103: Sharing.check_view_links).
    def fit_views(on = table, names: {})
      (@touched ||= Set.new) << on.id
      (@breaks ||= {}).merge!(on.fit_views!(names: names)) { |_, a, b| a + b }
    end

    def notice(sentence)
      (@notices ||= []) << sentence if sentence
    end

    # Why a list without these choices (gone) was refused: each with the
    # rows in the table that have it.
    def removal_sentence(field, gone)
      rows = values_of(field, table.live_rows)
      counted = gone.map do |choice|
        count = rows.count { |_, value| Array(value).include?(choice["id"]) }
        "#{choice["name"]} (#{count.zero? ? "no rows" : "#{count} #{"row".pluralize(count)}"})"
      end
      "This would remove #{counted.to_sentence}. Send remove_choices: true to remove them, or use add_choices to add without sending the list."
    end

    # Formulas on other tables rewritten after a choice rename: their rows
    # are worked out again, as after any formula edit, and their grids read
    # their fields again.
    def recalculate_elsewhere(formulas)
      formulas.reject { it.table_id == table.id }.group_by(&:table).flat_map do |other, changed|
        signal_fields(other)
        writer.recalculate_fields(other, changed.map(&:key))
      end
    end

    def formula_label(formula) = formula.table_id == table.id ? formula.name : "#{formula.name} in #{formula.table.name}"

    # The grids of a table read its fields again.
    def signal_fields(of)
      by = member.id
      ActiveRecord.after_all_transactions_commit { ActionCable.server.broadcast(Rows::Write.stream(of), { event: :fields, row: nil, changed: {}, by: by }) }
    end

    def refused(field, problems) = Result.new(field: field, problems: problems)

    def next_position = (Field.where(table_id: table.id).maximum(:position) || -1) + 1

    # A copy of field with the new type and cleaned options, to convert with.
    # Retyping to a select with no choices given keeps a select's choices, or
    # makes one choice per distinct value, so text becomes choices, not blanks.
    def retyped(field, type, options)
      raise Field::Type::Invalid, "#{type.to_s.humanize} is not a field type." unless Field.type_class(type.to_s)

      copy = Field.new(table: table, name: field.name, type: type.to_s, key: field.key, primary: field.primary?) # never saved
      current = type.to_s == field.type ? field.options : {}
      copy.options = copy.value_type.clean_options(options, current: current)
      if copy.type.in?(SELECTS) && copy.value_type.choices.empty?
        copy.options =
          if field.type.in?(SELECTS)
            copy.value_type.clean_options({ "choices" => field.value_type.choices }, current: field.options)
          else
            copy.value_type.clean_options({ "choices" => choice_names(field) }, current: {})
          end
      end
      copy.value_type
    end

    # The distinct texts of a field's values, split on commas for multi select.
    def choice_names(field)
      type = field.value_type
      values_of(field, Page.rows.where(parent_id: table.id)).values.compact
        .flat_map { type.text(it).split(",") }.map(&:squish).reject(&:empty?)
        .uniq(&:downcase).first(Field::Types::Choices::MAXIMUM)
    end

    # { row id => value } for every row of the table, trashed rows included
    # (a restore brings them back).
    def values_of(field, rows)
      type = field.value_type
      rows.select(:id, :kind, :vals, :created_at, :updated_at).to_a.to_h { [ it.id, type.read(it) ] }
    end

    def convert(field, target, old)
      source = field.value_type
      old.transform_values { target.convert(it, from: source) }
    end

    # Retyping to autonumber numbers every row in table order.
    def autonumbers_for(field, ids)
      order = Page.where(id: ids).order(:position, :id).pluck(:id)
      field.update!(options: field.options.merge("last" => order.size))
      order.each_with_index.to_h { |id, index| [ id, index + 1 ] }
    end

    def number_rows(field)
      ids = Page.rows.where(parent_id: table.id).pluck(:id)
      writer.replace_field(table, field, autonumbers_for(field, ids), old: {})
    end

    # Of the rows in old ({ row id => value }), how many new gives another value.
    def changed_count(old, new) = old.count { |id, value| new.fetch(id, value) != value }

    # The table's own log (or another's: a partner field's); its activity
    # panel hears of it (M10). One event for the field, never one per row:
    # rows_changed, when the change rewrote values, is how many rows'.
    def log(field, before, after, on: table, rows_changed: nil)
      Change.create!(page: on, field_key: field.key, old_value: before, new_value: after, member: member, import_id: @import&.id)
      kind = before.nil? ? "field.created" : after.nil? ? "field.deleted" : "field.updated"
      payload = { "field_key" => field.key, "field_name" => field.name, "field_type" => field.type, "rows_changed" => rows_changed }.compact
      Event.record!(kind: kind, page: on, table: on, member: member, payload: payload)
      Activity::Signal.new(on).send_after_commit
    end
end
