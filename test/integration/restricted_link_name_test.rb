require "test_helper"

# #144: the partner field a link makes on the other table is named after the
# linking table only when everyone who may view the other table may view the
# linking one too. Clients is open; the linking table is restricted, and its
# title is nowhere in what a member or an agent of the open table is sent.
class RestrictedLinkNameTest < ActionDispatch::IntegrationTest
  SECRET = "Zanzibar merger".freeze
  NEUTRAL = "A table you cannot see".freeze

  setup do
    @clients = Page.add_table(created_by: members(:owner), title: "Clients")
    @secret = Page.add_table(created_by: members(:owner), title: SECRET)
  end

  test "a restricted table's title is nowhere in what a reader of the open table is sent" do
    Sharing.new(members(:owner), @secret).restrict
    link = add_field(@secret, "Client", "link", { "table" => @clients.id })
    client = Rows::Write.new(members(:owner)).create(@clients, @clients.primary_field.key => "Acme").row
    Rows::Write.new(members(:owner)).create(@secret, @secret.primary_field.key => "Offer", link.key => [ client.id ])
    partner = partner_of(link)

    assert_unnamed(partner, client)
    assert_equal NEUTRAL, partner.name
  end

  test "a duplicate of a restricted table does not give its title to the open table" do
    Sharing.new(members(:owner), @secret).restrict
    add_field(@secret, "Client", "link", { "table" => @clients.id })
    result = Tables::Duplicate.new(members(:owner), Page.find(@secret.id)).call(name: "#{SECRET} two")
    assert result.ok?, result.problems.to_sentence
    partner = partner_of(result.table.fields.find_by!(name: "Client"))

    assert_unnamed(partner)
    assert_equal "#{NEUTRAL} 2", partner.name
  end

  test "a table under a restricted page, its duplicate too, is not named on an open table" do
    folder = Page.add(created_by: members(:owner), title: "Private")
    Sharing.new(members(:owner), folder).restrict
    inside = Page.add_table(created_by: members(:owner), parent: folder, title: SECRET)
    link = add_field(inside, "Client", "link", { "table" => @clients.id })
    copy = Tables::Duplicate.new(members(:owner), Page.find(inside.id)).call.table

    assert_equal NEUTRAL, partner_of(link).name
    assert_equal "#{NEUTRAL} 2", partner_of(copy.fields.find_by!(name: "Client")).name
  end

  test "a neutral name the table already has is numbered, ignoring capitals" do
    add_field(@clients, NEUTRAL.upcase, "text")
    Sharing.new(members(:owner), @secret).restrict
    names = %w[First Second].map { partner_of(add_field(@secret, it, "link", { "table" => @clients.id })).name }

    assert_equal [ "#{NEUTRAL} 2", "#{NEUTRAL} 3" ], names
  end

  test "an open table still gives its title to an open table and to a restricted one" do
    assert_equal SECRET, partner_of(add_field(@secret, "Client", "link", { "table" => @clients.id })).name

    Sharing.new(members(:owner), @clients).restrict
    assert_equal "#{SECRET} 2", partner_of(add_field(@secret, "Other client", "link", { "table" => @clients.id })).name
  end

  test "between two restricted tables the title is given only when everyone on the other's list is on this one's" do
    [ @secret, @clients ].each { Sharing.new(members(:owner), it).restrict }
    Sharing.new(members(:owner), @clients).add(members(:editor), "view")
    assert_equal NEUTRAL, partner_of(add_field(@secret, "First", "link", { "table" => @clients.id })).name

    Sharing.new(members(:owner), @secret).add(members(:editor), "view")
    assert_equal SECRET, partner_of(add_field(@secret, "Second", "link", { "table" => @clients.id })).name
  end

  test "two tables under one restricted page name each other" do
    folder = Page.add(created_by: members(:owner), title: "Private")
    Sharing.new(members(:owner), folder).restrict
    jobs, people = %w[Jobs People].map { Page.add_table(created_by: members(:owner), parent: folder, title: it) }

    assert_equal "Jobs", partner_of(add_field(jobs, "Person", "link", { "table" => people.id })).name
  end

  test "a list with every member on it is still not open: the next member would not be on it" do
    Sharing.new(members(:owner), @secret).restrict
    Member.active.where.not(role: "owner").find_each { Sharing.new(members(:owner), @secret).add(it, "view") }

    assert_equal NEUTRAL, partner_of(add_field(@secret, "Client", "link", { "table" => @clients.id })).name
  end

  test "an owner may rename the field, and restricting a table later leaves its name" do
    link = add_field(@secret, "Client", "link", { "table" => @clients.id })
    Sharing.new(members(:owner), @secret).restrict
    assert_equal SECRET, partner_of(link).name

    assert Fields::Shape.new(members(:owner), @clients).rename(partner_of(link), "Offers").ok?
    assert_equal "Offers", partner_of(link).name
  end

  private
    def partner_of(link) = Field.find(link.reload.options["partner"])

    # The editor and an agent may view (and change) Clients and not the other table.
    def assert_unnamed(partner, row = nil)
      _, token = create_agent(members(:editor))
      sign_in_as members(:editor)
      sent = {
        "the table page" => -> { get page_path(@clients) },
        "the view's JSON" => -> { get page_view_path(@clients, @clients.default_view, format: :json) },
        "the rows' JSON" => -> { get page_rows_path(@clients, format: :json) },
        "the field's controls" => -> { get edit_page_field_path(@clients, partner) },
        "the field's JSON" => -> { get edit_page_field_path(@clients, partner, format: :json) },
        "what a new field can read" => -> { get new_page_field_path(@clients, format: :json) },
        "the table's activity" => -> { get page_activity_path(@clients) },
        "GET /api/v1/tables/:id" => -> { api(:get, "/api/v1/tables/#{@clients.id}", token: token) },
        "GET /api/v1/tables/:id/rows" => -> { api(:get, "/api/v1/tables/#{@clients.id}/rows", token: token) },
        "MCP read_table" => -> { mcp("read_table", { "id" => @clients.id }, token) },
        "GET /api/v1/events" => -> { api(:get, "/api/v1/events", token: token) },
        "MCP list_events" => -> { mcp("list_events", {}, token) }
      }
      sent["the row page"] = -> { get page_path(row) } if row
      naming = sent.filter_map do |what, request|
        request.call
        assert_response :success, what
        what if response.body.include?(SECRET)
      end
      assert_empty naming, "these send the restricted table's title"

      created = api(:get, "/api/v1/events", token: token, params: { kind: "field.created", table_id: @clients.id })["data"]
      assert_equal partner.name, created.last.dig("payload", "field_name")
      assert_equal %w[field_key field_name field_type], created.last["payload"].keys.sort
      api(:get, "/api/v1/tables/#{@secret.id}", token: token)
      assert_response :not_found
    end

    def mcp(name, arguments, token)
      api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: name, arguments: arguments } })
    end
end
