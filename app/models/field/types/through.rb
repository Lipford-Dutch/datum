# What lookups and rollups share: they read one field of the rows linked
# through one link field of this table. A linked row whose value is an error
# makes theirs an error too, naming the field, as a formula reading a
# formula does ("Margin has an error: Cannot divide by zero.").
module Field::Types::Through
  def self.passed_on(target, error)
    root = error["root"].presence || error["error"]
    { "error" => "#{target&.name || "A linked field"} has an error: #{root}", "kind" => error["kind"].to_s, "root" => root }
  end

  # The link field this one reads through, or nil once it is deleted.
  def link_field
    return @link_field if defined?(@link_field) && @link_field&.key == options["link"]

    @link_field = field.table_id && Field.find_by(table_id: field.table_id, key: options["link"], type: "link")
  end

  # The linked table's field it reads, or nil once it is deleted.
  def target_field
    table = link_field&.value_type&.target
    return nil unless table
    return @target_field if @target_field&.key == options["field"] && @target_field.table_id == table.id

    @target_field = Field.find_by(table_id: table.id, key: options["field"])
  end

  # Why the value cannot be worked out (a field it reads was deleted), or nil.
  def broken
    return options["broken"] if options["broken"]
    return "The link field #{field.name} reads through was deleted. Choose another." unless link_field
    "The field #{field.name} reads from #{link_field.name} was deleted. Choose another." unless target_field
  end

  private
    # [link field, linked field] from options as submitted (link and field
    # keys or names, or through: "link key:field key"), or the current ones.
    def through(raw, current)
      raw = options_hash(raw)
      link_ref, field_ref = raw["through"].to_s.split(":", 2) if raw["through"].present?
      link_ref ||= raw["link"].presence || current["link"]
      field_ref ||= raw["field"].presence || current["field"]
      link = field.table && find_through_field(field.table.fields.select(&:link?), link_ref)
      invalid "needs a link field of this table to read through" unless link
      table = link.value_type.target
      invalid "reads through #{link.name}, whose table was deleted" unless table
      target = find_through_field(table.fields, field_ref)
      invalid "needs a field of #{table.name} to read" unless target
      [ link, target ]
    end

    def find_through_field(fields, ref)
      return unless ref.is_a?(String) || ref.is_a?(Symbol)

      text = ref.to_s
      fields.find { it.key == text } || fields.find { it.name.downcase == text.squish.downcase }
    end
end
