# A member of the workspace, stored as their id. Text names a member by
# name or email, ignoring capitals. A new value must be an active member; a
# value stored before its member was deactivated stays, shown as theirs and
# marked deactivated. A bulk copy of a table (copied: true, #96) keeps the
# member its source row holds, whatever has become of them.
class Field::Types::Person < Field::Type
  def self.operators = %w[is is_not is_any_of is_empty is_not_empty]

  def cast(raw, row: nil, copied: false)
    id =
      case raw
      when nil then nil
      when Integer then raw
      when String
        text = raw.strip
        text.match?(/\A\d+\z/) ? text.to_i : member_by_text(text) unless text.empty?
      else not_a_member
      end
    return nil if id.nil?

    member = members[id] || not_a_member
    return id if member.active? || copied || (row && row.values[key] == id)

    invalid "must be an active member: #{member.name} is deactivated"
  end

  def format(value)
    member = value && members[value]
    return "" unless member

    return member.label if member.active?

    "#{member.label} (#{member.removed? ? "removed" : "deactivated"})"
  end

  def text(value) = value.nil? ? "" : members[value]&.name.to_s

  def input(value) = value.to_s

  def sort_sql = "(SELECT lower(members.name) FROM members WHERE members.id = #{sql})"

  # Members are few; read once for this field.
  def members = @members ||= Member.includes(:owner).order(:name).index_by(&:id)

  private
    def member_by_text(text)
      found = members.values.find { it.email&.casecmp?(text) } || members.values.find { it.name.casecmp?(text) }
      found ? found.id : not_a_member
    end

    def not_a_member = invalid("must be a member of this workspace")

    # A filter may name any member, active or not.
    def operand(raw)
      id = raw.to_s.strip.match?(/\A\d+\z/) ? raw.to_s.to_i : member_by_text(raw.to_s.strip)
      members.key?(id) ? id : not_a_member
    end
end
