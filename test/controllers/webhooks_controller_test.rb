require "test_helper"

# The Webhooks screens (M11), for owners and editors (#54): adding one (the secret shown
# once), its deliveries with each attempt, switching it off and on, sending
# a delivery again.
class WebhooksControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup { @listener = WebhookListener.new }
  teardown { @listener.close }

  test "an owner adds a webhook and sees its secret once" do
    sign_in_as members(:owner)
    jobs = create_jobs_table
    get webhooks_path
    assert_select "input[name='webhook[allow_private]']"
    post webhooks_path, params: { webhook: { url: @listener.url, events: %w[row.created], tables: "some", table_ids: [ jobs.table.id ], allow_private: "1" } }
    webhook = Webhook.last
    assert_redirected_to webhook_path(webhook)
    assert_equal [ [ jobs.table.id ], %w[row.created], true ], [ webhook.table_ids, webhook.events, webhook.allow_private ]
    follow_redirect!
    secret = css_select(".link-box input").first["value"]
    assert_equal webhook.signing_secret, secret
    get webhook_path(webhook)
    assert_no_match secret, response.body
    assert_not_includes Webhook.connection.select_all("SELECT * FROM webhooks").rows.flatten.map(&:to_s).join, secret, "the secret is kept sealed"
  end

  test "a private URL is refused unless allowed, saying so" do
    sign_in_as members(:owner)
    post webhooks_path, params: { webhook: { url: @listener.url, events: Webhook::EVENTS, tables: "all" } }
    assert_redirected_to webhooks_path
    assert_match "private address", flash[:alert]
    post webhooks_path, params: { webhook: { url: "ftp://example.com", events: Webhook::EVENTS, tables: "all" } }
    assert_match "must start with http:// or https://", flash[:alert]
    assert_equal 0, Webhook.count
  end

  test "the delivery page shows each attempt and its status, and sends one again" do
    jobs = create_jobs_table
    webhook = create_webhook(@listener.url)
    @listener.status = 500
    perform_enqueued_jobs(at: Time.current) { Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Shed") }
    sign_in_as members(:owner)
    get webhook_path(webhook)
    assert_select ".delivery", 1
    assert_match "The URL answered 500.", response.body
    assert_match "waiting to try again", response.body

    @listener.status = 200
    perform_enqueued_jobs { post webhook_delivery_resend_path(webhook, Delivery.last) }
    get webhook_path(webhook)
    assert_match "200, delivered", response.body
    assert_equal "delivered", Delivery.last.state

    patch webhook_path(webhook), params: { switch: "off" }
    assert_not webhook.reload.switched_on?
    get webhook_path(webhook)
    assert_match "Switched off by Olive Owner.", response.body
    patch webhook_path(webhook), params: { switch: "on" }
    assert webhook.reload.switched_on?
  end

  test "viewers never reach a webhook" do
    webhook = create_webhook(@listener.url)
    sign_in_as members(:viewer)
    [ -> { get webhooks_path }, -> { get webhook_path(webhook) }, -> { patch webhook_path(webhook), params: { switch: "off" } },
      -> { delete webhook_path(webhook) }, -> { post webhooks_path, params: { webhook: { url: "https://example.com" } } },
      -> { post webhook_delivery_resend_path(webhook, 1) } ].each do |request|
      request.call
      assert_response :not_found
    end
    assert webhook.reload.switched_on?
  end

  test "editors manage webhooks, but only an owner allows private addresses (#54)" do
    jobs = create_jobs_table
    hidden = Page.add_table(created_by: members(:owner), title: "Payroll")
    Sharing.new(members(:owner), hidden).restrict
    owners = create_webhook(@listener.url, table_ids: [ jobs.table.id, hidden.id ])
    sign_in_as members(:editor)

    get webhooks_path
    assert_response :success
    assert_select "input[name='webhook[allow_private]']", 0
    assert_match "Only an owner can allow them", response.body
    assert_match "#{jobs.table.name} and 1 other table", response.body, "a table the editor may not see is not named"
    assert_no_match "Payroll", response.body

    perform_enqueued_jobs(at: Time.current) { Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Shed") }
    get webhook_path(owners)
    assert_select ".delivery", 1
    perform_enqueued_jobs { post webhook_delivery_resend_path(owners, Delivery.last) }
    assert_redirected_to webhook_path(owners)
    assert_select "form[action='#{webhook_path(owners)}']", 0
    [ -> { patch webhook_path(owners), params: { switch: "off" } }, -> { patch webhook_path(owners), params: { secret: "new" } },
      -> { delete webhook_path(owners) } ].each do |change|
      assert_no_changes -> { owners.reload.attributes.except("drain_queued_at") } do
        change.call
        assert_redirected_to webhook_path(owners)
        assert_equal "Only an owner can change a webhook that may reach private addresses.", flash[:alert]
      end
    end

    resolving("hooks.example.com" => [ "93.184.216.34" ]) do
      post webhooks_path, params: { webhook: { url: "https://hooks.example.com/a", events: Webhook::EVENTS, tables: "all", allow_private: "1" } }
      assert_equal "Only an owner can let a webhook reach a private address", flash[:alert]
      post webhooks_path, params: { webhook: { url: @listener.url, events: Webhook::EVENTS, tables: "all" } }
      assert_match "private address", flash[:alert]
      post webhooks_path, params: { webhook: { url: "https://hooks.example.com/a", events: Webhook::EVENTS, tables: "all" } }
    end
    mine = Webhook.last
    assert_redirected_to webhook_path(mine)
    assert_equal members(:editor), mine.created_by
    assert_not mine.allow_private

    patch webhook_path(mine), params: { switch: "off" }
    assert_not mine.reload.switched_on?
    ordinary = create_webhook("https://1.1.1.1/hook", allow_private: false)
    delete webhook_path(ordinary)
    assert_not Webhook.exists?(ordinary.id), "an owner's webhook that reaches no private address is an editor's to change too"
  end

  test "a webhook whose only table was deleted for good says so, and cannot be switched on" do
    jobs = create_jobs_table
    webhook = create_webhook(@listener.url, table_ids: [ jobs.table.id ])
    jobs.table.trash
    jobs.table.destroy_for_good
    sign_in_as members(:owner)
    get webhook_path(webhook)
    assert_select ".flash--alert", Webhook::NO_TABLES
    assert_match "on no table", response.body
    patch webhook_path(webhook), params: { switch: "on" }
    assert_equal Webhook::NO_TABLES, flash[:alert]
    assert_not webhook.reload.switched_on?
  end

  test "an editor sees no delivery for a table they may not view, cannot send one again, and cannot name such a table (#54)" do
    jobs = create_jobs_table
    hidden = Page.add_table(created_by: members(:owner), title: "Payroll")
    Sharing.new(members(:owner), hidden).restrict
    owners = create_webhook(@listener.url)
    perform_enqueued_jobs(at: Time.current) do
      Rows::Write.new(members(:owner)).create(jobs.table, jobs.name.key => "Shed")
      Rows::Write.new(members(:owner)).create(hidden, hidden.fields.first.key => "Olive, 4,000")
    end
    secret = owners.deliveries.find { it.payload.dig("table", "id") == hidden.id }
    assert secret, "the owner's webhook hears the restricted table"

    sign_in_as members(:editor)
    get webhook_path(owners)
    assert_select ".delivery", 1
    assert_select "##{ActionView::RecordIdentifier.dom_id(secret)}", 0
    post webhook_delivery_resend_path(owners, secret)
    assert_response :not_found

    assert_no_difference -> { Webhook.count } do
      resolving("hooks.example.com" => [ "93.184.216.34" ]) do
        post webhooks_path, params: { webhook: { url: "https://hooks.example.com/a", events: Webhook::EVENTS, tables: "some", table_ids: [ hidden.id ] } }
      end
    end
    assert_equal "One of the tables chosen is not a table", flash[:alert]

    sign_in_as members(:owner)
    get webhook_path(owners)
    assert_select ".delivery", 2
  end
end
