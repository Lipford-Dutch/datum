require "test_helper"

# One rule: a member may see or use a field's value only if they may view
# every table it is derived from. Customers is restricted to the owner, so
# the editor may view Jobs but not what Jobs reads from Customers.
class DerivedAccessTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    @lead = add_field(@shop.jobs, "Lead", "formula", { "formula" => %(CONCAT({Customer phone}, " ", {Customer})) })
    @plain = add_field(@shop.jobs, "Double", "formula", { "formula" => "{Amount} * 2" })
    Sharing.new(members(:owner), @shop.customers).restrict
  end

  # [member, field, may use]
  TABLE = [
    [ :owner, "Customer", true ], [ :owner, "Customer phone", true ], [ :owner, "Lead", true ], [ :owner, "Double", true ],
    [ :editor, "Customer", false ], [ :editor, "Customer phone", false ], [ :editor, "Lead", false ], [ :editor, "Double", true ],
    [ :viewer, "Customer phone", false ], [ :viewer, "Amount", true ]
  ].freeze

  test "filtering, sorting, grouping and the formula preview follow the rule" do
    TABLE.each do |member, name, allowed|
      sign_in_as members(member)
      field = field_named(name)
      refusal = ->(doing) { "You cannot #{doing} #{name}: it shows data you do not have access to." }

      get page_rows_path(@shop.jobs, format: :json), params: { filters: [ { field: field.key, op: "is_not_empty" } ].to_json }
      check(allowed, refusal.call("filter by"), "#{member} filters by #{name}")
      if field.value_type.sortable?
        get page_rows_path(@shop.jobs, format: :json), params: { sorts: [ { field: field.key } ].to_json }
        check(allowed, refusal.call("sort by"), "#{member} sorts by #{name}")
        get page_rows_path(@shop.jobs, format: :json), params: { group_by: { field: field.key }.to_json }
        check(allowed, refusal.call("group by"), "#{member} groups by #{name}")
      end

      get page_formula_path(@shop.jobs, format: :json), params: { text: "CONCAT({#{name}})" }
      body = response.parsed_body
      if allowed
        assert body["ok"], "#{member} previews #{name}"
      else
        assert_equal refusal.call("use"), body.dig("error", "message"), "#{member} previews #{name}"
        assert_empty body["preview"]
      end
      sign_out
    end
  end

  test "a hidden value never reaches a group heading, a count of a probing filter, or the preview" do
    sign_in_as members(:editor)
    get page_rows_path(@shop.jobs, format: :json), params: { filters: [ { field: @shop.key("Customer phone"), op: "is_not_empty" } ].to_json }
    assert_no_match "555", response.body
    get page_formula_path(@shop.jobs, format: :json), params: { text: "{Customer phone}" }
    assert_no_match "555", response.body
    get page_formula_path(@shop.jobs, format: :json), params: { text: "CONCAT({Customer})" }
    assert_no_match "Acme", response.body
  end

  test "a member may not make a field that reads what they cannot see" do
    sign_in_as members(:editor)
    post page_fields_path(@shop.jobs, format: :json), params: { field: { name: "Peek", type: "formula", options: { formula: "{Customer phone}" } } }, as: :json
    assert_response :unprocessable_entity
    assert_equal [ "Peek would show data you do not have access to. Choose fields you can see." ], response.parsed_body["errors"]
    post page_fields_path(@shop.jobs, format: :json),
      params: { field: { name: "Peek", type: "lookup", options: { link: @shop.key("Customer"), field: @shop.key("Phone") } } }, as: :json
    assert_response :unprocessable_entity
    post page_fields_path(@shop.jobs, format: :json), params: { field: { name: "Fine", type: "formula", options: { formula: "{Amount} + 1" } } }, as: :json
    assert_response :created
  end

  test "a view filtered by a hidden field shows the sentence instead of rows, and cannot be set up by that member" do
    view = @shop.jobs.default_view
    assert Views::Edit.new(members(:owner), @shop.jobs).update(view, { "filters" => [ { "field" => @shop.key("Customer phone"), "op" => "is_not_empty" } ] }).ok?
    sign_in_as members(:editor)
    get page_rows_path(@shop.jobs, format: :json), params: { view: view.id }
    assert_response :unprocessable_entity
    assert_equal [ "You cannot filter by Customer phone: it shows data you do not have access to." ], response.parsed_body["errors"]

    other = @shop.jobs.views.create!(name: "Mine")
    result = Views::Edit.new(members(:editor), @shop.jobs).update(other, { "sorts" => [ { "field" => @lead.key } ] })
    assert_equal [ "You cannot sort by Lead: it shows data you do not have access to." ], result.problems
    assert Views::Edit.new(members(:editor), @shop.jobs).update(view, { "name" => "Renamed" }).ok?, "renaming a view set up by someone else still works"
  end

  private
    def field_named(name) = @shop.jobs.fields.reload.find { it.name == name }

    def check(allowed, sentence, what)
      if allowed
        assert_response :success, what
      else
        assert_response :unprocessable_entity, what
        assert_equal [ sentence ], response.parsed_body["errors"], what
      end
    end

    def sign_out = delete(session_path)
end
