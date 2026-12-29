require "test_helper"

# The 0.3.0 API fixes (#97): a batch retried with its Idempotency-Key, a
# refused page change that changes nothing, batch problems that say what
# they name, a feed cursor that always moves, and an owner's webhook an
# editor's agent may read but not change.
class ApiCorrectnessTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @agent, @token = create_agent(members(:editor))
    @table = "/api/v1/tables/#{@jobs.table.id}"
  end

  test "a batch retried with the same Idempotency-Key adds nothing and answers the first answer, read again" do
    headers = { "Idempotency-Key" => "batch-1" }
    params = { rows: [ { id: @jobs.roof.id, values: { "Price" => 1500 } } ], add: [ { values: { "Name" => "Shed", "Price" => 900 } } ] }
    first = api(:post, "#{@table}/rows/batch", token: @token, params: params, headers: headers)
    assert_response :success
    assert_nil response.headers["Idempotent-Replayed"]

    again = api(:post, "#{@table}/rows/batch", token: @token, params: params, headers: headers)
    assert_response :success
    assert_equal "true", response.headers["Idempotent-Replayed"]
    assert_equal first, again
    assert_equal 1, @jobs.table.live_rows.where(title: "Shed").count

    # Read again as things are now, never the first answer's values.
    Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.price.key => "1600" })
    replayed = api(:post, "#{@table}/rows/batch", token: @token, params: params, headers: headers)
    assert_equal 1600, replayed.dig("data", "rows", 0, "values", @jobs.price.key)
    assert_equal 1, @jobs.table.live_rows.where(title: "Shed").count

    api(:post, "#{@table}/rows/batch", token: @token, params: { add: [ { values: { "Name" => "Other" } } ] }, headers: headers)
    assert_response :unprocessable_entity, "the same key for another request is refused"
  end

  test "a page change refused for a stale body version renames and moves nothing" do
    page = Page.add(created_by: members(:editor), title: "Welcome")
    before = [ page.title, page.parent_id, page.body_version ]

    refused = api(:patch, "/api/v1/pages/#{page.id}", token: @token,
      params: { title: "Renamed by agent", parent_id: pages(:projects).id, body: "# hi", body_version: page.body_version + 7 })
    assert_response :conflict
    assert refused.dig("error", "retryable")
    assert_equal before, page.reload.then { [ it.title, it.parent_id, it.body_version ] }

    api(:patch, "/api/v1/pages/#{page.id}", token: @token,
      params: { title: "Renamed by agent", parent_id: pages(:projects).id, body: "# hi", body_version: page.body_version })
    assert_response :success
    assert_equal [ "Renamed by agent", pages(:projects).id, before.last + 1 ], page.reload.then { [ it.title, it.parent_id, it.body_version ] }
  end

  test "adding rows names a refused one by its index in rows" do
    refused = api(:post, "#{@table}/rows", token: @token, params: { rows: [ { values: { "Name" => "A" } }, { values: { "Price" => "lots" } } ] })
    assert_response :unprocessable_entity
    assert_equal [ 1 ], refused.dig("error", "problems").map { it["index"] }
    assert refused.dig("error", "problems").none? { it.key?("row") }

    refused = api(:post, "#{@table}/rows", token: @token, params: { rows: [ { values: { "Name" => "A" } }, "nope" ] })
    assert_equal [ { "message" => "Each row is an object with values.", "index" => 1 } ], refused.dig("error", "problems")
  end

  test "a batch's problems name a row id as row_id and an add by its index, and a refused add adds nothing" do
    other = create_jobs_table(title: "Other", names: %w[Barn Gate])
    trashed = Rows::Write.new(members(:owner)).create(@jobs.table, @jobs.name.key => "Gone").row
    Rows::Write.new(members(:owner)).trash(trashed)
    count = @jobs.table.live_rows.count

    answer = api(:post, "#{@table}/rows/batch", token: @token, params: {
      rows: [
        { id: other.roof.id, values: { "Price" => 1 } },
        { id: 999_999, values: { "Price" => 1 } },
        { id: trashed.id, values: { "Price" => 1 } },
        { id: @jobs.fence.id, values: { "Price" => "lots", "Name" => "Fence 2" } }
      ],
      add: [ { values: { "Name" => "Kept" } }, { values: { "Name" => "Batch add", "Price" => "x" } } ]
    })
    assert_response :success
    refused = answer.dig("data", "refused")
    assert refused.none? { it.key?("row") }
    assert_equal({ "row_id" => other.roof.id, "message" => "This is not a row of this table." }, refused[0].except("field"))
    assert_equal({ "row_id" => 999_999, "message" => "This is not a row of this table." }, refused[1].except("field"))
    assert_equal({ "row_id" => trashed.id, "message" => "This row is no longer in the table." }, refused[2].except("field"))
    assert_equal [ @jobs.fence.id, @jobs.price.key ], refused[3].values_at("row_id", "field")
    assert_equal [ 1, @jobs.price.key ], refused[4].values_at("index", "field")
    assert_not refused[4].key?("row_id")
    assert_equal [ "Kept" ], answer.dig("data", "added").map { it["title"] }
    assert_equal count + 1, @jobs.table.live_rows.count, "the refused add is not added"
    assert_equal "Fence 2", @jobs.fence.reload.title, "a changed row keeps its good values"

    shape = api(:post, "#{@table}/rows/batch", token: @token, params: { rows: [ { id: @jobs.roof.id } ] })
    assert_response :unprocessable_entity
    assert_equal [ 0 ], shape.dig("error", "problems").map { it["index"] }
    shape = api(:post, "#{@table}/rows/batch", token: @token, params: { add: [ { values: { "Name" => "A" } }, { values: { "Nope" => 1 } } ] })
    assert_equal [ 1 ], shape.dig("error", "problems").map { it["index"] }
  end

  test "the feed's cursor moves past events the agent may not see, and says what the log still holds" do
    private_table = create_jobs_table(members(:owner), title: "Payroll")
    Sharing.new(members(:owner), private_table.table).restrict
    start = Event.maximum(:id)
    3.times { |i| Rows::Write.new(members(:owner)).update(private_table.roof.reload, { private_table.price.key => (i + 1).to_s }) }
    last = Event.maximum(:id)

    feed = api(:get, "/api/v1/events", token: @token, params: { after: start })
    assert_response :success
    assert_equal [], feed["data"]
    assert_equal last, feed["next_after"], "the last event scanned, not the last shown"
    assert_equal Event.minimum(:id), feed["oldest_available"]

    filtered = api(:get, "/api/v1/events", token: @token, params: { after: start, kind: "comment.created" })
    assert_equal last, filtered["next_after"]

    shown = api(:get, "/api/v1/events", token: @token, params: { after: 0, limit: 1 })
    assert shown["has_more"]
    assert_equal shown["data"].sole["id"], shown["next_after"], "a full page stops at the last event shown"

    Event.delete_all
    empty = api(:get, "/api/v1/events", token: @token, params: { after: 5 })
    assert_equal [ 5, nil ], empty.values_at("next_after", "oldest_available")
  end

  test "a place in the feed past every id given out, from data a restore replaced, starts the feed over" do
    Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.price.key => "7" })
    newest = Event.maximum(:id)
    lost = api(:get, "/api/v1/events", token: @token, params: { after: newest + 1_000, limit: 500 })
    assert_response :success
    assert_equal [ 0, newest, true ], lost.values_at("after", "next_after", "started_over")
    assert_includes lost["data"].pluck("id"), newest

    Event.delete_all # removed for their age: the place is still the last one given out
    kept = api(:get, "/api/v1/events", token: @token, params: { after: newest })
    assert_equal [ newest, newest, false ], kept.values_at("after", "next_after", "started_over")
  end

  test "the token screen's command line snippet keeps the token out of the command" do
    sign_in_as members(:editor)
    post account_agent_tokens_path(@agent), params: { token: { name: "Laptop" } }
    follow_redirect!
    snippet = css_select("textarea[aria-label='datum CLI']").sole.text
    assert_match %r{\Abin/datum auth login --url "http://www.example.com"}, snippet
    assert_no_match(/--token|datum_/, snippet)
    assert_equal 1, snippet.lines.size, "one line: a second would be read as the token"
    assert_includes snippet, "paste the token"
  end

  test "events recorded many at once carry their payload in the feed" do
    start = Event.maximum(:id)
    api(:post, "#{@table}/rows", token: @token, params: { rows: [ { values: { "Name" => "A", "Price" => 1 } }, { values: { "Name" => "B" } } ] })
    feed = api(:get, "/api/v1/events", token: @token, params: { after: start })
    assert_equal [ [ @jobs.name.key, @jobs.price.key ].sort, [ @jobs.name.key ] ], feed["data"].map { it.dig("payload", "fields").sort }
  end

  test "an editor's agent changing an owner's private webhook is told why, not that it does not exist" do
    old_resolver = Webhooks::Address.resolver
    Webhooks::Address.resolver = ->(_host) { [ "10.0.0.5" ] }
    hook = Webhook.create!(created_by: members(:owner), url: "https://lan.internal/hook", allow_private: true)

    api(:get, "/api/v1/webhooks/#{hook.id}", token: @token)
    assert_response :success
    [ [ :patch, "/api/v1/webhooks/#{hook.id}", { enabled: false } ], [ :delete, "/api/v1/webhooks/#{hook.id}", nil ],
      [ :post, "/api/v1/webhooks/#{hook.id}/ping", nil ] ].each do |verb, path, params|
      refused = api(verb, path, token: @token, params: params)
      assert_response :unprocessable_entity, "#{verb} #{path}: #{refused}"
      assert_equal "Only an owner can change a webhook an owner made.", refused.dig("error", "message")
    end
    assert Webhook.exists?(hook.id)
    assert hook.reload.switched_on?

    api(:patch, "/api/v1/webhooks/0", token: @token, params: { enabled: false })
    assert_response :not_found
  ensure
    Webhooks::Address.resolver = old_resolver
  end
end
