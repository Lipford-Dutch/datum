module RowsHelper
  # What a form input for field starts with: the member's own text when the
  # form came back with problems, otherwise the row's value.
  def value_input(field, row, submitted)
    return submitted[field.key] if submitted&.key?(field.key)

    field.value_type.input(field.value_type.read(row))
  end

  # The members a person field can name: the active ones, and whoever it names now.
  def person_choices(field, row)
    type = field.value_type
    current = type.read(row)
    type.members.values.select { it.deactivated_at.nil? || it.id == current }.map { [ it.name, it.id ] }
  end
end
