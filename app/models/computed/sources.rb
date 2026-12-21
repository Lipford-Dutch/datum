# The one rule for what a member may do with a field's value: they may see
# or use it only if they may view every table it is derived from. A link's
# value comes from its linked table; a lookup's or rollup's from that table
# and from whatever the field it reads is derived from; a formula's from
# everything it reads, on its table and, through lookups and rollups, on
# others. Worked out once per field definition (not per row) and kept for
# this object's life; who may view each table is asked once per table.
#
# A member who may not: the cell shows only a count (Computed::Reading), and
# the field cannot be filtered, sorted or grouped by (Rows::Query), shown in
# the formula editor's preview (Computed::Check), or read by a new link,
# lookup, rollup or formula they make (Fields::Shape). The sentence never
# names the other table.
#
# A view's public link (#103) may see a table its maker may view now
# (Access#vouched?), so the view's links, lookups and rollups read as
# values; once the maker may not, they are left out of what it shows
# (public_fields).
class Computed::Sources
  def initialize(access)
    @access = access
    @tables = {}
    @fields = {}
    @visible = {}
    @people = {}
  end

  # The ids of the tables field's value is derived from, besides its own.
  # options: the options it is about to have (a field being made or changed).
  def tables(field, options: field.options, seen: Set.new)
    memo = options.equal?(field.options) && field.persisted?
    return @tables[field.id] if memo && @tables.key?(field.id)
    return Set.new if seen.include?(field.key || field.object_id)

    seen = seen + [ field.key || field.object_id ]
    found = derive(field, options, seen) - [ field.table_id ]
    memo ? (@tables[field.id] = found) : found
  end

  # Whether this reader may see and use field's value.
  def allowed?(field, options: field.options)
    return true unless field.type.in?(%w[link lookup rollup formula])

    tables(field, options: options).all? { visible?(it) }
  end

  # Whether field's value is, or is worked out from, a person field, so
  # showing it could show a member's name: through any formulas, lookups and
  # rollups in between. Public links leave such fields out (public_fields).
  def names_members?(field)
    @people.fetch(field.id) do
      @people[field.id] = false # so a loop, refused when saved, would end
      @people[field.id] = field.type == "person" || reads(field).any? { names_members?(it) }
    end
  end

  # The fields of table a public link may show: every field but those that
  # name members. Through a view's link, the fields that view shows, in its
  # order, less those and any worked out from a table its maker may not view.
  def public_fields(table, view: nil)
    return table.fields.reject { names_members?(it) } unless view

    view.shown_fields.reject { names_members?(it) }.select { allowed?(it) }
  end

  # How a table is named to this reader: by its name when they may view it,
  # otherwise "a table you cannot see", so no sentence carries a hidden
  # table's name.
  def table_name(table)
    table = Page.find_by(id: table, kind: "table") unless table.nil? || table.is_a?(Page)
    return HIDDEN_TABLE unless table && visible?(table.id)

    table.name.presence || "Untitled"
  end

  # A field of another table, as this reader may name it: "Total (in
  # Customers)", or "a field you cannot see".
  def field_name(field)
    return HIDDEN_FIELD unless field.table_id && visible?(field.table_id) && field.table

    "#{field.name} (in #{field.table.name.presence || "Untitled"})"
  end

  HIDDEN_TABLE = "a table you cannot see".freeze
  HIDDEN_FIELD = "a field you cannot see".freeze

  # The sentence a refused use gets: "You cannot filter by Cust phone: …".
  def self.refusal(doing, field) = "You cannot #{doing} #{field.name}: it shows data you do not have access to."

  private
    def derive(field, options, seen)
      case field.type
      when "link" then Set[options["table"]].compact
      when "lookup", "rollup"
        target_table = linked_table(field, options)
        return Set.new unless target_table

        reads(field, options).reduce(Set[target_table]) { |set, target| set + tables(target, seen: seen) }
      when "formula" then reads(field, options).reduce(Set.new) { |set, read| set + tables(read, seen: seen) }
      else Set.new
      end
    end

    # The fields a computed field reads: a formula's on its own table, a
    # lookup's or rollup's on the linked one.
    def reads(field, options = field.options)
      case field.type
      when "lookup", "rollup"
        target_table = linked_table(field, options)
        target_table ? fields_of(target_table).select { it.key == options["field"] } : []
      when "formula"
        own = fields_of(field.table_id).index_by(&:key)
        Computed::Formulas.keys_in(options["formula"]).filter_map { own[it] }
      else []
      end
    end

    # The id of the table a lookup or rollup reads through its link.
    def linked_table(field, options)
      fields_of(field.table_id).find { it.key == options["link"] && it.link? }&.options&.dig("table")
    end

    def fields_of(table_id) = @fields[table_id] ||= Field.where(table_id: table_id).ordered.to_a

    # A table that no longer exists holds nothing to hide.
    def visible?(table_id)
      @visible.fetch(table_id) do
        table = Page.find_by(id: table_id, kind: "table")
        @visible[table_id] = table.nil? || @access.allow?(:view, table) || @access.vouched?(table)
      end
    end

    public :visible?
end
