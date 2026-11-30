# Deactivating an agent: its tokens stop at once. Its own person or any owner may.
class Accounts::Agents::DeactivationsController < ApplicationController
  def create
    agent = Member.agents_only.find_by(id: params[:agent_id])
    return render_not_found unless agent && Current.member.oversees?(agent)

    agent.deactivate
    redirect_to account_agents_path, notice: "#{agent.name} is deactivated; its tokens no longer work."
  end
end
