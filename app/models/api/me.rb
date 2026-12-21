# The member a token belongs to (#98: GET /api/v1/me): its id, name, kind
# and role, and for an agent the person it works for, whom "me" in a
# filter means. Never an email address, as in Api::Members.
class Api::Me < Api::Base
  def read = { "data" => json.member(member).merge("role" => member.effective_role) }
end
