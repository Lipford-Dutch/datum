require "test_helper"

# Links, lookups and formulas through the grid's JSON: what a member sees of
# a linked table depends on whether they may view it, and the link editor's
# search only answers those who may.
class LinksJsonTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    @lead = add_field(@shop.jobs, "Lead", "formula", { "formula" => %(CONCAT({Customer phone}, " / ", {Customer})) })
    @plain = add_field(@shop.jobs, "Double", "formula", { "formula" => "{Amount} * 2" })
    Sharing.new(members(:owner), @shop.customers).restrict
  end

  test "a member who may view the linked table reads titles and values" do
    sign_in_as members(:owner)
    values = deck_values
    assert_equal({ "rows" => [ { "id" => @shop.acme.id, "title" => "Acme Builders" } ], "hidden" => 0, "more" => 0 }, values[@shop.key("Customer")])
    assert_equal [ "555 0100" ], values[@shop.key("Customer phone")]
    assert_equal "555 0100 / Acme Builders", values[@lead.key]
  end

  test "a member who may not view the linked table sees a count, never a title or a value" do
    sign_in_as members(:editor)
    values = deck_values
    assert_equal({ "hidden" => 1 }, values[@shop.key("Customer")])
    assert_equal({ "hidden" => 1 }, values[@shop.key("Customer phone")])
    assert_equal({ "hidden" => 1 }, values[@lead.key])
    assert_equal 100, values[@plain.key], "a formula of this table's own fields shows"
    assert_no_match "Acme", response.body
    assert_no_match "555", response.body
  end

  test "a member who may not view the linked table cannot search it or link its rows" do
    sign_in_as members(:editor)
    get page_field_link_rows_path(@shop.jobs, @shop.fields["Customer"], format: :json), params: { q: "Acme" }
    assert_response :not_found

    patch page_values_path(@shop.fence, format: :json), params: { values: { @shop.key("Customer") => { add: [ @shop.birch.id ] } } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Customer links to rows you cannot see." ], response.parsed_body["errors"]

    # The same sentence whether or not a title exists there, and the table is never named.
    [ "Acme Builders", "No such customer" ].each do |title|
      patch page_values_path(@shop.fence, format: :json), params: { values: { @shop.key("Customer") => title } }, as: :json
      assert_equal [ "Customer links to rows you cannot see." ], response.parsed_body["errors"], title
    end
  end

  test "the link editor's search: recent rows first, or titles holding the text, at most 20" do
    sign_in_as members(:owner)
    Rows::Write.new(members(:owner)).update(Page.find(@shop.birch.id), { @shop.key("Phone") => "555 0111" })
    get page_field_link_rows_path(@shop.jobs, @shop.fields["Customer"], format: :json)
    assert_equal [ "Birch Homes", "Acme Builders" ], response.parsed_body["rows"].map { it["title"] }
    get page_field_link_rows_path(@shop.jobs, @shop.fields["Customer"], format: :json), params: { q: "acme" }
    assert_equal [ "Acme Builders" ], response.parsed_body["rows"].map { it["title"] }
    assert_equal({ "id" => @shop.customers.id, "name" => "Customers", "editable" => true, "primary" => @shop.key("Customer name") },
      response.parsed_body["table"])
  end

  test "the grid adds and removes one link at a time" do
    sign_in_as members(:owner)
    patch page_values_path(@shop.birch, format: :json), params: { values: { @shop.key("Jobs") => { add: [ @shop.deck.id ] } } }, as: :json
    assert_response :success
    assert_equal [ "Deck" ], response.parsed_body.dig("row", "values", @shop.key("Jobs"), "rows").map { it["title"] }
    assert_equal [ @shop.birch.id ], @shop.value(@shop.deck, "Customer")
  end

  private
    def deck_values
      get page_rows_path(@shop.jobs, format: :json)
      assert_response :success
      response.parsed_body["rows"].find { it["id"] == @shop.deck.id }["values"]
    end
end
