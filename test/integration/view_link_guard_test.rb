require "test_helper"

# What a view link's guard covers beyond its own settings (#103, review
# round 5): the names of choices a deciding formula reads, what each field
# it shows is worked out from, the workspace's week start and time zone
# when its rows depend on them; and what it leaves alone (a formula's
# decimal places, what a sort reads). A request whose rows were read across
# a switch-off draws the gone page. A link datum switched off can be
# switched back on at the same address.
class ViewLinkGuardTest < ActionDispatch::IntegrationTest
  # Runs a block once, right after a view link's check answers: the moment
  # between deciding a request may be drawn and reading its rows.
  module AfterCheck
    mattr_accessor :hook

    def drawable?
      answer = super
      if (hook = AfterCheck.hook)
        AfterCheck.hook = nil
        hook.call
      end
      answer
    end
  end
  Access::ViewLink.prepend(AfterCheck)

  setup do
    @shop = create_shop
    @jobs = @shop.jobs
    @stage = add_field(@jobs, "Stage", "single_select", { "choices" => %w[Open Private] })
    @secret = add_field(@jobs, "Secret", "text")
    @due = add_field(@jobs, "Due", "date")
    @open, @private = @stage.value_type.choices.map { it["id"] }
    @shop.fields.merge!("Stage" => @stage, "Secret" => @secret, "Due" => @due)
    write_values(@shop, @shop.deck, { "Stage" => @open, "Secret" => "Deck note" })
    write_values(@shop, @shop.fence, { "Stage" => @private, "Secret" => "Fence code 9902" })
  end

  teardown { AfterCheck.hook = nil }

  test "C: renaming a choice a filtered formula reads switches the link off; adding, recolouring or reordering choices does not" do
    flag = add_field(@jobs, "Flag", "formula", { "formula" => %(IF(LEFT({Stage}, 4) = "Priv", 1, 0)) })
    view, token = shared("Not flagged", "filters" => [ { "field" => flag.key, "op" => "=", "value" => "0" } ])
    assert_hides_fence(view, token)

    stage = -> { Field.find(@stage.id) }
    choices = -> { stage.().value_type.choices.map { it.slice("id", "name", "color") } }
    assert_empty shape.add_choice(stage.(), "Later").notices
    assert_empty shape.update_choices(stage.(), choices.().map { it["id"] == @open ? it.merge("color" => "green") : it }).notices
    assert_empty shape.update_choices(stage.(), choices.().reverse).notices
    assert_hides_fence(view, token)

    result = shape.update_choices(stage.(), choices.().map { it["id"] == @private ? it.merge("name" => "Hidden") : it })
    assert_equal [ "The public link on Not flagged is switched off. #{Sharing::CHANGED}" ], result.notices
    assert_gone(view, token)
  end

  test "B: a shown formula edited to read a hidden field switches the link off, and the edit says so" do
    label = add_field(@jobs, "Label", "formula", { "formula" => %(CONCAT({Name}, "!")) })
    view, token = shared("Labelled", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ], "hidden_fields" => [ @secret.key ])
    get public_view_path(view, token: token)
    assert_includes response.body, "Deck!"
    result = shape.update_options(Field.find(label.id), { "formula" => "{Secret}" })
    assert_equal [ "The public link on Labelled is switched off. #{Sharing::CHANGED}" ], result.notices
    get public_view_path(view, token: token)
    assert_response :not_found
    assert_not_includes response.body, "Deck note"
  end

  test "A: moving the workspace's first day of the week switches off a link whose filter is relative, and the owner is told" do
    today = Clock.today
    write_values(@shop, @shop.deck, { "Due" => today.iso8601 })
    write_values(@shop, @shop.fence, { "Due" => (today - 1).iso8601 })
    Workspace.current.update!(week_start: today.wday)
    view, token = shared("This week", "filters" => [ { "field" => @due.key, "op" => "within", "value" => "this_week" } ])
    plain, plain_token = shared("Open", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    assert_hides_fence(view, token)

    sign_in_as members(:owner)
    patch workspace_path, params: { workspace: { week_start: (today - 1).wday } }
    assert_includes flash[:notice], "The public link on This week is switched off. #{Sharing::CHANGED}"
    sign_out
    assert_gone(view, token)
    get public_view_path(plain, token: plain_token)
    assert_response :success, "a filter that does not read the clock is untouched"
  end

  test "G: changing the workspace's time zone switches off a link filtered by today, and the owner is told" do
    Workspace.current.update!(time_zone: "Pacific/Pago_Pago")
    write_values(@shop, @shop.deck, { "Due" => Time.current.in_time_zone("Pacific/Pago_Pago").to_date.iso8601 })
    write_values(@shop, @shop.fence, { "Due" => Time.current.in_time_zone("Pacific/Fakaofo").to_date.iso8601 })
    view, token = shared("Today", "filters" => [ { "field" => @due.key, "op" => "within", "value" => "today" } ])
    assert_hides_fence(view, token)

    sign_in_as members(:owner)
    patch workspace_path, params: { workspace: { time_zone: "Pacific/Fakaofo" } }
    assert_includes flash[:notice], "The public link on Today is switched off. #{Sharing::CHANGED}"
    sign_out
    assert_gone(view, token)
  end

  test "D and H: a formula's decimal places, and what a sort reads, leave the link on; a shown plain field retyped too" do
    double = add_field(@jobs, "Double", "formula", { "formula" => "{Price} * 2" })
    amount = @shop.fields["Amount"]
    view, token = shared("Small", "filters" => [ { "field" => double.key, "op" => "<", "value" => "100" } ],
      "sorts" => [ { "field" => amount.key, "direction" => "asc" } ])
    steps = {
      "a filtered formula's decimals" => -> { shape.update_options(Field.find(double.id), { "decimals" => 3 }) },
      "a sorted formula's field's decimals" => -> { shape.retype(Field.find(@shop.fields["Qty"].id), type: "number", options: { "decimals" => 0 }) },
      "a currency's symbol" => -> { shape.retype(Field.find(@shop.fields["Price"].id), type: "currency", options: { "symbol" => "€", "decimals" => 2 }) },
      "a shown plain field retyped" => -> { shape.retype(Field.find(@secret.id), type: "long_text") }
    }
    steps.each do |what, step|
      result = step.call
      assert result.ok?, "#{what}: #{result.problems.inspect}"
      assert_empty result.notices, what
      assert_hides_fence(view, token)
    end
    assert_includes response.body, "Deck note", "the retyped field still shows what the view shows"
  end

  test "K: a field change landing between a request's check and its rows draws the gone page for that request too" do
    double = add_field(@jobs, "Double", "formula", { "formula" => "{Price} * 2" })
    view, token = shared("Small", "filters" => [ { "field" => double.key, "op" => "<", "value" => "100" } ])
    assert_hides_fence(view, token)
    AfterCheck.hook = -> { shape.update_options(Field.find(double.id), { "formula" => "{Price} / 100" }) }
    get public_view_path(view, token: token)
    assert_nil AfterCheck.hook, "the change landed between the check and the rows"
    assert_response :not_found
    assert_select "h1", "This link is no longer available."
    assert_not_includes response.body, "Fence"
  end

  test "a link datum switched off can be switched back on at the same address, showing the view as it is now" do
    double = add_field(@jobs, "Double", "formula", { "formula" => "{Price} * 2" })
    view, token = shared("Small", "filters" => [ { "field" => double.key, "op" => "<", "value" => "100" } ])
    shape.update_options(Field.find(double.id), { "formula" => "{Price} * 3" })
    assert_gone(view, token)

    sign_in_as members(:editor)
    get page_sharing_path(@jobs, view: view.id)
    within_line = css_select("#view-link-#{view.id}").sole
    assert within_line.at_css("details.share-link__preview[open]"), "what a visitor sees is shown before switching it back on"
    assert within_line.at_css("form[action='#{page_view_public_link_path(@jobs, view)}'] input[name=restore][value='1']")
    assert_includes within_line.text, "Make a new link"
    post page_view_public_link_path(@jobs, view), params: { restore: 1 }
    assert_equal "The public link to the view Small is on again, at the same address.", flash[:notice]
    sign_out

    get public_view_path(view, token: token)
    assert_response :success, "the same address works again"
    assert_includes response.body, "Deck"
    assert_not_includes response.body, "Fence"
    share = Share.where(view_id: view.id).sole
    assert_nil share.switched_off_reason
    assert_equal members(:editor), share.created_by, "whoever switches it back on vouches for it now"
  end

  test "a link a member switched off, a newer link, a viewer and an unshareable view cannot be switched back on; the API answers with no token" do
    view, token = shared("Open", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    Sharing.new(members(:owner), @jobs).switch_off_view_link(view)
    assert_raises(Sharing::Refused, match: "There is no link datum switched off to switch back on.") { Sharing.new(members(:owner), @jobs).restore_view_link(view) }

    shared_again = Sharing.new(members(:owner), @jobs).create_view_link(view).token
    shape.retype(Field.find(@stage.id), type: "multi_select")
    assert_gone(view, shared_again)
    sign_in_as members(:viewer)
    post page_view_public_link_path(@jobs, view), params: { restore: 1 }
    assert_response :not_found
    sign_out

    lead = add_field(@jobs, "Lead", "person")
    Share.where(view_id: view.id).where.not(switched_off_reason: nil).update_all(revoked_at: Time.current)
    view.update_columns(sorts: [ { "field" => lead.key, "direction" => "asc" } ])
    assert_raises(Sharing::Refused, match: "It sorts by Lead") { Sharing.new(members(:owner), @jobs).restore_view_link(view.reload) }
    view.update_columns(sorts: [])

    _, api_token = create_agent(members(:owner), role: "editor")
    answer = api(:post, "/api/v1/views/#{view.id}/public_link", token: api_token, params: { restore: true })
    assert_response :created
    assert_equal({ "id" => view.id, "public_link" => true, "restored" => true }, answer["data"])
    get public_view_path(view, token: shared_again)
    assert_response :success
    get public_view_path(view, token: token)
    assert_response :not_found, "the link a member switched off stays off"

    view.update_columns(filters: [ { "field" => @secret.key, "op" => "is_not_empty" } ]) # a change datum finds at the next request
    get public_view_path(view, token: shared_again)
    assert_response :not_found
    assert Sharing.restorable_view_link(view.reload), "switched off by datum, it may be switched back on"
    Sharing.new(members(:owner), @jobs).create_view_link(view) # a member makes a newer one
    assert_raises(Sharing::Refused, match: "This view has a newer link") { Sharing.new(members(:owner), @jobs).restore_view_link(view) }
  end

  test "a link a newer link replaced is never offered or switched back on, even once a member switches the newer one off" do
    view, token_a = shared("Open", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    view.update_columns(filters: [ { "field" => @secret.key, "op" => "is_not_empty" } ]) # a change datum finds at the next request
    assert_gone(view, token_a)
    view.update_columns(filters: [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    token_b = Sharing.new(members(:owner), @jobs).create_view_link(view.reload).token
    Sharing.new(members(:owner), @jobs).switch_off_view_link(view) # on purpose

    assert_nil Sharing.restorable_view_link(view.reload)
    assert_nil view.link_switched_off_reason, "the reason belongs to the replaced link"
    sign_in_as members(:editor)
    get page_sharing_path(@jobs, view: view.id)
    assert_not_includes css_select("#view-link-#{view.id}").sole.text, "Switch it back on"
    get page_path(@jobs, view: view.id)
    assert_not_includes response.body, "Switch it back on"
    post page_view_public_link_path(@jobs, view), params: { restore: 1 }
    assert_equal "There is no link datum switched off to switch back on.", flash[:alert]
    sign_out

    _, api_token = create_agent(members(:owner), role: "editor")
    answer = api(:post, "/api/v1/views/#{view.id}/public_link", token: api_token, params: { restore: true })
    assert_response :unprocessable_entity
    assert_equal "There is no link datum switched off to switch back on.", answer.dig("error", "message")
    get public_view_path(view, token: token_a)
    assert_response :not_found
    get public_view_path(view, token: token_b)
    assert_response :not_found
  end

  test "a viewer's agent asking for a view's public link is told why it may not, a view it cannot see is not there" do
    view, = shared("Open", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    _, viewer_token = create_agent(members(:owner), role: "viewer")
    [ [ :post, {} ], [ :post, { restore: true } ], [ :delete, nil ] ].each do |verb, params|
      answer = api(verb, "/api/v1/views/#{view.id}/public_link", token: viewer_token, params: params)
      assert_response :not_found
      assert_equal "Only someone who may edit this table can share its views.", answer.dig("error", "message")
    end
    assert view.reload.live_link, "nothing changed"
    answer = api(:post, "/api/v1/views/999999999/public_link", token: viewer_token, params: {})
    assert_equal "There is no such view, or you do not have access to it.", answer.dig("error", "message")
  end

  test "a guard of any other shape reads as changed" do
    view, token = shared("Open", "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ])
    [ "[]", %("text"), %({"fields":["#{@shop.key("Job name")}"]}), %({"digest":"x","fields":"all"}) ].each do |stored|
      Share.where(view_id: view.id).update_all(view_guard: stored, revoked_at: nil, switched_off_reason: nil)
      get public_view_path(view, token: token)
      assert_response :not_found, stored
    end
  end

  private
    def shape = Fields::Shape.new(members(:owner), @jobs)

    def shared(name, settings)
      result = Views::Edit.new(members(:owner), @jobs).create(settings.merge("name" => name))
      assert result.ok?, "#{name}: #{result.problems.inspect}"
      [ result.view, Sharing.new(members(:owner), @jobs).create_view_link(result.view).token ]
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
      assert_not_includes response.body, "Fence"
    end
end
