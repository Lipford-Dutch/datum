# Table automation rules (Api::Rules).
class Api::V1::RulesController < Api::V1::BaseController
  def index = render_data(rules.list(params[:table_id], query.hash))
  def show = render_data(rules.read(params[:id]))
  def create = render_data(rules.create(params[:table_id], body), status: :created)
  def update = render_data(rules.update(params[:id], body))
  def destroy = render_data(rules.delete(params[:id]))

  private
    def rules = Api::Rules.new(current_agent)

    def replay(ids, many:) = rules.read(ids.first)
end
