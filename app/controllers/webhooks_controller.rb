# Webhooks (M11), for owners and editors (#54): adding one (its secret shown once), its
# deliveries with each attempt, switching it off and on, and deleting it.
# The rules are in Webhook and Webhooks::Address (private addresses are an
# owner's choice); this only reads the form.
class WebhooksController < ApplicationController
  require_role :editor
  before_action :set_webhook, only: %i[ show update destroy ]
  before_action :owners_private_webhook, only: %i[ update destroy ]

  DELIVERIES_SHOWN = 50

  def index
    @webhooks = Webhook.order(:created_at, :id).to_a
    @tables = Access.new(Current.member).visible.where(kind: "table").order(:title, :id).limit(500).to_a
  end

  def create
    webhook = Webhook.new(created_by: Current.member, **settings)
    if webhook.save
      header = webhook.standard_webhooks? ? "webhook-signature" : "X-Datum-Signature"
      redirect_to webhook_path(webhook), flash: { link: webhook.secret, link_button: "Copy secret",
        link_label: "The secret for #{webhook.url}: each delivery is signed with it (#{header})." }
    else
      redirect_to webhooks_path, alert: webhook.errors.full_messages.to_sentence
    end
  end

  def show
    recent = @webhook.deliveries.includes(:tries).order(created_at: :desc, id: :desc).limit(DELIVERIES_SHOWN).to_a
    @deliveries = recent.select { it.shown_to?(Current.member) }
  end

  # Switching it on or off, or a new secret.
  def update
    if params[:switch] == "off"
      @webhook.switch_off!("Switched off by #{Current.member.name}.")
      redirect_to webhook_path(@webhook), notice: "The webhook is off."
    elsif params[:switch] == "on"
      if @webhook.switch_on!
        redirect_to webhook_path(@webhook), notice: "The webhook is on."
      else
        redirect_to webhook_path(@webhook), alert: Webhook::NO_TABLES
      end
    elsif params[:secret] == "new"
      redirect_to webhook_path(@webhook), flash: { link: @webhook.regenerate_secret!, link_button: "Copy secret",
        link_label: "The new secret for #{@webhook.url}. Deliveries are signed with it from now on." }
    else
      redirect_to webhook_path(@webhook)
    end
  end

  def destroy
    @webhook.destroy
    redirect_to webhooks_path, notice: "The webhook to #{@webhook.url} is deleted."
  end

  private
    def set_webhook
      @webhook = Webhook.find_by(id: params[:id]) or render_not_found
    end

    # One an owner let reach private addresses is only theirs to change:
    # anyone else sees it and its deliveries.
    def owners_private_webhook
      return if @webhook.changeable_by?(Current.member)

      redirect_to webhook_path(@webhook), alert: "Only an owner can change a webhook that may reach private addresses."
    end

    def settings
      given = params.fetch(:webhook, {})
      tables = given[:tables] == "some" ? Array(given[:table_ids]).filter_map { Integer(it.to_s, 10) rescue nil }.uniq : nil
      events = Array(given[:events]).map(&:to_s) & Webhook::EVENTS
      signing_format = given[:signing_format].to_s.presence || "datum"
      { url: given[:url].to_s.strip, table_ids: tables, events: events, allow_private: given[:allow_private] == "1", signing_format: signing_format }
    end
end
