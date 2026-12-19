class AddSigningFormatToWebhooksAndDeliveries < ActiveRecord::Migration[8.1]
  def change
    add_column :webhooks, :signing_format, :string, null: false, default: "datum"
    add_column :deliveries, :signing_format, :string, null: false, default: "datum"
  end
end
