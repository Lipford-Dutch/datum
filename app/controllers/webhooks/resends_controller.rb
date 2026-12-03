# "Send again": a delivery tried once more, now, whatever came of it before.
class Webhooks::ResendsController < ApplicationController
  require_role :editor

  def create
    webhook = Webhook.find_by(id: params[:webhook_id]) or return render_not_found
    delivery = webhook.deliveries.find_by(id: params[:delivery_id]) or return render_not_found
    return render_not_found unless delivery.shown_to?(Current.member)

    delivery.send_again!
    redirect_to webhook_path(webhook), notice: "Delivery #{delivery.id} is being sent again."
  end
end
