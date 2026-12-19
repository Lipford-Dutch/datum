# Rows of a table (another or this one). The links table is the source of
# truth (one line per side, Link); a row's value mirrors its lines for this
# field, as a list of row ids in order, so a block of rows reads without a
# join. Every link field has a partner on the other table, the same links
# seen from that side; Rows::Write keeps both in step in one transaction.
#
# Options: table (the linked table's id), partner (the partner field's id)
# and many (false: one row at most).
#
# A submitted value is a list of row ids (replacing the list; the row form
# adds titles to it), { add: [ids], remove: [ids] } (changing one item at a
# time, as the grid sends it), or text: rows named by title, as a paste
# sends them.
#
# A filter (#77) names linked rows by id: "has any of" keeps the rows linked
# to at least one of them, "has none of" the rows linked to none. Only a
# reader who may view the linked table may filter by it at all
# (Computed::Sources, asked by Rows::Query), so an id never tells anyone
# else whether a row exists. A rule cannot compare with rows.
class Field::Types::Link < Field::Type
  MAXIMUM_FILTER_ROWS = 100

  def self.operators = %w[has_any_of has_none_of is_empty is_not_empty]

  def self.rule_operators = %w[is_empty is_not_empty]

  def self.sortable? = false

  def self.takes_access? = true

  def self.option_specs
    [ { name: "table", label: "Linked table", kind: :table, default: nil },
      { name: "many", label: "Allow more than one row", kind: :boolean, default: true } ]
  end

  # The linked table, or nil when it was deleted for good.
  def target = @target ||= Page.find_by(id: options["table"], kind: "table")

  def partner = @partner ||= Field.find_by(id: options["partner"])

  def many? = options["many"] != false

  # The table and partner are set when the field is made (Fields::Shape);
  # only "many" can change later.
  # Each is checked for its shape (a table id is a whole number, many is
  # true or false), so a list or an object sent through the API is refused
  # with a sentence rather than read as something else.
  def clean_options(raw, current: {})
    raw = options_hash(raw)
    many = raw.key?("many") ? flag(raw["many"]) : current.fetch("many", true)
    current.slice("table", "partner").merge("table" => (current["table"] || table_id(raw["table"])), "many" => many)
  end

  # A table's id as sent: a whole number, or its digits as text; nil when blank.
  def table_id(given)
    return nil if given.nil? || given == ""
    return given if given.is_a?(Integer) && given.positive?
    return given.to_i if given.is_a?(String) && given.strip.match?(/\A\d{1,18}\z/)

    raise Field::Type::Invalid, "#{field.name.presence || "A link"} needs the id of a table to link to, as a whole number."
  end

  def flag(given)
    return given if given == true || given == false
    return given.strip.downcase.in?(%w[true 1 yes on]) if given.is_a?(String) && given.strip.downcase.in?(%w[true 1 yes on false 0 no off])

    raise Field::Type::Invalid, "Allow more than one row must be true or false."
  end

  # access: who is writing (Rows::Write's Access), so a member links only
  # rows of a table they may view. That is asked first, before any title or
  # id is looked up, and refused with one sentence that names neither the
  # table nor what is in it.
  def cast(raw, row: nil, access: nil)
    current = row ? Array(row.values[key]) : []
    # nil on a link that holds nothing changes nothing (a new row, a form
    # that leaves it out); nil on one that holds rows clears them, which
    # also changes rows of the other table.
    allowed!(access) unless raw.nil? && current.empty?
    ids =
      case raw
      when nil then []
      when Hash, ActionController::Parameters then changed_list(raw.to_h.stringify_keys, current)
      when Array then raw.reject { it.is_a?(String) && it.strip.empty? }.flat_map { it.is_a?(String) && !it.strip.match?(/\A\d+\z/) ? by_title(it) : [ row_id(it) ] }
      when Integer then [ raw ]
      when String then raw.strip.empty? ? [] : by_title(raw)
      else invalid "takes rows of #{target_name}"
      end
    ids = ids.uniq
    invalid "takes one row" if ids.size > 1 && !many?
    check_rows(ids)
    ids.presence
  end

  # The sentence for a member who may not view the linked table (or one
  # that is gone): the same either way, naming nothing.
  def hidden_sentence = "#{field.name} links to rows you cannot see."

  # The one check for every write to a link, whatever the path (a cell, a
  # paste, clearing a selection): the writer may view the linked table.
  # access nil: datum itself (deleting rows for good).
  def writable_by?(access) = access.nil? || (target.present? && access.allow?(:view, target))

  # The ids; Rows::Json sends each row's title, for a reader who may see them.
  def json(value) = value

  # Without a reader's access, only a count: titles go through Rows::Json.
  def format(value) = value.blank? ? "" : ActionController::Base.helpers.pluralize(Array(value).size, "row")

  def text(value) = format(value)

  def input(value) = Array(value).map(&:to_s)

  def convert(_value, from:) = nil

  def filter_sql(op, raw)
    case op
    when "is_empty" then [ "(#{sql} IS NULL OR json_array_length(#{sql}) = 0)" ]
    when "is_not_empty" then [ "json_array_length(#{sql}) > 0" ]
    when "has_any_of", "has_none_of"
      linked = "SELECT 1 FROM json_each(pages.vals, '$.\"#{key}\"') AS linked WHERE linked.value IN (?)"
      [ op == "has_any_of" ? "EXISTS (#{linked})" : "NOT EXISTS (#{linked})", filter_rows(raw) ]
    else super
    end
  end

  def rule_operators = self.class.rule_operators

  private
    # A filter's rows: ids as whole numbers (or their digits), one at least.
    # Whether each exists is not checked: one that does not matches nothing.
    def filter_rows(raw)
      raw = raw.values if raw.is_a?(Hash)
      ids = Array(raw).map { it.is_a?(Integer) ? it : Integer(it.to_s.strip, 10) }.uniq
      invalid "needs at least one row to compare with" if ids.empty?
      invalid "can be compared with at most #{MAXIMUM_FILTER_ROWS} rows" if ids.size > MAXIMUM_FILTER_ROWS
      ids
    rescue ArgumentError, TypeError
      invalid "is compared with rows by id, as whole numbers"
    end

    def target_name = target&.name.presence || "the linked table"

    def changed_list(ops, current)
      unknown = ops.keys - %w[add remove]
      invalid "changes with add and remove, lists of row ids" if unknown.any?

      removed = Array(ops["remove"]).map { row_id(it) }
      added = Array(ops["add"]).map { row_id(it) }
      kept = current - removed
      many? ? kept + (added - kept) : (added.last ? [ added.last ] : kept)
    end

    def row_id(raw)
      Integer(raw.to_s, 10)
    rescue ArgumentError, TypeError
      invalid "takes rows of #{target_name}, by id"
    end

    # Pasted text: a row's title, or titles separated by commas.
    def by_title(text)
      rows = live_rows
      exact = rows.where("lower(title) = lower(?)", text.strip).order(:position, :id).limit(1).pluck(:id)
      return exact if exact.any?

      text.split(",").map(&:strip).reject(&:empty?).map do |title|
        rows.where("lower(title) = lower(?)", title).order(:position, :id).limit(1).pick(:id) ||
          invalid("has no row called #{title.truncate(40)} in #{target_name}")
      end
    end

    def allowed!(access)
      raise Field::Type::Invalid, hidden_sentence unless writable_by?(access)
    end

    def check_rows(ids)
      return if ids.empty?

      invalid "links to a table that was deleted" unless target
      # Rows found once stay found for this field's write (one transaction).
      @found ||= Set.new
      @found.merge(live_rows.where(id: ids - @found.to_a).pluck(:id)) if (ids - @found.to_a).any?
      missing = ids.reject { @found.include?(it) }
      invalid "takes rows of #{target_name}: #{missing.first} is not one of them" if missing.any?
    end

    def live_rows = target ? Page.rows.untrashed.where(parent_id: target.id) : Page.none
end
