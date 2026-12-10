# Active workspace members through the API (v0.2.0: GET /api/v1/members).
# Never exposes email addresses.
class Api::Members < Api::Base
  def list(params)
    params = input(params).only!(%w[offset limit])
    paging = Api::Paging.new(params)
    scope = Member.active.includes(:owner).order(:id)
    members = paging.page(scope).to_a
    paging.list(members.map { serialize(it) }, scope.count)
  end

  private
    def serialize(member)
      json.member(member).merge("role" => member.role)
    end
end
