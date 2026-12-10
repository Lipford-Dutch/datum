require "test_helper"

# The formula editor's check as the member types: the engine's sentence with
# its position, or the result type and a preview of the first rows; the
# fields and functions (with the reference's help) to insert.
class FormulasControllerTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    sign_in_as members(:viewer)
  end

  test "an unfinished formula answers the engine's sentence and its position" do
    get page_formula_path(@shop.jobs, format: :json), params: { text: "{Price} *" }
    assert_equal({ "message" => "The formula ends too soon: something is missing after the * at position 9.", "position" => 10 },
      response.parsed_body["error"])
    assert_equal false, response.parsed_body["ok"]
  end

  test "a formula that compiles answers its result type and the first rows' results" do
    get page_formula_path(@shop.jobs, format: :json), params: { text: "{Price} * {Qty} + 1", name: "Plus one" }
    body = response.parsed_body
    assert body["ok"]
    assert_equal "number", body["result_type"]
    assert_equal [ [ "Deck", "51" ], [ "Fence", "101" ] ], body["preview"].map { it.values_at("title", "value") }
  end

  test "a loop is refused as the member types, naming the fields" do
    get page_formula_path(@shop.jobs, format: :json), params: { text: "{Amount} + 1", field: @shop.fields["Amount"].id }
    assert_equal "Amount reads itself. A formula cannot use its own field.", response.parsed_body.dig("error", "message")
  end

  test "the catalog lists the table's fields and every function with its help" do
    get page_formula_path(@shop.jobs, format: :json), params: { text: "", catalog: 1, field: @shop.fields["Amount"].id }
    body = response.parsed_body
    assert_includes body["fields"].map { it["name"] }, "Customer phone"
    assert_not_includes body["fields"].map { it["name"] }, "Amount"
    assert_equal Formula.functions, body["functions"].map { it["name"] }
    assert_equal Computed::Help.for("ROUND"), body["functions"].find { it["name"] == "ROUND" }["help"]
  end

  test "a formula that would join gigabytes of text previews as an error, quickly" do
    notes = add_field(@shop.jobs, "Notes", "long_text")
    assert Rows::Write.new(members(:owner)).update(@shop.deck, { notes.key => "x" * 100_000 }).ok?
    get page_formula_path(@shop.jobs, format: :json), params: { text: ([ "{Notes}" ] * 1_000).join("&") }
    assert_equal [ "Error", Computed::Values::TOO_LONG ], response.parsed_body["preview"].first.values_at("value", "error")
  end
end
