require "test_helper"

# A view's public link carries a fingerprint (#103, review round 3): a
# digest of everything its rows are chosen and placed by, and of every
# field those name, down to what each is worked out from. Whatever changes
# it, through a known path or not, the link reaches nothing and is switched
# off with its reason; a field change says so in its own answer. What does
# not change which rows match (names, choices' names and colours, adding a
# choice, a currency's symbol, row values) leaves the link on, and a member
# saving the view renews it.
class ViewLinkFingerprintTest < ActionDispatch::IntegrationTest
  CHANGED = "The view, or a field it filters, sorts or groups by, has changed. Make a new link when the view is right.".freeze

  setup do
    @shop = create_shop
    @jobs = @shop.jobs
    @stage = add_field(@jobs, "Stage", "single_select", { "choices" => %w[Open Private] })
    @secret = add_field(@jobs, "Secret", "text")
    @open, @private = @stage.value_type.choices.map { it["id"] }
    @shop.fields.merge!("Stage" => @stage, "Secret" => @secret)
    write_values(@shop, @shop.deck, { "Stage" => @open, "Secret" => "Deck note" })
    write_values(@shop, @shop.fence, { "Stage" => @private, "Secret" => "Fence code 9902" })
  end

  test "P2: a select retyped to text keeps its filter but changes what it means: the link is switched off, and the retype says so" do
    view, token = shared("Not private", "filters" => [ { "field" => @stage.key, "op" => "is_not", "value" => @private } ])
    assert_hides_fence(view, token)
    result = shape.retype(@stage, type: "text")
    assert result.ok?
    assert_equal [ "The public link on Not private is switched off. #{CHANGED}" ], result.notices
    assert_gone(view, token)
  end

  test "P2b: text retyped to email clears values a filter let through: switched off" do
    view, token = shared("Not secret", "filters" => [ { "field" => @secret.key, "op" => "is_not", "value" => "Fence code 9902" } ])
    assert_hides_fence(view, token)
    assert_includes shape.retype(@secret, type: "email").notices, "The public link on Not secret is switched off. #{CHANGED}"
    assert_gone(view, token)
  end

  test "a formula edited under a filter switches the link off" do
    double = add_field(@jobs, "Double", "formula", { "formula" => "{Price} * 2" })
    view, token = shared("Small", "filters" => [ { "field" => double.key, "op" => "<", "value" => "100" } ])
    assert_hides_fence(view, token)
    assert_includes shape.update_options(double, { "formula" => "{Price} / 100" }).notices, "The public link on Small is switched off. #{CHANGED}"
    assert_gone(view, token)
  end

  test "a lookup re-pointed under a filter switches the link off" do
    write_values(@shop, @shop.fence, { "Customer" => [] })
    phone = @shop.fields["Customer phone"]
    view, token = shared("Acme's", "filters" => [ { "field" => phone.key, "op" => "is_not_empty" } ])
    assert_hides_fence(view, token)
    assert_includes shape.update_options(phone, { "link" => @shop.key("Customer"), "field" => @shop.key("Customer name") }).notices,
      "The public link on Acme's is switched off. #{CHANGED}"
    assert_gone(view, token)
  end

  test "a field a filtered formula reads, retyped, switches the link off (the change is two steps away)" do
    tagged = add_field(@jobs, "Tagged", "formula", { "formula" => %(CONCAT({Secret}, "")) })
    view, token = shared("Untagged", "filters" => [ { "field" => tagged.key, "op" => "does_not_contain", "value" => "9902" } ])
    assert_hides_fence(view, token)
    assert_includes shape.retype(@secret, type: "email").notices, "The public link on Untagged is switched off. #{CHANGED}"
    assert_gone(view, token)
  end

  test "Q4: a sorted field retyped to a person switches the link off, and retyping it back does not bring it back" do
    view, token = shared("By secret", "sorts" => [ { "field" => @secret.key, "direction" => "asc" } ])
    result = shape.retype(@secret, type: "person")
    assert_equal [ "The public link on By secret is switched off. It sorts by Secret, a person field. Public links never show or order by people." ], result.notices
    assert_gone(view, token)
    shape.retype(Field.find(@secret.id), type: "text")
    get public_view_path(view, token: token)
    assert_response :not_found, "a switched-off token stays off"
  end

  test "a writer nobody listed: the view's filter changed behind datum's back closes the link at the next request, with its reason" do
    view, token = shared("Open only", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    assert_hides_fence(view, token)
    view.update_columns(filters: [])
    get public_view_path(view, token: token)
    assert_response :not_found
    assert_select "h1", "This link is no longer available."
    share = Share.where(view_id: view.id).sole
    assert share.revoked_at
    assert_equal "The public link on Open only is switched off. #{CHANGED}", share.switched_off_reason
    assert_not_includes response.body, "Fence"
  end

  test "a lookup broken by its table deleted for good switches the link off" do
    view, token = shared("No phone", "filters" => [ { "field" => @shop.key("Customer phone"), "op" => "is_empty" } ])
    customers = Page.find(@shop.customers.id)
    customers.trash(by: members(:owner))
    customers.reload.destroy_for_good(by: members(:owner))
    assert Share.where(view_id: view.id).sole.revoked_at
    get public_view_path(view, token: token)
    assert_response :not_found
  end

  test "S1, Q1: a view grouped, sorted, filtered or placed by a field that reads other rows of its own table cannot be shared" do
    total = add_field(@jobs, "Customer total", "rollup", { "link" => @shop.key("Customer"), "field" => @shop.key("Total"), "function" => "sum" })
    due = add_field(@jobs, "Due", "date")
    related = add_field(@jobs, "Related", "link", { "table" => @jobs.id })
    latest = add_field(@jobs, "Related latest due", "rollup", { "link" => related.key, "field" => due.key, "function" => "max" })
    after = add_field(@jobs, "After related", "formula", { "formula" => %(DATEADD({Related latest due}, 1, "days")) })
    edit = Views::Edit.new(members(:owner), @jobs)
    cases = {
      "It groups by Customer total, which reads other rows of this table. A public link shows only the rows the view keeps." =>
        { "group_by" => { "field" => total.key, "direction" => "asc" } },
      "It groups by Related latest due, which reads other rows of this table. A public link shows only the rows the view keeps." =>
        { "group_by" => { "field" => latest.key, "direction" => "asc" } },
      "It places rows by After related, which reads other rows of this table. A public link shows only the rows the view keeps." =>
        { "layout" => "calendar", "date_field" => after.key },
      "It sorts by Related latest due, which reads other rows of this table. A public link shows only the rows the view keeps." =>
        { "sorts" => [ { "field" => latest.key, "direction" => "desc" } ] },
      "It filters by Related, which reads other rows of this table. A public link shows only the rows the view keeps." =>
        { "filters" => [ { "field" => related.key, "op" => "is_not_empty" } ] }
    }
    cases.each_with_index do |(sentence, settings), i|
      made = edit.create(settings.merge("name" => "Case #{i}"))
      assert made.ok?, "#{sentence}: #{made.problems.inspect}"
      view = made.view
      error = assert_raises(Sharing::Refused) { Sharing.new(members(:owner), @jobs).create_view_link(view) }
      assert_equal sentence, error.message
    end
  end

  test "what does not change which rows match leaves the link on: names, choices' names and colours, a new choice, their order, a symbol, row values, and a member's own save renews it" do
    view, token = shared("Open only", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ],
      "sorts" => [ { "field" => @shop.key("Price"), "direction" => "asc" } ])
    board, board_token = shared("Board", "layout" => "board", "group_by" => { "field" => @stage.key, "direction" => "asc" }, "hidden_columns" => [ @private ])
    steps = {
      "renaming the field" => -> { shape.rename(Field.find(@stage.id), "Phase") },
      "renaming and recolouring a choice" => -> { shape.update_choices(Field.find(@stage.id), [ { "id" => @open, "name" => "Active", "color" => "green" }, { "id" => @private, "name" => "Private" } ]) },
      "adding a choice" => -> { shape.add_choice(Field.find(@stage.id), "Later") },
      "reordering the board's columns" => -> {
        choices = Field.find(@stage.id).value_type.choices
        shape.update_choices(Field.find(@stage.id), choices.reverse.map { it.slice("id", "name", "color") })
      },
      "changing a currency's symbol" => -> { shape.retype(Field.find(@shop.fields["Price"].id), type: "currency", options: { "symbol" => "€", "decimals" => 2 }) },
      "editing row values" => -> { write_values(@shop, @shop.deck, { "Secret" => "Changed", "Qty" => "9" }) },
      "a member hiding a field" => -> { Views::Edit.new(members(:editor), @jobs, confirm_public: true).update(view.reload, { "hide" => [ @secret.key ] }) },
      "a member changing the filter" => -> { Views::Edit.new(members(:editor), @jobs, confirm_public: true).update(view.reload, { "filters" => [ { "field" => @stage.key, "op" => "is_not_empty" } ] }) }
    }
    steps.each do |what, step|
      result = step.call
      assert result.ok?, "#{what}: #{result.problems.inspect}" if result.respond_to?(:ok?)
      assert_empty Array(result.try(:notices)), what
      [ [ view, token ], [ board, board_token ] ].each do |shared_view, shared_token|
        get public_view_path(shared_view, token: shared_token)
        assert_response :success, "#{what} left #{shared_view.name}'s link on"
      end
    end
    get public_view_path(view, token: token)
    assert_includes response.body, "Fence", "the member's new filter is what the link shows now"
  end

  test "a field unhidden behind datum's back stays off the public grid and row page, and the link stays on" do
    view, token = shared("Open only", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ], "hidden_fields" => [ @secret.key ])
    view.update_columns(hidden_fields: [], field_order: [ @secret.key ])
    [ public_view_path(view, token: token), public_view_row_path(view, @shop.deck, token: token) ].each do |url|
      get url
      assert_response :success, url
      assert_not_includes response.body, "Deck note", url
      assert_not_includes response.body, "Secret", url
    end
    assert_nil Share.where(view_id: view.id).sole.revoked_at, "showing less is never a leak: the link stays on"
  end

  test "a card field added to a shared board by a direct write does not appear" do
    board, token = shared("Board", "layout" => "board", "group_by" => { "field" => @stage.key, "direction" => "asc" }, "card_fields" => [ @shop.key("Price") ])
    board.update_columns(card_fields: [ @shop.key("Price"), @secret.key ])
    get public_view_path(board, token: token)
    assert_response :success
    assert_includes response.body, "$12.50"
    assert_not_includes response.body, "Deck note"
    get public_view_row_path(board, @shop.deck, token: token)
    assert_not_includes response.body, "Deck note"
  end

  test "a member unhiding a field, in the app or through the API, makes it appear" do
    view, token = shared("Open only", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ], "hidden_fields" => [ @secret.key, @shop.key("Qty") ])
    get public_view_path(view, token: token)
    assert_not_includes response.body, "Deck note"

    sign_in_as members(:editor)
    patch page_view_path(@jobs, view, format: :json), params: { view: { show: [ @secret.key ] }, confirm_public: true }, as: :json
    assert_response :success
    sign_out
    get public_view_path(view, token: token)
    assert_includes response.body, "Deck note", "shown by a member in the app"

    _, api_token = create_agent(members(:owner), role: "editor")
    api(:patch, "/api/v1/views/#{view.id}", token: api_token, params: { hidden_fields: [], confirm_public: true })
    assert_response :success
    get public_view_row_path(view, @shop.deck, token: token)
    assert_select ".row-value__label", text: "Qty"
  end

  test "a link without the list of fields it shows (made by an earlier build) is treated as changed: gone, and switched off with its reason" do
    view, token = shared("Open only", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    Share.where(view_id: view.id).update_all(view_guard: nil)
    get public_view_path(view, token: token)
    assert_response :not_found
    assert_select "h1", "This link is no longer available."
    share = Share.where(view_id: view.id).sole
    assert share.revoked_at
    assert_equal "The public link on Open only is switched off. #{CHANGED}", share.switched_off_reason
  end

  private
    def shape = Fields::Shape.new(members(:owner), @jobs)

    # A view of Jobs with settings, and its link's token.
    def shared(name, settings)
      result = Views::Edit.new(members(:owner), @jobs).create(settings.merge("name" => name))
      assert result.ok?, "#{name}: #{result.problems.inspect}"
      view = result.view
      [ view, Sharing.new(members(:owner), @jobs).create_view_link(view).token ]
    end

    def assert_hides_fence(view, token)
      get public_view_path(view, token: token)
      assert_response :success
      assert_includes response.body, "Deck"
      assert_not_includes response.body, "Fence"
    end

    def assert_gone(view, token)
      get public_view_path(view, token: token)
      assert_response :not_found
      get public_view_row_path(view, @shop.fence, token: token)
      assert_response :not_found
      share = Share.where(view_id: view.id).order(:id).last
      assert share.revoked_at, "switched off, not dormant"
      assert share.switched_off_reason.present?
    end
end
