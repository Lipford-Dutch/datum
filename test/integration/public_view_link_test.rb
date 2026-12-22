require "test_helper"

# A view's public link (#103), made on the share page and opened signed out:
# it shows the view's fields in its order and the rows its filter keeps,
# drawn in its layout, read only, and nothing else of the table. Linked
# rows read as names while the member who made the link may see their
# table; person fields never appear.
class PublicViewLinkTest < ActionDispatch::IntegrationTest
  MEMBER_NAMES = [ "Olive Owner", "Eddie Editor", "Vera Viewer", "Fran Former" ].freeze
  HIDDEN = [ "Combination 4471", "plan.txt", "Fence" ].freeze # a hidden field's value, a file in one, a row the filter leaves out

  setup do
    @shop = create_shop
    @jobs = @shop.jobs
    @stage = add_field(@jobs, "Stage", "single_select", { "choices" => %w[Open Done] })
    @due = add_field(@jobs, "Due", "date")
    @lead = add_field(@jobs, "Lead", "person")
    @secret = add_field(@jobs, "Secret", "text")
    @photos = add_field(@jobs, "Photos", "attachment")
    @plans = add_field(@jobs, "Plans", "attachment")
    @phones = add_field(@jobs, "Customer phones", "rollup", { "link" => @shop.key("Customer"), "field" => @shop.key("Phone"), "function" => "count_filled" })
    @open, @done = @stage.value_type.choices.map { it["id"] }
    @shop.fields.merge!("Stage" => @stage, "Due" => @due, "Lead" => @lead, "Secret" => @secret, "Photos" => @photos, "Plans" => @plans)
    write_values(@shop, @shop.deck, { "Stage" => @open, "Due" => "2027-02-08", "Lead" => members(:editor).id, "Secret" => "Combination 4471",
      "Photos" => [ upload("deck.txt") ], "Plans" => [ upload("plan.txt") ] })
    write_values(@shop, @shop.fence, { "Stage" => @done, "Secret" => "Fence code 9902", "Photos" => [ upload("fence.txt") ] })
    @view = Views::Edit.new(members(:owner), @jobs).create("name" => "Open jobs",
      "filters" => [ { "field" => @stage.key, "op" => "is", "value" => @open } ], "hidden_fields" => [ @secret.key, @plans.key ]).view
    @token = make_link(@view)
  end

  test "signed out, the link shows the view's fields in its order and the rows its filter keeps, read only" do
    get public_view_path(@view, token: @token)
    assert_response :success
    assert_select "h1", /Open jobs/
    assert_select "h1 .public-view__table", "Jobs"
    assert_equal [ "Deck" ], css_select("table.rows-table tbody th[scope=row]").map { it.text.strip }
    assert_equal [ "Name", "Price", "Qty", "Customer", "Customer phone", "Amount", "Stage", "Due", "Photos", "Customer phones" ],
      css_select("table.rows-table thead th").map { it.text.strip }
    assert_select "a[href=?]", public_view_row_path(@view, @shop.deck, token: @token), text: "Deck"
    assert_select ".chip--option.chip--#{Field::Types::Choices.color(@stage.value_type.choices.first)}", "Open"
    assert_select ".chip--link", "Acme Builders"
    assert_select "a[href*='#{@shop.acme.id}']", 0, "a linked row is never opened through the link"
    assert_includes response.body, "555 0100"
    assert_includes response.body, "Feb 8, 2027"
    assert_includes response.body, "$12.50"
    assert_includes response.body, "50.00", "a formula of the view's own fields"
    deck_file = Page.find(@shop.deck.id).files.find { it.filename.to_s == "deck.txt" }.blob
    assert_select "a[href=?][rel~=noopener][rel~=nofollow]", public_file_path(deck_file.signed_id, token: @token, disposition: "attachment"), text: "deck.txt"
    (HIDDEN + MEMBER_NAMES + [ "Lead", "Secret", "Plans", "Customers" ]).each { assert_not_includes response.body, it }
    assert_select "form, input, button, textarea, select, script", count: 0
    assert_select "meta[name=robots][content*=noindex]"
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_equal "no-referrer", response.headers["Referrer-Policy"]
  end

  test "a row the filter keeps opens with the view's fields only; anything else the link does not reach is 404" do
    get public_view_row_path(@view, @shop.deck, token: @token)
    assert_response :success
    assert_select "h1", "Deck"
    assert_equal [ "Price", "Qty", "Customer", "Customer phone", "Amount", "Stage", "Due", "Photos", "Customer phones" ],
      css_select(".row-value__label").map { it.text.strip }
    assert_select "a[href=?]", public_view_path(@view, token: @token)
    (HIDDEN + MEMBER_NAMES + [ "Notes", "Comments" ]).each { assert_not_includes response.body, it }

    other = @jobs.views.create!(name: "Every job")
    elsewhere = Page.add(created_by: members(:owner), title: "Elsewhere")
    [ public_view_row_path(@view, @shop.fence, token: @token),      # the filter leaves it out
      public_view_row_path(@view, @shop.acme, token: @token),       # a linked row
      public_view_row_path(@view, Page.maximum(:id) + 10, token: @token),
      public_view_path(other, token: @token),                       # another view's address
      public_view_row_path(other, @shop.deck, token: @token),
      public_page_path(@jobs, token: @token),                       # the table's whole page
      public_link_page_path(token: @token),
      public_page_path(@shop.deck, token: @token),
      public_page_path(@shop.acme, token: @token),
      public_page_path(@shop.customers, token: @token),             # another table
      public_page_path(elsewhere, token: @token),
      public_view_path(@view, token: @token, format: :json),
      public_view_path(@view, token: "not-the-token"),
      public_view_path(@view) ].each do |url|
      get url
      assert_response :not_found, url
    end
  end

  test "a file is served only from a field the view shows, on a row its filter keeps" do
    deck = Page.find(@shop.deck.id)
    shown = deck.files.find { it.filename.to_s == "deck.txt" }.blob
    hidden = deck.files.find { it.filename.to_s == "plan.txt" }.blob
    left_out = Page.find(@shop.fence.id).files.sole.blob
    in_notes = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("notes"), filename: "notes.txt", content_type: "text/plain")
    deck.update!(body: ActionText::Content.new("<p>N</p>").append_attachables([ in_notes ]))
    in_table = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("table"), filename: "table.txt", content_type: "text/plain")
    Page.find(@jobs.id).update!(body: ActionText::Content.new("<p>T</p>").append_attachables([ in_table ]))

    get public_file_path(shown.signed_id, token: @token)
    assert_response :success
    assert_equal "deck.txt", response.body
    [ hidden, left_out, in_notes, in_table ].each do |blob|
      get public_file_path(blob.signed_id, token: @token)
      assert_response :not_found, blob.filename.to_s
    end
  end

  test "a file in a field unhidden behind datum's back is not served; one in a field the link shows still is" do
    deck = Page.find(@shop.deck.id)
    shown = deck.files.find { it.filename.to_s == "deck.txt" }.blob
    hidden = deck.files.find { it.filename.to_s == "plan.txt" }.blob
    @view.update_columns(hidden_fields: [ @secret.key ])

    get public_view_path(@view, token: @token)
    assert_response :success, "the link stays on"
    get public_file_path(hidden.signed_id, token: @token)
    assert_response :not_found
    get public_file_path(shown.signed_id, token: @token)
    assert_response :success
    assert_equal "deck.txt", response.body
  end

  test "values from another table show while the maker may see it, and go when they are restricted out, deactivated or removed" do
    token = make_link(@view, by: members(:editor))
    shows = ->(expected) do
      [ public_view_path(@view, token: token), public_view_row_path(@view, @shop.deck, token: token) ].each do |url|
        get url
        assert_response :success, url
        [ "Acme Builders", "555 0100", "Customer phones" ].each { expected ? assert_includes(response.body, it, url) : assert_not_includes(response.body, it, url) }
        assert_includes response.body, "50.00", "a formula of the table's own fields stays"
      end
    end
    shows.(true)

    Sharing.new(members(:owner), @shop.customers).restrict
    shows.(false)
    assert_select "th", text: "Customer", count: 0

    Sharing.new(members(:owner), @shop.customers).open
    shows.(true)
    assert members(:editor).deactivate
    shows.(false)
    members(:editor).update!(deactivated_at: nil)
    shows.(true)
    assert members(:editor).remove(by: members(:owner))
    shows.(false)
  end

  test "a switched-off link, a deleted view and a trashed table answer 404; restoring the table opens it again" do
    sign_in_as members(:editor)
    delete page_view_public_link_path(@jobs, @view)
    assert_redirected_to page_sharing_path(@jobs, anchor: "public-links")
    sign_out
    [ public_view_path(@view, token: @token), public_view_row_path(@view, @shop.deck, token: @token) ].each do |url|
      get url
      assert_response :not_found
      assert_select "h1", "This link is no longer available.", "the public gone page (#112), not the app's 404"
      assert_select "form, input, script", 0
    end

    token = make_link(@view)
    Page.find(@jobs.id).trash(by: members(:owner))
    get public_view_path(@view, token: token)
    assert_response :not_found
    Page.find(@jobs.id).restore
    get public_view_path(@view, token: token)
    assert_response :success

    other = Views::Edit.new(members(:owner), @jobs).create("name" => "Gone soon").view
    gone = make_link(other)
    assert Views::Edit.new(members(:owner), @jobs).delete(other).ok?
    assert_not Share.exists?(view_id: other.id), "the link goes with its view"
    get public_view_path(other, token: gone)
    assert_response :not_found
  end

  test "Find's matches (#117) never answer a public link's token" do
    [ {}, { token: @token }, { token: @token, view: @view.id, q: "Fence" } ].each do |params|
      get matches_page_rows_path(@jobs, format: :json), params: params
      assert_includes [ 302, 401, 404 ], response.status, params.inspect
      assert_not_includes response.body, "Fence"
      assert_not_includes response.body, @shop.fence.id.to_s
    end
    get matches_page_rows_path(@jobs), params: { token: @token, q: "Fence" }
    assert_redirected_to new_session_url, "a member's route: a token is not a session"
  end

  test "nothing is ever writable through a view link" do
    access = Access.new(nil, link: Share.find_link(@token))
    [ @jobs, @shop.deck, nil ].each { assert_not access.allow?(:edit, it) }
    assert access.allow?(:view, @jobs)
    assert access.allow?(:view, @shop.deck)
    assert_not access.allow?(:view, @shop.fence)
    assert_not access.allow?(:view, @shop.customers)
    assert_empty access.children_of(@jobs).to_a
    assert_empty access.visible_ancestors(@shop.deck)
  end

  test "a view that groups or needs a person field cannot be shared, and one changed to need it has its link switched off" do
    by_lead = Views::Edit.new(members(:owner), @jobs).create("name" => "By lead", "group_by" => { "field" => @lead.key, "direction" => "asc" }).view
    sign_in_as members(:owner)
    get page_sharing_path(@jobs)
    assert_includes response.body, "It groups rows by Lead, which shows member names. A public link never does."
    post page_view_public_link_path(@jobs, by_lead)
    assert_redirected_to page_sharing_path(@jobs, anchor: "public-links")
    assert_equal "It groups rows by Lead, which shows member names. A public link never does.", flash[:alert]
    assert_not Share.exists?(view_id: by_lead.id)
    sign_out

    result = Views::Edit.new(members(:owner), @jobs).update(@view, { "group_by" => { "field" => @lead.key, "direction" => "asc" } })
    assert_equal [ "The public link on Open jobs is switched off. It groups rows by Lead, which shows member names. A public link never does." ], result.notices
    get public_view_path(@view, token: @token)
    assert_response :not_found
    assert Views::Edit.new(members(:owner), @jobs).update(@view, { "group_by" => nil }).ok?
    get public_view_path(@view, token: @token)
    assert_response :not_found, "switched off, it stays off until a member makes a new link"
  end

  test "a view that filters by a field from a table its maker may not see cannot be shared by them" do
    Sharing.new(members(:owner), @shop.customers).restrict
    view = Views::Edit.new(members(:owner), @jobs).create("name" => "Acme only",
      "filters" => [ { "field" => @shop.key("Customer phone"), "op" => "is_not_empty" } ]).view
    assert view, "the owner may filter by it"
    sign_in_as members(:editor)
    post page_view_public_link_path(@jobs, view)
    assert_equal "It uses Customer phone, which shows data you do not have access to.", flash[:alert]
    assert_not Share.exists?(view_id: view.id)
  end

  test "the view's own filter applies even on a field the visitor is not shown, and a grouped grid has its headings" do
    write_values(@shop, @shop.fence, { "Lead" => members(:editor).id, "Stage" => @open })
    Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Shed", @stage.key => @done)
    assert Views::Edit.new(members(:owner), @jobs, confirm_public: true).update(@view, { "filters" => [ { "field" => @lead.key, "op" => "is_not_empty" } ],
      "group_by" => { "field" => @stage.key, "direction" => "asc" } }).ok?
    get public_view_path(@view, token: @token)
    assert_equal %w[Deck Fence], css_select("table.rows-table tbody th[scope=row]").map { it.text.strip }
    assert_not_includes response.body, "Shed"
    assert_equal [ "Open 2 rows" ], css_select(".public-group__heading").map { it.text.squish }
  end

  test "a grid shows 50 rows at a time, and any batch is answered" do
    60.times { |i| Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Job #{i}", @stage.key => @open) }
    get public_view_path(@view, token: @token)
    assert_equal 50, css_select("table.rows-table tbody th[scope=row]").size
    assert_select "a[href=?]", public_view_path(@view, token: @token, batch: 2), text: "Next rows"
    get public_view_path(@view, token: @token, batch: 2)
    assert_equal 11, css_select("table.rows-table tbody th[scope=row]").size
    [ "99999999999999999999999", "-1", "x" ].each do |batch|
      get public_view_path(@view, token: @token, batch: batch)
      assert_response :success, batch
    end
    get public_view_path(@view), params: { token: @token, batch: { a: 1 } }
    assert_response :success
  end

  test "a batch past the end shows the last page that has rows (#128)" do
    60.times { |i| Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Job #{i}", @stage.key => @open) }
    [ "3", "999999" ].each do |batch|
      get public_view_path(@view, token: @token, batch: batch)
      assert_response :success
      assert_includes response.body, "Rows 51 to 61 of 61 rows"
      assert_equal 11, css_select("table.rows-table tbody th[scope=row]").size
      assert_select "a[href=?]", public_view_path(@view, token: @token, batch: 1), text: "Previous rows"
      assert_select "a", text: "Next rows", count: 0
    end
  end

  test "a board shows its columns in order, leaves hidden ones out, caps the cards and opens a card's row" do
    board = Views::Edit.new(members(:owner), @jobs).create("name" => "Stages", "layout" => "board",
      "group_by" => { "field" => @stage.key, "direction" => "asc" }, "card_fields" => [ @shop.key("Price"), @lead.key, @shop.key("Customer") ]).view
    assert Views::Edit.new(members(:owner), @jobs).update(board, { "hide_columns" => [ @done ] }).ok?
    token = make_link(board)
    (Public::ViewsController::CARDS + 2).times { |i| Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Job #{i}", @stage.key => @open) }

    get public_view_path(board, token: token)
    assert_response :success
    assert_equal [ "Open", "No value" ], css_select(".public-board__column-name").map { it.text.strip }
    assert_equal Public::ViewsController::CARDS, css_select(".public-board__column").first.css(".card").size
    assert_includes response.body, "3 more rows in Open"
    assert_select ".card a[href=?]", public_view_row_path(board, @shop.deck, token: token), text: "Deck"
    assert_includes response.body, "$12.50"
    assert_includes response.body, "Acme Builders"
    (MEMBER_NAMES + [ "Fence", "Lead", "Combination" ]).each { assert_not_includes response.body, it }

    get public_view_row_path(board, @shop.fence, token: token)
    assert_response :not_found, "a card in a hidden column is not shown"
    get public_view_row_path(board, @shop.deck, token: token)
    assert_equal [ "Stage", "Price", "Customer" ], css_select(".row-value__label").map { it.text.strip }
  end

  test "a calendar shows the month asked for, its neighbours and the rows with no date; any month is answered" do
    calendar = Views::Edit.new(members(:owner), @jobs).create("name" => "Due dates", "layout" => "calendar", "date_field" => @due.key,
      "card_fields" => [ @shop.key("Price") ]).view
    token = make_link(calendar)

    get public_view_path(calendar, token: token, month: "2027-02")
    assert_response :success
    assert_select "h2", "February 2027"
    assert_select "a[href=?]", public_view_path(calendar, token: token, month: "2027-01"), text: "Previous month"
    assert_select "a[href=?]", public_view_path(calendar, token: token, month: "2027-03"), text: "Next month"
    assert_select ".public-calendar__day[data-day='2027-02-08'] a[href=?]", public_view_row_path(calendar, @shop.deck, token: token), text: /Deck/
    assert_select ".public-calendar__day[data-day='2027-02-08'] .public-calendar__day-name", "Monday, February 8, 2027"
    assert_select ".calendar-undated a .card__title", text: "Fence"
    MEMBER_NAMES.each { assert_not_includes response.body, it }

    [ "x", "2027-13", "99999-01", "0000-01", "2027-02-01", "" ].each do |month|
      get public_view_path(calendar, token: token, month: month)
      assert_response :success, month
      assert_select "h2", Clock.today.strftime("%B %Y"), month
    end
    get public_view_path(calendar), params: { token: token, month: [ "2027-02" ] }
    assert_response :success
  end

  test "no public cell can print linked row ids: a lookup of a link field is refused when made" do
    result = Fields::Shape.new(members(:owner), @jobs).add(name: "Client's jobs", type: "lookup",
      options: { "link" => @shop.key("Customer"), "field" => @shop.key("Jobs") })
    assert_equal [ "Client's jobs cannot show Jobs: a lookup shows a plain value, not link (use a formula for more)." ], result.problems
  end

  test "a link to the same table shows only the rows the view keeps; a lookup, rollup or formula through one is left out" do
    porch = Rows::Write.new(members(:owner)).create(@jobs, @shop.key("Job name") => "Porch", @stage.key => @open).row
    related = add_field(@jobs, "Related", "link", { "table" => @jobs.id })
    through = [ add_field(@jobs, "Related secret", "lookup", { "link" => related.key, "field" => @secret.key }),
      add_field(@jobs, "Related count", "rollup", { "link" => related.key, "field" => @shop.key("Job name"), "function" => "count" }),
      add_field(@jobs, "Related names", "formula", { "formula" => %({Related} & "!") }) ]
    assert Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { related.key => [ @shop.fence.id, porch.id ] }).ok?
    shown = [ related.key, *through.map(&:key) ]
    edit = Views::Edit.new(members(:owner), @jobs, confirm_public: true)
    assert edit.update(@view, { "show" => shown }).ok?, "new fields start hidden in a shared view"
    open_only = [ { "field" => @stage.key, "op" => "is", "value" => @open } ]
    board = edit.create("name" => "Stages", "layout" => "board", "group_by" => { "field" => @stage.key, "direction" => "asc" }, "card_fields" => shown, "filters" => open_only).view
    calendar = edit.create("name" => "Due", "layout" => "calendar", "date_field" => @due.key, "card_fields" => shown, "filters" => open_only).view
    tokens = { @view => @token, board => make_link(board), calendar => make_link(calendar) }

    pages = tokens.flat_map { |view, token| [ public_view_path(view, token: token, month: "2027-02"), public_view_row_path(view, @shop.deck, token: token) ] }
    pages.each do |url|
      get url
      assert_response :success, url
      assert_select ".chip--link", { text: "Porch" }, "#{url}: a linked row the view keeps shows"
      [ "Fence", "Fence code 9902", "Related secret", "Related count", "Related names" ].each { assert_not_includes response.body, it, url }
    end

    sign_in_as members(:owner)
    get page_sharing_path(@jobs, view: @view.id)
    preview = css_select("#view-link-#{@view.id} .share-link__preview").sole.text.squish
    assert_includes preview, "Related secret, as it reads other rows of this table, which the view may not show"
    assert_includes preview, "Related names, as it reads other rows of this table"
  end

  test "the maker restricted out of the table leaves the link on; values from another table still follow the maker's access to it" do
    token = make_link(@view, by: members(:editor))
    Sharing.new(members(:owner), @jobs).restrict
    assert_not Access.new(members(:editor)).allow?(:view, @jobs)
    get public_view_path(@view, token: token)
    assert_response :success, "a public link is a grant of its own"
    assert_includes response.body, "Deck"
    assert_includes response.body, "Acme Builders", "the maker may still view Customers"
    Sharing.new(members(:owner), @shop.customers).restrict
    get public_view_path(@view, token: token)
    assert_response :success
    assert_not_includes response.body, "Acme Builders"
  end

  test "nothing a visitor or member sends changes the view a link shows: filters, sorts, hiding, grouping or search" do
    sent = { filters: [ { field: @shop.key("Job name"), op: "is", value: "Fence" } ], sorts: [ { field: @shop.key("Job name"), direction: "desc" } ],
      hidden: [ @shop.key("Price") ], hidden_fields: [ @shop.key("Price") ], group_by: { field: @secret.key, direction: "asc" },
      summaries: { @shop.key("Price") => "sum" }, field_order: [ @secret.key, @shop.key("Price") ],
      group: @secret.key, q: "Fence", view: Views::Edit.new(members(:owner), @jobs).create("name" => "Every job").view.id }
    private_state = %i[filters sorts group_by summaries hidden_fields field_order].to_h { [ it, sent[it].to_json ] } # as the grid sends them (#121)
    forms = [ sent, sent.transform_values { it.is_a?(Integer) || it.is_a?(String) ? it : it.to_json } ]
    saved = ->(url) { get(url) && [ response.status, css_select("table.rows-table th").map { it.text.strip }, css_select(".row-value__label").map { it.text.strip } ] }
    baseline = [ public_view_path(@view, token: @token), public_view_row_path(@view, @shop.deck, token: @token) ].to_h { [ it, saved.(it) ] }
    assert_includes baseline.values.first[1], "Price"

    [ nil, members(:editor) ].each do |member|
      sign_in_as member if member
      if member # a member's private state for the view, as the grid keeps it, sent to the app first
        get page_rows_path(@jobs, format: :json), params: { view: @view.id, **private_state }
        assert_response :success
      end
      baseline.each do |url, expected|
        forms.each do |params|
          get url, params: params
          assert_equal expected, [ response.status, css_select("table.rows-table th").map { it.text.strip }, css_select(".row-value__label").map { it.text.strip } ],
            "#{url} #{params.keys} #{member&.name}"
          assert_not_includes response.body, "Fence code 9902"
        end
      end
      get public_view_row_path(@view, @shop.fence, token: @token), params: forms.last
      assert_response :not_found, "no parameter opens a row the view leaves out"
      sign_out if member
    end
  end

  test "the whole-table link draws the same cells, and a link it may not show reads once, quietly" do
    sign_in_as members(:owner)
    post page_public_link_path(@jobs)
    page_token = Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
    sign_out
    Sharing.new(members(:owner), @shop.customers).restrict

    get public_link_page_path(token: page_token)
    assert_response :success
    assert_equal %w[Deck Fence], css_select("table.rows-table tbody th[scope=row]").map { it.text.strip }
    assert_includes response.body, "Combination 4471", "a whole-table link still shows every field"
    assert_select ".chip--option", "Open"
    assert_includes response.body, "Feb 8, 2027"
    assert_not_includes response.body, "you cannot see"
    assert_equal 1, response.body.scan("come from tables this link does not show").size
    (MEMBER_NAMES + [ "Acme Builders", "555 0100" ]).each { assert_not_includes response.body, it }
  end

  test "the view link and the whole-table link live side by side; each view keeps one" do
    sign_in_as members(:owner)
    post page_public_link_path(@jobs)
    sign_out
    get public_view_path(@view, token: @token)
    assert_response :success, "making the table's link leaves the view's on"

    again = make_link(@view)
    get public_view_path(@view, token: @token)
    assert_response :not_found, "a new link for the view stops the old one"
    get public_view_path(@view, token: again)
    assert_response :success
    assert_equal 1, Share.links.switched_on.where(view_id: @view.id).count
    assert_equal 1, Share.links.switched_on.where(page_id: @jobs.id, view_id: nil).count
  end

  test "a form has no view link, and a viewer cannot make one" do
    form = Views::Edit.new(members(:owner), @jobs).create("layout" => "form", "name" => "Requests").view
    sign_in_as members(:owner)
    post page_view_public_link_path(@jobs, form)
    assert_response :not_found
    sign_in_as members(:viewer)
    post page_view_public_link_path(@jobs, @view)
    assert_response :not_found
    delete page_view_public_link_path(@jobs, @view)
    assert_response :not_found
    get public_view_path(@view, token: @token)
    assert_response :success
  end

  test "an agent's change that the public link would show is refused unless it sends confirm_public; one the link does not show needs nothing (#129)" do
    _, token = create_agent(members(:owner), role: "editor")
    path = "/api/v1/views/#{@view.id}"
    sentence = "This view has a public link: anyone with it will see this change. Send confirm_public: true to save it."

    answer = api(:patch, path, token: token, params: { hidden_fields: [] })
    assert_response :unprocessable_entity
    assert_equal sentence, answer.dig("error", "message") || answer.dig("errors", 0, "message")
    assert_equal [ @secret.key, @plans.key ], @view.reload.hidden_fields
    answer = api(:patch, path, token: token, params: { filters: [] })
    assert_response :unprocessable_entity
    get public_view_path(@view, token: @token)
    assert_not_includes response.body, "Combination 4471"
    assert_not_includes response.body, "Fence"

    api(:patch, path, token: token, params: { name: "Open work", field_widths: { @shop.key("Job name") => 240 } })
    assert_response :success, "a new name and a width leave the link as it is"
    api(:patch, path, token: token, params: { hidden_fields: [], confirm_public: true })
    assert_response :success
    get public_view_path(@view, token: @token)
    assert_includes response.body, "Combination 4471", "the agent said it means it"

    unshared = Views::Edit.new(members(:owner), @jobs).create("name" => "Mine", "hidden_fields" => [ @secret.key ]).view
    api(:patch, "/api/v1/views/#{unshared.id}", token: token, params: { hidden_fields: [] })
    assert_response :success, "a view with no link needs nothing"

    result = api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call",
      params: { name: "update_view", arguments: { id: @view.id, hidden_fields: [ @secret.key ] } } })["result"]
    assert result["isError"]
    assert_includes result.dig("content", 0, "text"), "Send confirm_public: true"
    result = api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: "tools/call",
      params: { name: "update_view", arguments: { id: @view.id, hidden_fields: [ @secret.key ], confirm_public: true } } })["result"]
    assert_not result["isError"], result.dig("content", 0, "text")
  end

  test "the app's own save of a change the link would show needs the member's yes, which its grid sends (#129)" do
    sign_in_as members(:editor)
    patch page_view_path(@jobs, @view), as: :json, params: { view: { hidden_fields: [] } }
    assert_response :unprocessable_entity
    assert_equal({ "errors" => [ "This view has a public link: anyone with it will see this change." ], "confirm_public" => true }, response.parsed_body)
    patch page_view_path(@jobs, @view), as: :json, params: { view: { hidden_fields: [] }, confirm_public: true }
    assert_response :success
    patch page_view_path(@jobs, @view), as: :json, params: { view: { row_height: "tall" } }
    assert_response :success, "the row height is not on the link"
  end

  private
    def upload(name) = Rack::Test::UploadedFile.new(StringIO.new(name), "text/plain", original_filename: name)

    # Makes view's link through the share page as member; its token.
    def make_link(view, by: members(:owner))
      sign_in_as by
      post page_view_public_link_path(view.table_id, view)
      assert flash[:link], flash[:alert]
      url = flash[:link]
      assert_equal public_view_path(view), URI(url).path
      sign_out
      Rack::Utils.parse_query(URI(url).query).fetch("token")
    end
end
