# A member of the workspace, stored as their id. Text names a member by
# name or email, ignoring capitals.
class Field::Types::Person < Field::Type
  def self.operators = %w[is is_not is_any_of is_empty is_not_empty]

  def cast(raw, row: nil)
    case raw
    when nil then nil
    when Integer then member_by_id(raw)
    when String
      text = raw.strip
      return nil if text.empty?

      text.match?(/\A\d+\z/) ? member_by_id(text.to_i) : member_by_text(text)
    else not_a_member
    end
  end

  def format(value) = value.nil? ? "" : members[value]&.name.to_s

  def text(value) = format(value)

  def input(value) = value.to_s

  def sort_sql = "(SELECT lower(members.name) FROM members WHERE members.id = #{sql})"

  # Members are few; read once for this field.
  def members = @members ||= Member.order(:name).index_by(&:id)

  private
    def member_by_id(id) = members.key?(id) ? id : not_a_member

    def member_by_text(text)
      found = members.values.find { it.email.casecmp?(text) } || members.values.find { it.name.casecmp?(text) }
      found ? found.id : not_a_member
    end

    def not_a_member = invalid("must be a member of this workspace")
end
