require "test_helper"

# Webhooks (M11): a delivery is queued in the write's transaction, signed,
# sent after commit, retried, and its webhook switched off after a day of
# failures; recalculation on its own fires nothing.
class WebhooksTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @listener = WebhookListener.new
    @jobs = create_jobs_table
  end

  teardown { @listener.close }

  test "a write queues one delivery in its own transaction: rolled back, nothing is queued or sent" do
    webhook = create_webhook(@listener.url)
    Page.transaction do
      Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
      assert_equal 1, Delivery.count, "queued inside the transaction"
      raise ActiveRecord::Rollback
    end
    assert_equal 0, Delivery.count
    assert_no_enqueued_jobs only: DeliverWebhooksJob

    assert_enqueued_jobs 1, only: DeliverWebhooksJob do
      Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    end
    assert_equal [ webhook.id ], Delivery.pluck(:webhook_id)
  end

  test "a delivery is a signed POST with the event, the table, the row's values, the changes and who made them" do
    webhook = create_webhook(@listener.url)
    agent = Member.add_agent(owner: members(:editor), name: "Sync bot", role: "editor")
    perform_enqueued_jobs do
      Rows::Write.new(agent).update(@jobs.roof, { @jobs.price.key => "1300" })
    end
    request = @listener.next_request
    assert_equal [ "POST", "/hook" ], [ request.verb, request.path ]
    assert_equal "row.updated", request.headers["x-datum-event"]
    assert_equal Webhooks::Secrets.signature(webhook.signing_secret, request.body), request.headers["x-datum-signature"]
    assert_match(/\Asha256=\h{64}\z/, request.headers["x-datum-signature"])
    body = JSON.parse(request.body)
    assert_equal request.headers["x-datum-timestamp"].to_i, Time.iso8601(body["sent_at"]).to_i, "the signed body carries the time it was sent"
    assert_equal "row.updated", body["event"]
    assert_equal({ "id" => @jobs.table.id, "title" => "Jobs" }, body["table"])
    assert_equal [ @jobs.roof.id, 1300 ], [ body.dig("row", "id"), body.dig("row", "values", @jobs.price.key) ]
    assert_equal({ @jobs.price.key => { "name" => "Price", "old" => 1200, "new" => 1300 } }, body["changes"])
    assert_equal({ "id" => agent.id, "name" => "Sync bot", "kind" => "agent", "owner" => { "id" => members(:editor).id, "name" => "Eddie Editor" } }, body["by"])
    delivery = Delivery.last
    assert_equal [ "delivered", 1, 200 ], [ delivery.state, delivery.attempts, delivery.last_status ]

    perform_enqueued_jobs { Rows::Write.new(members(:owner)).trash(@jobs.fence) }
    assert_equal "row.deleted", JSON.parse(@listener.next_request.body)["event"]
  end

  test "only the events and tables a webhook asks for" do
    other = Page.add_table(created_by: members(:owner), title: "Other")
    create_webhook(@listener.url, table_ids: [ other.id ], events: %w[row.created])
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    Rows::Write.new(members(:owner)).create(other, other.fields.first.key => "Mine")
    Rows::Write.new(members(:owner)).update(Page.rows.find_by(title: "Mine"), { other.fields.first.key => "Ours" })
    assert_equal [ "row.created" ], Delivery.pluck(:event)
  end

  test "recalculated values are in the row, and a linked row worked out again is a row.updated of its own (#97)" do
    shop = create_shop
    create_webhook(@listener.url, table_ids: [ shop.customers.id, shop.jobs.id ])
    write_values(shop, shop.deck, { "Qty" => "10" })
    deliveries = Delivery.all.index_by { it.payload.dig("row", "id") }
    assert_equal [ shop.acme.id, shop.deck.id ].sort, deliveries.keys.sort, "Acme's Total changed because Deck did"
    assert_equal 125, deliveries[shop.deck.id].payload.dig("row", "values", shop.key("Amount")), "the formula's new value"
    assert_equal [ shop.key("Total") ], deliveries[shop.acme.id].payload["changes"].keys
  end

  test "a failed delivery is tried again with backoff and given up after a day; a day of failures switches the webhook off" do
    webhook = create_webhook(@listener.url)
    @listener.status = 500
    perform_enqueued_jobs(only: DeliverWebhooksJob, at: Time.current) { Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed") }
    delivery = Delivery.last
    assert_equal [ "pending", 1, 500, "The URL answered 500." ], [ delivery.state, delivery.attempts, delivery.last_status, delivery.last_error ]
    assert_in_delta 1.minute.from_now, delivery.next_attempt_at, 5
    assert webhook.reload.failing_since

    travel 2.minutes do
      @listener.status = 200
      perform_enqueued_jobs(only: DeliverWebhooksJob, at: Time.current) { DeliverWebhooksJob.perform_now }
      assert_equal [ "delivered", 2 ], [ delivery.reload.state, delivery.tries.count ]
      assert_nil webhook.reload.failing_since
    end

    @listener.status = 503
    perform_enqueued_jobs(only: DeliverWebhooksJob, at: Time.current) { Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Barn") }
    failing = Delivery.last
    travel 23.hours do
      DeliverWebhooksJob.perform_now(webhook_id: webhook.id) if failing.reload.update!(next_attempt_at: Time.current)
      assert webhook.reload.switched_on?
    end
    travel 25.hours do
      failing.reload.update!(next_attempt_at: Time.current)
      DeliverWebhooksJob.perform_now(webhook_id: webhook.id)
      assert_equal "failed", failing.reload.state, "given up a day after it was queued"
      assert_not webhook.reload.switched_on?
      assert_match "every delivery failed for a day", webhook.disabled_reason
      Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Silo")
      assert_equal 2, Delivery.count, "a switched-off webhook queues nothing"
    end
  end

  test "deliveries to one webhook are limited per minute; the rest wait" do
    webhook = create_webhook(@listener.url)
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    delivery = Delivery.last
    Webhook::SENDS_PER_MINUTE.times { DeliveryAttempt.create!(delivery: delivery, webhook_id: webhook.id, status: 200, created_at: Time.current) }
    clear_enqueued_jobs
    DeliverWebhooksJob.perform_now(webhook_id: webhook.id, leased: true) # the job its write queued
    assert_equal [ "pending", 0 ], [ delivery.reload.state, delivery.attempts ]
    assert_nil @listener.next_request(timeout: 0.2)
    assert_enqueued_with(job: DeliverWebhooksJob, args: [ { webhook_id: webhook.id, leased: true } ], at: 1.minute.from_now)
    assert webhook.reload.drain_queued_at, "it keeps its lease, so no other drain starts meanwhile"
  end

  test "a write of many rows, or many writes, queue one drain job per webhook, which sends them in order" do
    first = create_webhook(@listener.url)
    second = create_webhook(@listener.url("/other"))
    assert_enqueued_jobs 2, only: DeliverWebhooksJob do
      Rows::Write.new(members(:owner)).create_rows(@jobs.table, Array.new(300) { |i| { @jobs.name.key => "Row #{i}" } })
      20.times { |i| Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "One #{i}") }
    end
    assert_equal [ first.id, second.id ].sort, enqueued_jobs.map { it[:args].first["webhook_id"] }.sort
    assert_equal 640, Delivery.where(state: "pending").count

    clear_enqueued_jobs
    DeliverWebhooksJob.perform_now(webhook_id: first.id, leased: true)
    sent = Array.new(Webhook::SENDS_PER_MINUTE) { JSON.parse(@listener.next_request.body).dig("row", "id") }
    assert_equal first.deliveries.order(:id).limit(Webhook::SENDS_PER_MINUTE).map { it.payload.dig("row", "id") }, sent, "oldest first"
    assert_nil @listener.next_request(timeout: 0.2), "the rest wait for the next minute"
    assert_enqueued_jobs 1, only: DeliverWebhooksJob
  end

  test "a receiver that trickles its answer is cut off at the deadline and the try is a failure" do
    Webhooks::Request.read_timeout = 1
    webhook = create_webhook(@listener.url)
    @listener.trickle = 10
    perform_enqueued_jobs(only: DeliverWebhooksJob, at: Time.current) { Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed") }
    delivery = Delivery.last
    assert_equal [ "pending", 1, "The URL did not answer within 1 seconds." ], [ delivery.state, delivery.attempts, delivery.last_error ]
    assert_operator delivery.tries.last.duration_ms, :<, 2_000
    assert webhook.reload.failing_since
  ensure
    Webhooks::Request.read_timeout = nil
  end

  test "a try taken back by the sweep cannot be finished late by the try it abandoned" do
    create_webhook(@listener.url)
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    delivery = Delivery.last
    first = delivery.claim
    delivery.update_columns(state: "sending", updated_at: 10.minutes.ago)
    DeliverWebhooksJob.new.send(:sweep) # takes it back
    second = delivery.claim
    assert second
    assert_not delivery.attempt!(first), "the abandoned try's finish is ignored"
    assert_equal [ "sending", second, 0, 0 ], [ delivery.reload.state, delivery.claim_token, delivery.attempts, delivery.tries.count ]
    assert delivery.attempt!(second)
    assert_equal [ "delivered", 1 ], [ delivery.reload.state, delivery.tries.count ]
    assert_nil delivery.claim, "a delivered one is not claimed again"
  end

  test "send again sends a delivery once more" do
    create_webhook(@listener.url)
    perform_enqueued_jobs { Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed") }
    @listener.next_request
    delivery = Delivery.last
    perform_enqueued_jobs { delivery.send_again! }
    assert @listener.next_request
    assert_equal 2, delivery.reload.tries.count
  end

  test "M12's one-off URL goes through the same machinery" do
    perform_enqueued_jobs do
      Page.transaction { Delivery.send_once(url: @listener.url("/rule"), secret: "s3cret", event: "rule.fired", payload: { "rule" => 1 }, allow_private: true) }
    end
    request = @listener.next_request
    assert_equal "/rule", request.path
    assert_equal Webhooks::Secrets.signature("s3cret", request.body), request.headers["x-datum-signature"]
  end

  test "a webhook's owner who can no longer see the table gets nothing from it" do
    create_webhook(@listener.url, owner: members(:editor))
    Sharing.new(members(:owner), @jobs.table).restrict
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    assert_equal 0, Delivery.count
  end

  test "the sweep sends what is due and takes back tries left sending; finished deliveries go after 30 days" do
    create_webhook(@listener.url)
    Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Shed")
    stuck = Delivery.last
    stuck.update_columns(state: "sending", updated_at: 10.minutes.ago)
    DeliverWebhooksJob.perform_now
    perform_enqueued_jobs(only: DeliverWebhooksJob)
    assert_equal "delivered", stuck.reload.state
    travel 31.days do
      DeliverWebhooksJob.perform_now
      assert_not Delivery.exists?(stuck.id)
      assert_equal 0, DeliveryAttempt.count
    end
  end

  test "a table deleted for good is dropped from the webhooks that name it; one left with none is off, never on every table" do
    other = Page.add_table(created_by: members(:owner), title: "Crews")
    both = create_webhook(@listener.url, table_ids: [ @jobs.table.id, other.id ])
    only = create_webhook(@listener.url, table_ids: [ @jobs.table.id ])
    every = create_webhook(@listener.url)
    @jobs.table.trash
    @jobs.table.destroy_for_good

    assert_equal [ [ other.id ], true ], [ both.reload.table_ids, both.switched_on? ]
    assert_equal [ [], Webhook::NO_TABLES ], [ only.reload.table_ids, only.disabled_reason ]
    assert_equal [ nil, true ], [ every.reload.table_ids, every.switched_on? ]
    assert_equal [ both, every ], Webhook.listening(other, "row.created"), "the one with none hears nothing"
    assert_equal false, only.switch_on!
    assert_not only.reload.switched_on?
    both.switch_off!("Off")
    assert both.switch_on!
  end

  test "a webhook naming a table already gone (deleted by an earlier version) can still fail, be switched off and make a secret" do
    webhook = create_webhook(@listener.url, table_ids: [ @jobs.table.id ])
    webhook.update_column(:table_ids, [ 0 ])
    webhook.failed!("no answer")
    webhook.update_column(:failing_since, 2.days.ago)
    webhook.failed!("no answer")
    assert_not webhook.reload.switched_on?
    assert webhook.regenerate_secret!
    assert_not webhook.update(table_ids: [ 0, 1 ]), "but its tables, when chosen, must be tables"
  end

  test "opt-in Standard Webhooks signing sends whsec_<base64> secret and webhook-id/timestamp/signature headers" do
    webhook = create_webhook(@listener.url, signing_format: "standard")
    assert webhook.standard_webhooks?
    assert webhook.secret.start_with?("whsec_")
    raw_key = Base64.strict_decode64(webhook.secret.delete_prefix("whsec_"))
    assert_equal 32, raw_key.bytesize

    perform_enqueued_jobs do
      Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gazebo")
    end

    request = @listener.next_request
    delivery = Delivery.last
    webhook_id = request.headers["webhook-id"]
    timestamp = request.headers["webhook-timestamp"]
    signature = request.headers["webhook-signature"]

    assert_equal "msg_#{delivery.id}", webhook_id
    assert_match(/\A\d+\z/, timestamp)
    expected = "v1,#{Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", raw_key, "#{webhook_id}.#{timestamp}.#{request.body}"))}"
    assert_equal expected, signature
    assert_nil request.headers["x-datum-signature"]
  end

  test "a rule webhook with Standard Webhooks signing uses whsec_<base64> and Standard Webhooks headers" do
    result = Rules::Edit.new(members(:owner), @jobs.table).create(
      "trigger" => "created", "action" => "webhook",
      "url" => @listener.url, "allow_private" => "1", "signing_format" => "standard"
    )
    assert result.ok?, result.problems.join(", ")
    raw_key = Base64.strict_decode64(result.secret.delete_prefix("whsec_"))
    assert_equal 32, raw_key.bytesize

    perform_enqueued_jobs do
      Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Pergola")
    end

    request = @listener.next_request
    webhook_id = request.headers["webhook-id"]
    timestamp = request.headers["webhook-timestamp"]
    expected = "v1,#{Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", raw_key, "#{webhook_id}.#{timestamp}.#{request.body}"))}"
    assert_equal expected, request.headers["webhook-signature"]
    assert_nil request.headers["x-datum-signature"]
  end
end
