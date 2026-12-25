require "test_helper"
require "shellwords"

# docs/API.md is the reference (M11): every route under /api (and /mcp) is
# documented and nothing documented is missing from the routes; and each
# endpoint's curl example is run against a workspace like the one the
# examples describe, answering the documented status with the documented
# keys.
class ApiDocsTest < ActionDispatch::IntegrationTest
  DOC = Rails.root.join("docs/API.md")
  Example = Data.define(:verb, :path, :curl, :status, :response)

  setup do
    @jobs = create_jobs_table(title: "Orders", names: %w[Website Brochure])
    @agent, @token = create_agent(members(:editor), name: "Sync bot")
    @page = Page.add(created_by: members(:editor), title: "Shop notes")
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-10" })
    edit = Views::Edit.new(members(:owner), @jobs.table)
    board, calendar, form = %w[board calendar form].map { edit.create("layout" => it).view }
    rule = Rules::Edit.new(members(:owner), @jobs.table).create("trigger" => "created", "action" => "set_field", "set_field" => @jobs.status.key, "set_value" => "Done").rule
    @old_resolver = Webhooks::Address.resolver
    Webhooks::Address.resolver = ->(_host) { [ "93.184.216.34" ] }
    webhook = Webhook.create!(created_by: members(:editor), url: "https://example.com/hook")
    task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: [ @jobs.roof.id ], total: 1, options: { "keys" => [] })
    @vars = { "DATUM" => "", "TOKEN" => @token, "PAGE" => @page.id, "TABLE" => @jobs.table.id, "ROW" => @jobs.roof.id, "OTHER_ROW" => @jobs.fence.id,
              "FIELD" => @jobs.status.id, "VIEW" => @jobs.table.default_view.id, "BOARD" => board.id, "CALENDAR" => calendar.id,
              "FORM" => form.id, "RULE" => rule.id, "WEBHOOK" => webhook.id, "TASK" => task.id }
  end

  teardown { Webhooks::Address.resolver = @old_resolver }

  test "every API route is documented, and every documented endpoint is a route" do
    routes = Rails.application.routes.routes.filter_map do |route|
      path = route.path.spec.to_s.delete_suffix("(.:format)")
      next unless path.start_with?("/api/") || (path == "/mcp" && route.verb.include?("POST"))

      "#{route.verb == "GET|POST|DELETE" ? "POST" : route.verb} #{path}"
    end
    documented = examples.map { "#{it.verb} #{it.path}" }
    assert_equal routes.sort, documented.sort
  end

  test "each endpoint's documented example runs and answers as documented" do
    examples.each do |example|
      Page.transaction(requires_new: true) do
        verb, path, headers, body = parse(example.curl)
        assert_equal example.verb, verb, example.curl
        Webhooks::Address.resolver = ->(_) { [] } if example.path.end_with?("/ping")
        send(verb.downcase, path, params: body, headers: headers)
        Webhooks::Address.resolver = ->(_) { [ "93.184.216.34" ] } if example.path.end_with?("/ping")
        assert_equal example.status, response.status, "#{example.verb} #{example.path}: #{response.body.truncate(300)}"
        if example.response.is_a?(Hash)
          assert_empty example.response.keys - response.parsed_body.keys, "#{example.verb} #{example.path} documents keys it does not send"
          inner = example.response["data"]
          sent = response.parsed_body["data"]
          sent = sent.first if inner.is_a?(Array) && sent.is_a?(Array)
          inner = inner.first if inner.is_a?(Array)
          assert_empty inner.keys - sent.keys, "#{example.verb} #{example.path} documents data keys it does not send" if inner.is_a?(Hash) && sent.is_a?(Hash)
        end
        raise ActiveRecord::Rollback
      end
    end
  end

  private
    # Each "### VERB /path" section's first sh block, and the status and
    # JSON documented after it ("`201`" then a json block).
    def examples
      @examples ||= DOC.read.split(/^### /).drop(1).filter_map do |section|
        heading = section.lines.first.strip
        next unless (match = heading.match(%r{\A(GET|POST|PATCH|PUT|DELETE) (/\S+)\z}))

        curl = section[/```sh\n(.*?)```/m, 1].to_s.gsub("\\\n", " ").strip
        status = section[/^`(\d{3})`/, 1].to_i
        json = section[/^`\d{3}`[^\n]*\n```json\n(.*?)```/m, 1]
        Example.new(verb: match[1], path: match[2], curl: curl, status: status, response: json && JSON.parse(json))
      end
    end

    # [verb, path with query, headers, body] from a curl command line.
    def parse(curl)
      words = Shellwords.split(curl.gsub(/\$(\w+)/) { @vars.fetch($1).to_s })
      assert_equal "curl", words.shift
      verb, url, headers, data, query = nil, nil, {}, nil, []
      get = false
      until words.empty?
        word = words.shift
        case word
        when "-s", "-i" then nil
        when "-G" then get = true
        when "-X" then verb = words.shift
        when "-H" then words.shift.split(":", 2).then { headers[it[0].strip] = it[1].strip }
        when "-d", "--data" then data = words.shift
        when "--data-urlencode" then query << words.shift.split("=", 2).then { "#{it[0]}=#{CGI.escape(it[1])}" }
        else url = word
        end
      end
      verb ||= data && !get ? "POST" : "GET"
      url += (url.include?("?") ? "&" : "?") + query.join("&") if query.any?
      [ verb, url, headers, data ]
    end
end
