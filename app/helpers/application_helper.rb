module ApplicationHelper
  # Up to two uppercase initials for the header avatar badge.
  def member_initials(member)
    parts = member.name.to_s.split
    return "?" if parts.empty?

    if parts.size > 1
      "#{parts.first[0]}#{parts.last[0]}".upcase
    else
      parts.first[0, 2].to_s.upcase
    end
  end
end
