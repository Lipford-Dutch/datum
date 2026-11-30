# The change log as sentences: "Sam changed Status from Quoted to Scheduled".
#
# A row's change is a value, read with the field as it was defined when the
# change was made (from the table's own log of definitions), so a select
# choice reads by its name then, and by its name now too when it was renamed
# since. A field deleted since reads by its last name. A member reads by name,
# a date in the member's locale, long text as a short before and after. A
# table's change is a field definition: added, renamed, moved, retyped,
# its choices or options changed, deleted. The author reads by name, whether
# or not they are still active.
#
# One batch reads the table's fields and the definitions of the fields it
# mentions in two queries, however many changes it holds.
#
# A link reads as linking rows (M6): "Sam linked Website refresh to Brindlewood
# Software", "unlinked ... from ...", each row by its title now, read in one
# query for the batch; rows of a table the reader may not view are counted,
# never named.
class Activity::Sentences
  SHORT = 60 # characters of text shown before and after
  RETYPE_WINDOW = 5.seconds # a retype logs its values just before its definition
  ROWS_NAMED = 3 # linked rows named in one sentence; the rest are counted

  # access: the reader's, for the titles of linked rows.
  def initialize(page, changes, access: Access.new(Current.member))
    @page = page
    @access = access
    @table = page.table? ? page : page.parent
    @fields = Field.where(table_id: @table.id).to_a.index_by(&:key)
    @changes = changes
    keys = changes.map(&:field_key).uniq
    @history = keys.empty? ? {} : Change.where(page_id: @table.id, field_key: keys).order(:created_at, :id).to_a.group_by(&:field_key)
    @bound = {}
  end

  def for(change)
    actor = self.class.actor_name(change, access: @access)
    return import_sentence(actor, change) if change.import_id

    @page.table? ? definition_sentence(actor, change) : value_sentence(actor, change)
  end

  # Who made a change, by name: the one place a change's actor is named.
  # A member reads by name (deactivated or not), an agent marked as one with
  # its owner's name (M11: "Sync bot (agent of Sam)"); a public form as "Public
  # form: New lead" (by its view's name now, or "a deleted form"); a
  # rule as "Rule: Paid when done" (M12; by its name now, or for a rule with
  # none its sentence built for the reader, access; or "a deleted rule"); a
  # change with none reads "Someone".
  def self.actor_name(change, access: nil)
    return change.member.label if change.member
    return "Public form: #{change.form&.name || "a deleted form"}" if change.form_id
    return "Rule: #{change.rule&.label(access: access) || "a deleted rule"}" if change.rule_id

    "Someone"
  end

  private
    # --- An import (M13): its changes show as one entry. "Sam imported 9,998
    # rows from jobs.csv" on the table, "Sam imported this row from jobs.csv"
    # on a row.

    def import_sentence(actor, change)
      import = imports[change.import_id]
      file = import&.filename || "a file"
      return "#{actor} imported this row from #{file}" unless @page.table?
      return "#{actor} started importing #{file}" unless import&.state == "done"

      "#{actor} imported #{ActionController::Base.helpers.pluralize(import.imported, "row")} from #{file}"
    end

    def imports
      @imports ||= Import.where(id: @changes.filter_map(&:import_id).uniq).index_by(&:id)
    end

    # --- A row: one field's value.

    def value_sentence(actor, change)
      before = field_then(change.field_key, change.created_at)
      after = retyped_after(change.field_key, change.created_at) || before
      name = name_of(change.field_key)
      old, new = change.old_value, change.new_value

      if after.type == "link" && before.type == "link"
        link_sentence(actor, after, Array(old), Array(new))
      elsif after.type == "checkbox" && before.type == "checkbox"
        new ? "#{actor} ticked #{name}" : "#{actor} unticked #{name}"
      elsif old.nil?
        "#{actor} set #{name} to #{describe(after, new)}"
      elsif new.nil?
        "#{actor} cleared #{name} (it was #{describe(before, old)})"
      else
        "#{actor} changed #{name} from #{describe(before, old)} to #{describe(after, new)}"
      end
    end

    # "Sam linked Website to Brindlewood and unlinked it from Ashgrove".
    def link_sentence(actor, field, old, new)
      added = new - old
      removed = old - new
      parts = []
      parts << "linked #{@page.name.presence || "Untitled"} to #{rows_named(field, added)}" if added.any?
      if removed.any?
        parts << "#{added.any? ? "unlinked it" : "unlinked #{@page.name.presence || "Untitled"}"} from #{rows_named(field, removed)}"
      end
      parts.any? ? "#{actor} #{parts.join(" and ")}" : "#{actor} reordered #{field.name}"
    end

    def rows_named(field, ids)
      target = field.options["table"]
      return ActionController::Base.helpers.pluralize(ids.size, "row") + " you cannot see" unless linked_visible?(target)

      titles = ids.first(ROWS_NAMED).map { linked_titles.fetch(it, "a row deleted since").presence || "Untitled" }
      titles << ActionController::Base.helpers.pluralize(ids.size - ROWS_NAMED, "more row") if ids.size > ROWS_NAMED
      titles.to_sentence
    end

    def linked_visible?(table_id)
      @visible ||= {}
      @visible.fetch(table_id) do
        table = Page.find_by(id: table_id, kind: "table")
        @visible[table_id] = table.present? && @access.allow?(:view, table)
      end
    end

    # The titles of every row the batch's links name, in one query.
    def linked_titles
      @linked_titles ||= begin
        ids = @changes.select { @fields[it.field_key]&.link? }.flat_map { Array(it.old_value) + Array(it.new_value) }.uniq
        ids.empty? ? {} : Page.rows.where(id: ids).pluck(:id, :title).to_h
      end
    end

    # A value as a member reads it, with the field as it was defined then.
    def describe(field, value)
      text =
        case field.type
        when "single_select", "multi_select" then choices_then_and_now(field, value)
        when "date" then date(field, value)
        when "text", "long_text", "url", "email", "phone" then value.to_s.squish.truncate(SHORT, separator: " ")
        when "attachment" then files(value)
        else field.value_type.format(value)
        end
      text.presence || "blank"
    end

    # "Proposal", or "Proposal (now Quote)" when the choice was renamed since.
    def choices_then_and_now(field, value)
      then_names = field.value_type.format(value)
      current = @fields[field.key]
      return then_names unless current && current.type == field.type

      now_names = Array(value).map { |id| current.value_type.choices.find { it["id"] == id }&.fetch("name") }
      renamed = Array(value).zip(now_names).select { |id, now| now && now != field.value_type.format(id) }
      renamed.empty? ? then_names : "#{then_names} (now #{renamed.map(&:last).join(", ")})"
    end

    def date(field, value)
      if field.options["include_time"] == true
        "#{I18n.l(Time.iso8601(value).utc, format: :long)} UTC"
      else
        I18n.l(Date.iso8601(value), format: :long)
      end
    rescue ArgumentError
      value.to_s
    end

    def files(value)
      ids = Array(value)
      names = ids.first(3).filter_map { ActiveStorage::Blob.find_signed(it)&.filename&.to_s }
      names << "#{ids.size - 3} more" if ids.size > 3
      names.any? ? names.join(", ") : ActionController::Base.helpers.pluralize(ids.size, "file")
    end

    # The field as it was defined when a change at time was made.
    def field_then(key, time)
      definition = history(key).reverse_each.lazy.select { it.created_at <= time }
        .map { it.new_value || it.old_value }.find { it&.key?("type") }
      definition ? bound(key, definition) : (@fields[key] || bound(key, last_definition(key)))
    end

    # A retype logs each converted value just before the new definition, so a
    # value changed by one reads its new value with the new type.
    def retyped_after(key, time)
      entry = history(key).find { it.created_at > time }
      return unless entry && entry.created_at - time < RETYPE_WINDOW
      return unless entry.old_value&.key?("type") && entry.new_value&.key?("type")
      return if entry.old_value["type"] == entry.new_value["type"]

      bound(key, entry.new_value)
    end

    # --- A table: one field's definition.

    def definition_sentence(actor, change)
      old, new = change.old_value, change.new_value
      if old.nil?
        "#{actor} added the field #{new["name"]} (#{type_label(new["type"])})"
      elsif new.nil?
        "#{actor} deleted the field #{old["name"]}"
      elsif old.key?("position")
        "#{actor} moved the field #{name_of(change.field_key)}"
      elsif old["name"] != new["name"]
        "#{actor} renamed the field #{old["name"]} to #{new["name"]}"
      elsif old["type"] != new["type"]
        "#{actor} changed the type of #{new["name"]} from #{type_label(old["type"])} to #{type_label(new["type"])}"
      elsif old.dig("options", "choices") != new.dig("options", "choices")
        "#{actor} changed the choices of #{new["name"]}"
      else
        "#{actor} changed the options of #{new["name"]}"
      end
    end

    def type_label(type) = Field.type_class(type)&.label || type.to_s.humanize

    # --- Shared.

    def history(key) = @history.fetch(key, [])

    # The field's name now, or its last name if it was deleted since.
    def name_of(key)
      @fields[key]&.name || last_definition(key)&.fetch("name", nil) || "a deleted field"
    end

    def last_definition(key)
      history(key).reverse_each.lazy.map { it.new_value || it.old_value }.find { it&.key?("name") }
    end

    # A field (never saved) with a past definition, to read values with; one
    # per definition, so its type's lookups (members, choices) run once.
    def bound(key, definition)
      definition ||= { "name" => "a deleted field", "type" => "text", "options" => {} }
      @bound[[ key, definition ]] ||= Field.new(table: @table, key: key, name: definition["name"],
        type: definition["type"], options: definition["options"] || {})
    end
end
