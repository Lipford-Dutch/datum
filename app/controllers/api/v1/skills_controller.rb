# GET /api/v1/skill.md — Access-scoped dynamic workspace handbook.
class Api::V1::SkillsController < Api::V1::BaseController
  def show
    query.only!(%w[])
    render plain: Api::Skill.new(current_agent, base_url: request.base_url).render, content_type: "text/markdown; charset=utf-8"
  end
end
