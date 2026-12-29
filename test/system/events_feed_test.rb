require "application_system_test_case"

# The events feed read as a JavaScript agent reads it: ids and next_after go
# through JSON.parse and back, over REST and over MCP.
class EventsFeedTest < ApplicationSystemTestCase
  FEEDS = {
    "REST" => "query => fetch('/api/v1/events?' + new URLSearchParams(query), { headers }).then(answer => answer.json())",
    "MCP" => <<~JS
      query => fetch("/mcp", { method: "POST", headers: { ...headers, "Content-Type": "application/json", Accept: "application/json, text/event-stream" },
        body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "list_events", arguments: query } }) })
        .then(answer => answer.json()).then(answer => answer.result.structuredContent)
    JS
  }.freeze

  setup do
    @jobs = create_jobs_table
    agent = Member.add_agent(owner: members(:owner), name: "Reader", role: "editor")
    @token = Token.issue(agent, name: "Test").token
    visit new_session_path
  end

  FEEDS.each do |name, ask|
    test "over #{name}, a place parsed and sent back misses nothing, repeats nothing, and starts over once after a restore" do
      change_price(3)
      first = poll(ask, {})
      assert_equal Event.order(:id).ids, ids(first)
      assert_not first["started_over"]
      assert_empty ids(poll(ask, place(first))), "nothing is read twice"

      change_price(2)
      second = poll(ask, place(first))
      assert_equal Event.order(:id).last(2).pluck(:id), ids(second)

      Workspace.current.update!(feed_generation: SecureRandom.hex(16)) # as Datum::Restore does
      over = poll(ask, place(second))
      assert_equal [ true, 0, Event.order(:id).ids ], [ over["started_over"], over["after"], ids(over) ]
      again = poll(ask, place(over))
      assert_equal [ false, [] ], [ again["started_over"], ids(again) ]

      change_price(1)
      assert_equal [ Event.maximum(:id) ], ids(poll(ask, place(again)))
      assert_equal [ Event.maximum(:id) ], ids(poll(ask, place(again).except("generation"))), "a client that sends no generation goes on as before"
    end
  end

  private
    def poll(ask, query)
      page.evaluate_async_script("const headers = { Authorization: 'Bearer ' + arguments[0] }, done = arguments[2]; (#{ask.strip})(arguments[1]).then(done)", @token, query)
    end

    def place(answer) = { "after" => answer["next_after"], "generation" => answer["generation"] }
    def ids(answer) = answer["data"].pluck("id")

    def change_price(times)
      times.times { Rows::Write.new(members(:owner)).update(@jobs.roof.reload, { @jobs.price.key => (@price = @price.to_i + 1).to_s }) }
    end
end
