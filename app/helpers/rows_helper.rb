module RowsHelper
  # What a form input for field starts with: the member's own text when the
  # form came back with problems, otherwise the row's value.
  def value_input(field, row, submitted)
    return submitted[field.key] if submitted&.key?(field.key)

    field.value_type.input(field.value_type.read(row))
  end

  # What a web address, email address or phone number opens, or nil: only a
  # web page (http or https), an email or a call, whatever was written
  # (web_address.js answers the same in the grid).
  def value_address(field, value)
    text = value.to_s.strip
    case field.type
    when "url"
      uri = URI.parse(text)
      text if uri.is_a?(URI::HTTP) && uri.host.present?
    when "email"
      "mailto:#{ERB::Util.url_encode(text).sub("%40", "@")}" if text.match?(/\A[^\s@<>"?&]+@[^\s@<>"?&]+\z/)
    when "phone"
      number = text.gsub(/[^\d+*#,;]/, "")
      "tel:#{number.gsub("#", "%23")}" if number.match?(/\d/)
    end
  rescue URI::InvalidURIError
    nil
  end

  # M6: links and computed values read for whoever is reading (access): a
  # linked table they may not view shows a count, never a title or value.
  # One reading per table and set of rows, so a page of rows reads its
  # linked titles once.
  def reading_for(table, rows)
    (@readings ||= {})[[ table.id, rows.map(&:id) ]] ||= Computed::Reading.new(table, table.fields.to_a, rows, access)
  end

  # A link's or a computed field's value as text, and its error's sentence.
  def shown_value(field, row, rows: [ row ], table: row.parent)
    reading_for(table, rows).text(field, row)
  end

  def value_error(field, row)
    field.computed? ? field.value_type.error_message(field.value_type.read(row)) : nil
  end

  # The members a person field can name: the active ones, and whoever it names now.
  def person_choices(field, row)
    type = field.value_type
    current = type.read(row)
    type.members.values.select { it.active? || it.id == current }.map { [ type.format(it.id), it.id ] }
  end
end
