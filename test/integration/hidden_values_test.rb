require "test_helper"

# Every page and JSON answer a member can reach for a row whose values come
# partly from a table they may not view: none of those values, titles or the
# table's name is anywhere in what is sent. Customers is restricted to the
# owner; the editor may change Jobs.
class HiddenValuesTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  HIDDEN = [ "555 0100", "Acme Builders", "Customers" ].freeze

  setup do
    @shop = create_shop
    @lead = add_field(@shop.jobs, "Lead", "formula", { "formula" => %(CONCAT({Customer phone}, " / ", {Customer})) })
    @view = @shop.jobs.default_view
    assert Views::Edit.new(members(:owner), @shop.jobs).update(@view, { "filters" => [ { "field" => @lead.key, "op" => "contains", "value" => "555 0100" } ] }).ok?
    Sharing.new(members(:owner), @shop.customers).restrict
    sign_in_as members(:editor)
  end

  test "no page or answer a member reaches carries a value from a table they may not view" do
    deck = @shop.deck
    reached = {
      "the row page" => -> { get page_path(deck) },
      "the side panel" => -> { get page_path(deck), headers: { "Turbo-Frame" => "row_panel" } },
      "the table page" => -> { get page_path(@shop.jobs) },
      "the view page" => -> { get page_view_path(@shop.jobs, @view) },
      "the view's JSON" => -> { get page_view_path(@shop.jobs, @view, format: :json) },
      "the rows' JSON" => -> { get page_rows_path(@shop.jobs, format: :json) },
      "the row's activity" => -> { get page_activity_path(deck) },
      "a field's controls" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer phone"]) },
      "a field's JSON" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer"], format: :json) },
      "the link field's controls" => -> { get edit_page_field_path(@shop.jobs, @shop.fields["Customer"]) },
      "what a new field can read" => -> { get new_page_field_path(@shop.jobs, format: :json) },
      "the formula editor" => -> { get page_formula_path(@shop.jobs, format: :json), params: { text: "{Lead}", catalog: 1 } },
      "a cell's write" => -> { patch page_values_path(deck, format: :json), params: { values: { @shop.key("Qty") => "5" } }, as: :json },
      "a paste" => -> { patch page_cells_path(@shop.jobs, format: :json), params: { rows: [ { id: deck.id, values: { @shop.key("Qty") => "6" } } ] }, as: :json },
      "clearing" => -> { post page_clear_path(@shop.jobs, format: :json), params: { view: @shop.jobs.views.create!(name: "Plain").id, ranges: [ [ 0, 1 ] ], fields: [ @shop.key("Customer"), @lead.key ] }, as: :json }
    }
    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      reached.each do |what, request|
        request.call
        assert_includes [ 200, 202, 422 ], response.status, what
        HIDDEN.each { |hidden| assert_not_includes response.body, hidden, "#{what} sends #{hidden}" }
      end
    end
    HIDDEN.each { |hidden| assert_not_includes broadcasts.to_json, hidden, "a live signal sends #{hidden}" }

    get page_path(deck)
    expected = JSON.parse(Nokogiri::HTML(response.body).at("input[name=expected]")["value"])
    assert_equal [ @shop.key("Job name"), @shop.key("Price"), @shop.key("Qty") ].sort, expected.keys.sort, "the form names only values the member may write"
    assert_equal [ @shop.acme.id ], @shop.value(deck, "Customer"), "clearing left the hidden link alone"
  end

  test "clearing refuses a link to rows the member cannot see, and a computed field, by name" do
    view = @shop.jobs.views.create!(name: "Plain")
    post page_clear_path(@shop.jobs, format: :json), params: { view: view.id, ranges: [ [ 0, 1 ] ], fields: [ @shop.key("Customer"), @lead.key, @shop.key("Qty") ] }, as: :json
    assert_response :success
    assert_equal [ "Customer links to rows you cannot see.", "Lead is worked out by datum and cannot be changed." ], response.parsed_body["refused"].map { it["message"] }
    assert_equal 2, response.parsed_body["cleared"]
    assert_equal [ @shop.acme.id ], @shop.value(@shop.deck, "Customer")
    assert_nil @shop.value(@shop.deck, "Qty")
  end

  test "a hidden table's name reaches the member nowhere: not by a link to its id, nor once it is deleted" do
    missing = Page.maximum(:id) + 1_000
    [ @shop.customers.id, missing ].each do |id|
      post page_fields_path(@shop.jobs, format: :json), params: { field: { name: "Peek", type: "link", options: { table: id } } }, as: :json
      assert_response :unprocessable_entity
      assert_equal [ "Peek needs a table you can change to link to." ], response.parsed_body["errors"]
    end

    customers = Page.find(@shop.customers.id)
    customers.trash(by: members(:owner))
    customers.reload.destroy_for_good(by: members(:owner))
    get page_rows_path(@shop.jobs, format: :json)
    assert_not_includes response.body, "Customers"
    assert_includes response.body, "The table Customer linked to was deleted."
  end
end
