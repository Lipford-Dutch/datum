require "test_helper"

# Reading a background task through the API and MCP (#120): the test cases
# of the issue, by number (24, a retention limit, was decided against), then
# picking up a lost task and what a read costs.
class ApiTasksTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  KEYS = %w[id kind state done total count message by].freeze
  SENTENCE = "There is no such task, or you do not have access to it.".freeze
  SOURCE = "Zanzibar payroll".freeze

  setup do
    @owner = members(:owner)
    @jobs = create_jobs_table(title: SOURCE)
    @agent, @token = create_agent(members(:editor))
  end

  test "1, 2 and 3: a copy is read while it is queued, running and done" do
    add_rows 598
    task = duplicate("Copy")["task"]
    assert_equal({ "id" => task["id"], "kind" => "duplicate", "state" => "queued", "done" => 0, "total" => 600, "count" => 0, "message" => nil, "by" => @agent.id }, read(task["id"]))

    run_chunks task["id"], 1
    assert_equal [ "running", 200, 600, 200, nil ], read(task["id"]).values_at("state", "done", "total", "count", "message")

    perform task["id"]
    assert_equal [ "done", 600, 600, 600, "Copied 600 rows into Copy." ], read(task["id"]).values_at("state", "done", "total", "count", "message")
  end

  test "4: a copy that loses values says how many, and in which field" do
    clients = create_jobs_table(title: "Clients")
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => true })
    gone = Rows::Write.new(@owner).create_rows(clients.table, Array.new(3) { { clients.name.key => "Client #{it}" } }).map(&:row)
    add_rows(7).zip((gone * 3).first(7)) { |row, to| link(row, client, [ to.id ]) }
    [ @jobs.roof, @jobs.fence ].zip((gone * 3).last(2)) { |row, to| link(row, client, [ to.id ]) }
    task = duplicate("Copy")["task"]
    gone.each { Rows::Write.new(@owner).trash(it) }
    perform task["id"]
    assert_equal [ "done", "Copied 9 rows into Copy. 9 values could not be copied: 9 in Client." ], read(task["id"]).values_at("state", "message")
  end

  test "5 and 13: a copy stops when its starter loses the source, and says so to them" do
    add_rows 598
    source = Sharing.new(@owner, @jobs.table)
    source.restrict
    source.add(@agent, "edit")
    answer = duplicate("Copy")
    id = answer.dig("task", "id")
    run_chunks id, 2
    source.remove(@agent)
    perform id
    assert_equal [ "stopped", 400, 600, 400, "The copy stopped after 400 of 600 rows." ], read(id).values_at("state", "done", "total", "count", "message")
    assert_equal 400, Page.find(answer.dig("data", "id")).live_rows.count
  end

  { "14: restricted away from its starter" => ->(table, owner) { Sharing.new(owner, table).restrict },
    "15: put in the trash" => ->(table, owner) { table.trash(by: owner) } }.each do |what, close|
    test "a copy whose open source is #{what} reads as stopped" do
      add_rows 298
      id = duplicate("Copy").dig("task", "id")
      run_chunks id, 1
      close.call(Page.find(@jobs.table.id), @owner)
      perform id
      assert_equal [ "stopped", 200, "The copy stopped after 200 of 300 rows." ], read(id).values_at("state", "done", "message")
    end
  end

  test "6, 7, 9 and 11: forbidden, unknown and malformed ids answer the same 404, byte for byte, in REST and MCP" do
    id = task_on(@jobs.table).id
    open = task_on(create_jobs_table(title: "Open").table).id # a readable task's id, with a format after it
    assert_equal open, read(open)["id"]
    Sharing.new(@owner, @jobs.table).restrict
    answers = [ id, 99_999, 0, -1, "abc", "9" * 20, "1e3", "%20", "#{open}.0", "#{open}.json", "#{open}.html" ].to_h do |asked|
      api(:get, "/api/v1/tasks/#{asked}", token: @token)
      assert_equal 404, response.status, asked.to_s
      [ asked, response.body ]
    end
    assert_equal SENTENCE, JSON.parse(answers[id]).dig("error", "message")
    assert_equal [ answers[id] ], answers.values.uniq

    results = [ id, 99_999, 0, -1, "abc", "9" * 20, ("9" * 20).to_i, 1.5, nil, [ id ], { "id" => id } ].map { mcp(it) }
    assert_equal [ results.first ], results.uniq
    assert_equal [ true, SENTENCE, JSON.parse(answers[id]) ], [ results.first["isError"], results.first.dig("content", 0, "text"), results.first["structuredContent"] ]
  end

  test "8: the web does not read a task under another table" do
    id = task_on(@jobs.table).id
    other = create_jobs_table(title: "Other")
    sign_in_as @owner
    get "/pages/#{other.table.id}/tasks/#{id}.json"
    assert_response :not_found
    get "/pages/#{@jobs.table.id}/tasks/#{id}.json"
    assert_response :success
  end

  test "10 and 20: in every state REST, MCP and the web give one object with only the keys listed" do
    sign_in_as @owner
    BulkTask::STATES.each do |state|
      task = task_on(@jobs.table, state: state, message: (state == "stopped" ? "It stopped." : nil))
      rest = read(task.id)
      assert_equal KEYS, rest.keys
      assert_equal state, rest["state"]
      result = mcp(task.id)
      assert_equal false, result["isError"]
      assert_equal rest, result.dig("structuredContent", "data")
      assert_equal rest, JSON.parse(result.dig("content", 0, "text"))["data"]
      get "/pages/#{@jobs.table.id}/tasks/#{task.id}.json"
      assert_equal rest, response.parsed_body["task"]
    end
  end

  test "12: having started a task gives no right to read it" do
    answer = duplicate("Copy")
    id = answer.dig("task", "id")
    assert_equal "queued", read(id)["state"]
    Sharing.new(@owner, Page.find(answer.dig("data", "id"))).restrict
    assert_not_found id
    perform id
    assert_equal "stopped", BulkTask.find(id).state
    assert_not_found id
  end

  test "16 and 17: a task goes with its table: 404 in the trash, and deleted with it" do
    _, token = create_agent(@owner, role: "owner", name: "Owner bot")
    id = task_on(@jobs.table).id
    assert_equal id, read(id, token: token)["id"]
    @jobs.table.trash(by: @owner)
    assert_not_found id, token: token
    @jobs.table.reload.destroy_for_good(by: @owner)
    assert_not_found id, token: token
    assert_not BulkTask.exists?(id)
  end

  test "18: a viewer reads a task someone else started" do
    _, token = create_agent(members(:editor), role: "viewer", name: "Viewer bot")
    id = task_on(@jobs.table).id
    assert_equal @owner.id, read(id, token: token)["by"]
  end

  test "19: a reader of the copy who may not see its source learns nothing of the source" do
    clients = create_jobs_table(title: "Clients")
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => true })
    link(@jobs.roof, client, [ clients.roof.id ])
    Sharing.new(@owner, @jobs.table).restrict
    result = Tables::Duplicate.new(@owner, @jobs.table).call(name: "Plain copy", include_rows: true)
    Rows::Write.new(@owner).trash(clients.roof)
    Sharing.new(@owner, result.table).add(@agent, "view")
    api(:get, "/api/v1/tables/#{@jobs.table.id}", token: @token)
    assert_response :not_found

    states = [ -> { }, -> { BulkTask.find(result.task.id).stop }, -> { BulkTask.find(result.task.id).enqueue; perform(result.task.id) } ].map do |step|
      step.call
      task = read(result.task.id)
      assert_equal KEYS, task.keys
      [ response.body, mcp(result.task.id).to_json ].each { assert_no_match(/#{SOURCE}|Zanzibar/, it) }
      assert_equal @owner.id, task["by"]
      assert_not_includes task["message"].to_s.scan(/\d+/), @jobs.table.id.to_s
      task
    end
    assert_equal [ nil, "The copy stopped after 0 of 2 rows.", "Copied 2 rows into Plain copy. 1 value could not be copied: 1 in Client." ], states.map { it["message"] }
  end

  test "21: a formula change that recalculates in the background answers with its task" do
    formula = add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
    add_rows 598
    answer = api(:patch, "/api/v1/fields/#{formula.id}", token: @token, params: { options: { formula: "{Price} * 3" } })
    assert_response :success
    assert_equal [ KEYS, "recalculate", "queued", 0, 600, @agent.id ], [ answer["task"].keys, *answer["task"].values_at("kind", "state", "done", "total", "by") ]
    assert_nil answer["tasks"]
    assert_equal answer["task"], read(answer.dig("task", "id"))
    perform answer.dig("task", "id")
    assert_equal [ "done", 600 ], read(answer.dig("task", "id")).values_at("state", "done")

    by_mcp = mcp_call("update_field", { "id" => formula.id, "options" => { "formula" => "{Price} * 4" } })["structuredContent"]
    assert_equal by_mcp["task"], read(by_mcp.dig("task", "id"))

    renamed = api(:patch, "/api/v1/fields/#{formula.id}", token: @token, params: { name: "Four times" })
    assert_equal %w[data], renamed.keys, "a change that starts nothing names no task"
  end

  test "adding, retyping and deleting a field answer with the tasks they start, naming only those on tables the agent may view" do
    add_rows 598
    added = api(:post, "/api/v1/tables/#{@jobs.table.id}/fields", token: @token, params: { name: "Twice", type: "formula", options: { formula: "{Price} * 2" } })
    assert_equal 600, added.dig("task", "total")

    clients = create_jobs_table(title: "Clients")
    Rows::Write.new(@owner).create_rows(clients.table, Array.new(599) { { clients.name.key => "Client #{it}" } })
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => true })
    partner = Field.find_by!(table_id: clients.table.id, type: "link")
    add_field(clients.table, "Worth", "rollup", { "link" => partner.key, "field" => @jobs.price.key, "function" => "sum" })
    assert client

    both = api(:patch, "/api/v1/fields/#{@jobs.price.id}", token: @token, params: { type: "number" })
    assert_response :success
    assert_equal [ 600, 601 ], both["tasks"].map { it["total"] }
    assert_equal both["task"], both["tasks"].first

    Sharing.new(@owner, clients.table).restrict
    one = api(:patch, "/api/v1/fields/#{@jobs.price.id}", token: @token, params: { type: "currency" })
    assert_response :success
    assert_equal 600, one.dig("task", "total")
    assert_nil one["tasks"], "a task on a table the agent may not view is not mentioned"

    deleted = api(:delete, "/api/v1/fields/#{@jobs.price.id}", token: @token)
    assert_response :success
    assert_equal [ true, 600 ], [ deleted.dig("data", "deleted"), deleted.dig("task", "total") ]
  end

  test "a change refused half way names the task its earlier part started, on tables the agent may view" do
    add_field(@jobs.table, "Is open", "formula", { "formula" => 'IF({Status} = "Open", 1, 0)' })
    add_rows 598
    keep = ->(names) { { "choices" => names, "remove_choices" => true, "name" => "Price" } }
    answer = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: keep.(%w[Open]))
    assert_response :unprocessable_entity
    assert_equal %w[error task], answer.keys
    assert_match(/already has a field called Price/, answer.dig("error", "message"))
    assert_equal [ "recalculate", 600 ], answer["task"].values_at("kind", "total")
    assert_equal answer["task"], read(answer.dig("task", "id"))
    assert_equal [ "Open" ], @jobs.status.reload.value_type.choices.map { it["name"] }, "the earlier part stays"

    result = mcp_call("update_field", { "id" => @jobs.status.id }.merge(keep.(%w[Open Later])))
    assert result["isError"]
    assert_equal %w[error task], result["structuredContent"].keys
    assert_equal result.dig("structuredContent", "task"), read(result.dig("structuredContent", "task", "id"))

    refused = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: @token, params: { name: "Price" })
    assert_equal %w[error], refused.keys, "a refusal that started nothing names no task"
  end

  test "a refused change does not name a task on a table the agent may not view" do
    result = Class.new(Api::Base) do
      answers_with_tasks :call
      def call(table)
        BulkTask.create!(kind: "clear", table: table, member: member, items: [ 1 ], total: 1)
        refuse!([ "No." ])
      end
    end.new(@agent)
    seen = assert_raises(Api::Error) { result.call(@jobs.table) }
    assert_equal %w[error task], seen.as_json.keys
    Sharing.new(@owner, @jobs.table).restrict
    hidden = assert_raises(Api::Error) { result.call(@jobs.table) }
    assert_equal %w[error], hidden.as_json.keys
  end

  test "22: 597 links in one cell answer with the task for the 97 left" do
    clients = create_jobs_table(title: "Clients")
    ids = Rows::Write.new(@owner).create_rows(clients.table, Array.new(597) { { clients.name.key => "Client #{it}" } }).map { it.row.id }
    add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => true })
    answer = api(:patch, "/api/v1/rows/#{@jobs.roof.id}", token: @token, params: { values: { "Client" => ids } })
    assert_response :success
    assert_equal [ KEYS, "link", "queued", 0, 97 ], [ answer["task"].keys, *answer["task"].values_at("kind", "state", "done", "total") ]
    assert_equal answer["task"], read(answer.dig("task", "id"))
    perform answer.dig("task", "id")
    assert_equal [ "done", 97, 97 ], read(answer.dig("task", "id")).values_at("state", "done", "count")

    batch = api(:post, "/api/v1/tables/#{@jobs.table.id}/rows/batch", token: @token, params: { rows: [ { id: @jobs.fence.id, values: { "Client" => ids } } ] })
    assert_equal [ "link", 97 ], batch["task"].values_at("kind", "total")
    by_mcp = mcp_call("update_row", { "id" => @jobs.roof.id, "values" => { "Client" => [] } })["structuredContent"]
    assert_equal [ "link", 97 ], by_mcp["task"].values_at("kind", "total")
  end

  test "a row change that reaches many linked rows answers with the task that works them out" do
    clients = create_jobs_table(title: "Clients")
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id, "many" => false })
    add_field(@jobs.table, "Rate", "lookup", { "link" => client.key, "field" => clients.price.key })
    Rows::Write.new(@owner).create_rows(@jobs.table, Array.new(400) { { @jobs.name.key => "Job #{it}", client.key => [ clients.roof.id ] } })
    over = 400 - Rows::Write::Recalc::FANOUT
    changed = api(:patch, "/api/v1/rows/#{clients.roof.id}", token: @token, params: { values: { "Price" => 7 } })
    assert_equal [ "recalculate", over ], changed["task"]&.values_at("kind", "total")
    trashed = api(:delete, "/api/v1/rows/#{clients.roof.id}", token: @token)
    assert_equal [ "recalculate", over ], trashed["task"]&.values_at("kind", "total")

    Sharing.new(@owner, @jobs.table).restrict
    Rows::Write.new(@owner).restore(Page.find(clients.roof.id))
    hidden = api(:patch, "/api/v1/rows/#{clients.roof.id}", token: @token, params: { values: { "Price" => 8 } })
    assert_response :success
    assert_equal %w[data fields], hidden.keys
  end

  test "23: no token, a revoked token and a deactivated agent answer 401" do
    id = task_on(@jobs.table).id
    api(:get, "/api/v1/tasks/#{id}", token: nil)
    assert_response :unauthorized
    @agent.tokens.first.revoke
    api(:get, "/api/v1/tasks/#{id}", token: @token)
    assert_response :unauthorized
    agent, token = create_agent(members(:editor), name: "Other bot")
    agent.deactivate
    api(:get, "/api/v1/tasks/#{id}", token: token)
    assert_response :unauthorized
  end

  test "reading picks up a lost task as the web's read does, for a reader who may view it and no one else" do
    viewer, token = create_agent(members(:editor), role: "viewer", name: "Viewer bot")
    task = task_on(@jobs.table, state: "running", done: 1, updated_at: 2.minutes.ago)

    [ { lease_token: "held", leased_at: 2.minutes.ago }, { updated_at: 30.seconds.ago }, { state: "stopped" }, { state: "done" } ].each do |not_lost|
      task.update_columns(state: "running", updated_at: 2.minutes.ago, lease_token: nil, leased_at: nil)
      task.update_columns(not_lost)
      assert_no_enqueued_jobs(only: BulkTaskJob) { read(task.id, token: token) }
    end

    task.update_columns(state: "running", updated_at: 2.minutes.ago, lease_token: nil, leased_at: nil)
    Sharing.new(@owner, @jobs.table).restrict
    assert_no_enqueued_jobs(only: BulkTaskJob) { assert_not_found task.id, token: token }
    assert_equal "running", task.reload.state

    Sharing.new(@owner, @jobs.table).add(viewer, "view")
    assert_enqueued_jobs(1, only: BulkTaskJob) { assert_equal [ "queued", 1 ], read(task.id, token: token).values_at("state", "done") }
    assert_enqueued_jobs(1, only: BulkTaskJob) do
      task.update_columns(state: "queued", updated_at: 2.minutes.ago)
      mcp(task.id, token: token)
    end
    perform task.id
    assert_equal "done", read(task.id, token: token)["state"]
  end

  test "a read is one lookup by id that loads neither the task's work nor any row" do
    id = task_on(@jobs.table).id
    read(id)
    asked = []
    counter = ->(*, payload) { asked << payload[:sql] unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { read(id) }
    lookup = asked.select { it.include?("bulk_tasks") }
    assert_equal 1, lookup.size
    assert_no_match(/items|options|\*/, lookup.sole)
    assert_operator asked.size, :<, 15
    assert_match(/PRIMARY KEY/, BulkTask.connection.select_rows("EXPLAIN QUERY PLAN SELECT id FROM bulk_tasks WHERE id = #{id}").flatten.join(" "))
  end

  private
    def add_rows(count)
      Rows::Write.new(@owner).create_rows(@jobs.table, Array.new(count) { { @jobs.name.key => "Job #{it}", @jobs.price.key => it.to_s } }).map(&:row)
    end

    def link(row, field, ids)
      result = Rows::Write.new(@owner).update(Page.find(row.id), { field.key => ids })
      assert result.ok?, result.problems.to_sentence
    end

    def duplicate(name)
      answer = api(:post, "/api/v1/tables/#{@jobs.table.id}/duplicate", token: @token, params: { name: name, include_rows: true })
      assert_response :created
      answer
    end

    # A small task to clear two rows, as the owner.
    def task_on(table, **attributes)
      rows = [ @jobs.roof.id, @jobs.fence.id ]
      BulkTask.create!(kind: "clear", table: table, member: @owner, items: rows, total: 2, options: { "keys" => [ @jobs.price.key ] }, **attributes)
    end

    # The task's next chunks and no more, as when its server is asked to stop.
    def run_chunks(id, count)
      BulkTask::STOPPING.make_true
      count.times { BulkTask.find(id).run }
    ensure
      BulkTask::STOPPING.make_false
    end

    def perform(id) = BulkTaskJob.perform_now(BulkTask.find(id))

    def read(id, token: @token)
      answer = api(:get, "/api/v1/tasks/#{id}", token: token)
      assert_response :success
      assert_equal %w[data], answer.keys
      answer["data"]
    end

    def assert_not_found(id, token: @token)
      answer = api(:get, "/api/v1/tasks/#{id}", token: token)
      assert_response :not_found
      assert_equal SENTENCE, answer.dig("error", "message")
      assert_equal answer, mcp(id, token: token)["structuredContent"]
    end

    def mcp(id, token: @token) = mcp_call("read_task", { "id" => id }, token: token)

    def mcp_call(tool, arguments, token: @token)
      api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: tool, arguments: arguments } })["result"]
    end
end
