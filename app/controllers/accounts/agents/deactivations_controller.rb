# Deactivating an agent: its tokens stop at once. Reactivating it: those not
# revoked or expired work again. Its own person or any owner may do either.
class Accounts::Agents::DeactivationsController < ApplicationController
  before_action :set_agent

  def create
    @agent.deactivate
    redirect_to account_agents_path, notice: "#{@agent.name} is deactivated; its tokens no longer work."
  end

  def destroy
    if @agent.reactivate
      redirect_to account_agents_path, notice: "#{@agent.name} is active again."
    else
      redirect_to account_agents_path, alert: "#{@agent.errors.full_messages.to_sentence}."
    end
  end

  private
    def set_agent
      @agent = Member.agents_only.find_by(id: params[:agent_id])
      render_not_found unless @agent && Current.member.oversees?(@agent)
    end
end
