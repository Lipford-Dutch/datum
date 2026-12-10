# An agent's API tokens: made (shown once) and revoked by the agent's own person.
class Accounts::Agents::TokensController < ApplicationController
  before_action :set_agent

  def create
    token = Token.issue(@agent, name: params.dig(:token, :name).to_s, expires_in_days: params.dig(:token, :expires_in_days))
    if token.persisted?
      redirect_to account_agents_path, flash: { link: token.token, link_button: "Copy token", link_kind: "agent_token",
        link_label: "API token #{token.name} for #{@agent.name}#{", until #{Clock.day(token.expires_at)}" if token.expires_at}." }
    else
      redirect_to account_agents_path, alert: token.errors.full_messages.to_sentence
    end
  end

  def destroy
    token = @agent.tokens.find_by(id: params[:id])
    return render_not_found unless token

    token.revoke
    redirect_to account_agents_path, notice: "The token #{token.name} is revoked."
  end

  private
    def set_agent
      @agent = Member.agents_only.find_by(id: params[:agent_id])
      render_not_found unless @agent && Current.member.manages?(@agent)
    end
end
