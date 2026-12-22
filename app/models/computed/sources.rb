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
    @own_rows = {}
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

  # Whether field's value reads other rows of its own table: a link to its
  # own table, or a lookup, rollup or formula reading through one, or
  # through another table back to this one. A view's link shows only the
  # rows its view keeps, so such a value could show the others (#103).
  def reads_own_rows?(field)
    @own_rows.fetch(field.id || field.object_id) do
      @own_rows[field.id || field.object_id] = false # so a loop, refused when saved, would end
      @own_rows[field.id || field.object_id] =
        case field.type
        when "link" then field.options["table"] == field.table_id
        when "lookup", "rollup"
          linked_table(field, field.options) == field.table_id || reads(field).any? { tables(it).include?(field.table_id) }
        when "formula" then reads(field).any? { reads_own_rows?(it) }
        else false
        end
    end
  end

  # field and every field its value is worked out from, on this table or
  # another, each once, with how far it is from field (0: field itself).
  # A view link's guard is made from these (View#link_guard).
  def walk(field, depth = 0, seen = Set.new)
    return [] if seen.include?(field.id || field.object_id)

    seen << (field.id || field.object_id)
    feeders =
      case field.type
      when "lookup", "rollup" then [ link_field(field), *reads(field) ].compact
      when "formula" then reads(field)
      else []
      end
    [ [ field, depth ] ] + feeders.flat_map { walk(it, depth + 1, seen) }
  end

  # What makes field's values what they are, as plain data: its key, table,
  # type and the options that decide its values (a formula's text, a
  # lookup's or rollup's link, field and function, a link's table, a date's
  # time, a broken field's sentence, and places only where they round what
  # is stored). Names, choices and display options are not in it.
  # reads_only: what field reads, without what only rounds or times its
  # values: for a field a link shows, which may change its places but not
  # come to carry another field's values.
  def definition(field, reads_only: false)
    deciding = if reads_only then READS
    elsif field.type.in?(ROUNDED) then DECIDING + %w[decimals]
    else DECIDING
    end
    [ field.key, field.table_id, field.type, field.options.slice(*deciding).sort.to_h ]
  end

  # definition of field and of every field it is worked out from.
  def lineage(field) = walk(field).map { definition(it.first) }

  DECIDING = %w[formula link field function table include_time broken result_type].freeze
  ROUNDED = %w[number currency percent].freeze # their places round the values stored
  READS = %w[formula link field function table broken].freeze

  # The fields of table a public link may show: every field but those that
  # name members. Through a view's link, the fields that view shows, in its
  # order, less those, any worked out from a table its maker may not view,
  # and any lookup, rollup or formula reading other rows of this table (a
  # link to it shows only the rows the view keeps: Computed::Reading); and
  # read as the link itself, only those on the list kept with it
  # (Share#guarded_fields), so no field reaches it that no member chose.
  def public_fields(table, view: nil)
    return table.fields.reject { names_members?(it) } unless view

    fields = view.shown_fields.reject { names_members?(it) || (!it.link? && reads_own_rows?(it)) }.select { allowed?(it) }
    link = @access.view_link&.link if @access.respond_to?(:view_link)
    link ? fields.select { it.key.in?(link.guarded_fields) } : fields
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

    # A lookup's or rollup's link field, on its own table.
    def link_field(field) = fields_of(field.table_id).find { it.key == field.options["link"] && it.link? }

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
