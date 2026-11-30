# The text search reads from a page (M13): what is indexed, and what a
# snippet is built from. A page's title, and its body as plain text; a row's
# title, its text-like field values and its body. Only the fields of a row's
# own table are read, never a link, lookup, rollup or formula, so whoever may
# view the table may see all of it (Computed::Sources). From a body only its
# words: a mention, an embedded view or a file adds nothing, so a body never
# carries a member's or another table's name into the index.
module Search::Text
  # Field types whose values are text a member would search for.
  TYPES = %w[text long_text email url phone single_select multi_select].freeze

  def self.searched?(field) = field.type.in?(TYPES) && !field.primary?

  # Whether a change to keys changes what a row's entry holds (its title or a searched value).
  def self.affected?(fields, keys) = fields.any? { (it.primary? || searched?(it)) && keys.include?(it.key) }

  # The body of a page as plain text, without its attachments.
  def self.body(rich_text)
    content = rich_text&.body
    return "" if content.blank?

    content.render_attachments { "" }.fragment.to_plain_text.squeeze("\n").strip
  end

  # [[field, text]] for a row's text-like values that are not blank.
  def self.values(row, fields)
    fields.select { searched?(it) }.filter_map do |field|
      text = field.value_type.format(field.value_type.read(row))
      [ field, text ] if text.present?
    end
  end
end
