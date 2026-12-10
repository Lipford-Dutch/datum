# PATCH /api/v1/rules/:id/switch — switch a rule on or off.
class Api::V1::Rules::SwitchesController < Api::V1::BaseController
  def update = render_data(Api::Rules.new(current_agent).switch(params[:rule_id], body))
end
