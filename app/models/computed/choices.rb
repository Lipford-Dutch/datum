# What a new link, lookup or rollup can name, for the forms that add one:
# the tables the member may change (a link changes both tables' fields), and
# for each link field of this table, the linked table's fields a lookup can
# show and a rollup can roll up.
class Computed::Choices
  TABLES = 200

  def initialize(table, access)
    @table = table
    @access = access
  end

  def tables
    @tables ||= @access.visible.where(kind: "table").order(:title, :id).limit(TABLES).to_a.select { @access.allow?(:edit, it) }
  end

  # [{ link field, linked table, its fields }] for the links of this table.
  def throughs
    @throughs ||= @table.fields.select(&:link?).filter_map do |link|
      target = link.value_type.target
      next unless target && @access.allow?(:view, target)

      { link: link, table: target, fields: target.fields.to_a }
    end
  end

  def as_json(*)
    {
      tables: tables.map { { id: it.id, name: it.name } },
      links: throughs.map do |through|
        { key: through[:link].key, name: through[:link].name, table: through[:table].name,
          fields: through[:fields].map { { key: it.key, name: it.name, type: it.type,
            shown: !it.type.in?(Field::Types::Lookup::NOT_SHOWN), rolled: rolled?(it) } } }
      end,
      functions: Field::Types::Rollup::FUNCTIONS.map { |key, label| { key: key, label: label } }
    }
  end

  # Whether a rollup can sum it (counts work on any field).
  def rolled?(field)
    field.type.in?(Field::Types::Rollup::NUMBERS) || (field.type == "formula" && field.options["result_type"] == "number")
  end
end
