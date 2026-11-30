require "test_helper"

# Choice colors outside the model: read and written by /api/v1 and read by
# MCP, chosen on the field forms, drawn as chips on the row page and in
# search, and left out of a CSV export.
class ChoiceColorsIntegrationTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
  end

  def colors(field = @jobs.status) = field.reload.value_type.choices.map { [ it["name"], it["color"] ] }

  test "the API sends each choice's color and takes one when writing; an unknown color is refused" do
    _, token = create_agent(members(:editor))
    fields = api(:get, "/api/v1/tables/#{@jobs.table.id}", token: token).dig("data", "fields")
    assert_equal [ { "id" => @jobs.open, "name" => "Open", "color" => "gray" }, { "id" => @jobs.done, "name" => "Done", "color" => "red" } ],
      fields.find { it["name"] == "Status" }.dig("options", "choices")

    body = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: token, params: { choices: [ { id: @jobs.open, name: "Open", color: "green" }, { id: @jobs.done, name: "Done" }, { name: "Held", color: "pink" } ] })
    assert_response :success
    assert_equal %w[green red pink], body.dig("data", "options", "choices").map { it["color"] }
    assert_equal [ [ "Open", "green" ], [ "Done", "red" ], [ "Held", "pink" ] ], colors

    body = api(:post, "/api/v1/tables/#{@jobs.table.id}/fields", token: token, params: { name: "Kind", type: "multi_select", options: { choices: [ "New", { name: "Repair", color: "blue" } ] } })
    assert_response :created
    assert_equal [ [ "New", "gray" ], [ "Repair", "blue" ] ], body.dig("data", "options", "choices").map { [ it["name"], it["color"] ] }

    body = api(:patch, "/api/v1/fields/#{@jobs.status.id}", token: token, params: { choices: [ { id: @jobs.open, name: "Open", color: "teal" } ] })
    assert_response :unprocessable_entity
    assert_includes body.to_json, "teal is not a choice color."
    assert_equal "green", colors.first.last, "nothing changed"
  end

  test "MCP's read_table sends each choice's color" do
    _, token = create_agent(members(:editor))
    answer = api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "read_table", arguments: { id: @jobs.table.id } } })
    status = answer.dig("result", "structuredContent", "data", "fields").find { it["name"] == "Status" }
    assert_equal %w[gray red], status.dig("options", "choices").map { it["color"] }
  end

  test "the field's choices form has a color select per choice, with its chip, and saves the color chosen" do
    sign_in_as members(:editor)
    get edit_page_field_path(@jobs.table, @jobs.status)
    assert_select ".choice-color", count: 2
    assert_select ".choice-color .chip.chip--option.chip--red", text: "Done"
    assert_select "label.visually-hidden", text: "Color of Done"
    assert_select "select[name='field[choices][1][color]'] option[selected][value=red]"
    assert_select "select[name='field[choices][1][color]'] option", count: 8

    patch page_field_path(@jobs.table, @jobs.status), params: { field: {
      choices_shown: [ @jobs.open, @jobs.done ],
      choices: { "0" => { id: @jobs.open, name: "To do", color: "yellow" }, "1" => { id: @jobs.done, name: "Done", color: "red" } },
      choices_text: "Held" } }
    assert_redirected_to page_path(@jobs.table, anchor: "fields")
    assert_equal [ [ "To do", "yellow" ], [ "Done", "red" ], [ "Held", "gray" ] ], colors, "gray is unused now"
  end

  test "a new select field's choices take colors by themselves; a retype keeps the ones chosen beside the names" do
    sign_in_as members(:editor)
    post page_fields_path(@jobs.table), params: { field: { name: "Kind", type: "single_select", choices_text: "New\nRepair" } }
    kind = @jobs.table.fields.find_by!(name: "Kind")
    assert_equal [ [ "New", "gray" ], [ "Repair", "red" ] ], colors(kind)

    get edit_page_field_retype_path(@jobs.table, kind, type: "multi_select")
    assert_select "input[type=hidden][name='choice_colors[1][name]'][value=Repair]"
    assert_select "select[name='choice_colors[1][color]'] option[selected][value=red]"
    patch page_field_retype_path(@jobs.table, kind), params: { type: "multi_select", choices_text: "New\nRepair\nRush",
      choice_colors: { "0" => { name: "New", color: "purple" }, "1" => { name: "Repair", color: "red" } } }
    assert_equal [ [ "New", "purple" ], [ "Repair", "red" ], [ "Rush", "gray" ] ], colors(kind)
  end

  test "a row's select values are chips in their colors, read and edited; search shows them too" do
    tags = add_field(@jobs.table, "Tags", "multi_select", { choices: [ "Roof", { "name" => "Rush", "color" => "pink" } ] })
    Rows::Write.new(members(:owner)).update(@jobs.roof, { tags.key => %w[Roof Rush] })

    sign_in_as members(:viewer)
    get page_path(@jobs.roof)
    assert_select ".row-value__chips .chip.chip--option.chip--gray", text: "Open"
    assert_select ".row-value__chips .chip.chip--option.chip--pink", text: "Rush"

    sign_in_as members(:editor)
    get page_path(@jobs.roof)
    assert_select "label[for$='_#{tags.value_type.choices.last["id"]}'] .chip.chip--pink", text: "Rush"

    get search_path(q: "rush")
    assert_select ".search-item__snippet .chip.chip--option.chip--gray", text: "Roof"
    assert_select ".search-item__snippet .chip.chip--option.chip--pink", text: "Rush"
  end

  test "a row opened by a public link shows its select values as chips, styled" do
    sign_in_as members(:editor)
    post page_public_link_path(@jobs.table)
    token = Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
    sign_out
    get public_page_path(@jobs.fence, token: token)
    assert_select ".row-value__chips .chip.chip--option.chip--red", text: "Done"
    assert_select "link[rel=stylesheet][href*='/grid']"
  end

  test "a CSV export holds choice names, never colors" do
    sign_in_as members(:viewer)
    get page_view_export_path(@jobs.table, @jobs.table.default_view)
    assert_includes response.body, "Roof,1200.00,Open"
    assert_no_match(/gray|red/, response.body)
  end
end
