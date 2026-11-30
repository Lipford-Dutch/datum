# Agents (M11), under the account: a person adds agents of their own, sets
# their role (at most the person's own) and their tokens, and deactivates
# them; an owner sees every agent and may deactivate any. The rules are in
# Member (manages?, oversees?, add_agent); this only reads the form.
class Accounts::AgentsController < ApplicationController
  before_action :set_agent, only: :update

  def index
    @agents = Current.member.visible_agents
  end

  def create
    agent = Member.add_agent(owner: Current.member, name: params.dig(:agent, :name).to_s, role: params.dig(:agent, :role).to_s)
    if agent.persisted?
      redirect_to account_agents_path, notice: "#{agent.name} is added. Make a token for it to use the API."
    else
      redirect_to account_agents_path, alert: agent.errors.full_messages.to_sentence
    end
  end

  def update
    if @agent.update(role: params.dig(:agent, :role).to_s)
      redirect_to account_agents_path, notice: "#{@agent.name} now has the role #{@agent.role}."
    else
      redirect_to account_agents_path, alert: @agent.errors.full_messages.to_sentence
    end
  end

  private
    # Only the agent's own person changes it; anyone else gets 404.
    def set_agent
      @agent = Member.agents_only.find_by(id: params[:id])
      render_not_found unless @agent && Current.member.manages?(@agent)
    end
end
