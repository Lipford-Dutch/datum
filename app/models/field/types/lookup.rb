# Through one link field of this table, one field of the linked rows: a
# list, one value per linked row (in the link's order, rows in the trash left
# out). Kept in vals as a cache that the write path refreshes, so reading a
# block of rows stays one query; the links table is the truth.
#
# Options: link (the key of a link field of this table) and field (the key
# of a field of the linked table). A lookup shows plain values: not a link,
# another lookup or files (lookups through two links are not in v1).
class Field::Types::Lookup < Field::Type
  include Field::Types::Computed
  include Field::Types::Through

  NOT_SHOWN = %w[link lookup attachment].freeze

  def self.option_specs
    [ { name: "link", label: "Link field", kind: :link, default: nil },
      { name: "field", label: "Field to show", kind: :linked_field, default: nil } ]
  end

  def clean_options(raw, current: {})
    link, target = through(raw, current)
    if target.type.in?(NOT_SHOWN)
      invalid "cannot show #{target.name}: a lookup shows a plain value, not #{Field.type_class(target.type).label.downcase} " \
        "(use a formula for more)"
    end
    { "link" => link.key, "field" => target.key }
  end

  def value_kind = :list

  # The values, each as the looked-up field reads it.
  def format(value)
    return "Error" if error?(value)

    type = target_field&.value_type
    Array(value).map { type ? type.format(it) : it.to_s }.reject(&:empty?).join(", ")
  end

  def text(value) = format(value)

  # The grid draws each value with the looked-up field's own cell.
  def public_options
    target = target_field
    options.merge("target" => target && { "name" => target.name, "type" => target.type, "cell" => target.value_type.cell,
      "options" => target.value_type.public_options })
  end
end
