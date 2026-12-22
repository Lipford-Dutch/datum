require "test_helper"

# A view's public link fails closed (#103, review round 1): whatever widens
# what it shows, other than a member editing that view, switches the link
# off or keeps the new thing hidden, and the member is told. A field change
# that drops the view's filter, grouping, a hidden column or its date
# switches the link off, saying why; a field added to the table is hidden
# in each grid view with a live link.
class ViewLinkFailClosedTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @due.key => "2027-02-08" })
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @open = edit.create("name" => "Open jobs", "filters" => [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ]).view
    @cheap = edit.create("name" => "Cheap", "filters" => [ { "field" => @jobs.price.key, "op" => "<", "value" => "500" } ]).view
    @plain = edit.create("name" => "Every job").view
    @tokens = [ @open, @cheap, @plain ].to_h { [ it, make_link(it) ] }
  end

  test "removing the choice a view filters by switches its link off, says so, and leaves other links on" do
    get public_view_path(@open, token: @tokens[@open])
    assert_not_includes response.body, "Fence"

    sign_in_as members(:owner)
    patch page_field_path(@jobs.table, @jobs.status), params: { field: { choices: { "0" => { id: @jobs.done, name: "Done" } }, choices_shown: [ @jobs.open, @jobs.done ] } }
    assert_equal [ "Done" ], @jobs.status.reload.value_type.choices.map { it["name"] }
    assert_equal "The public link on Open jobs is switched off: its filter on Status no longer applies. Make a new link when the view is right.", flash[:notice]
    get page_view_path(@jobs.table, @open)
    assert_select ".view-link-note", /The public link on this view was switched off: its filter on Status no longer applies/
    sign_out

    get public_view_path(@open, token: @tokens[@open])
    assert_response :not_found
    get public_view_row_path(@open, @jobs.fence, token: @tokens[@open])
    assert_response :not_found
    [ @cheap, @plain ].each do |view|
      get public_view_path(view, token: @tokens[view])
      assert_response :success, "#{view.name}: its view was untouched"
    end
  end

  test "deleting the field a view filters by switches its link off, in the JSON answer too" do
    sign_in_as members(:owner)
    delete page_field_path(@jobs.table, @jobs.price, format: :json)
    assert_response :success
    assert_equal [ "The public link on Cheap is switched off: its filter on Price no longer applies. Make a new link when the view is right." ],
      response.parsed_body["notices"]
    sign_out
    get public_view_path(@cheap, token: @tokens[@cheap])
    assert_response :not_found
    get public_view_row_path(@cheap, @jobs.roof, token: @tokens[@cheap])
    assert_response :not_found
    get public_view_path(@open, token: @tokens[@open])
    assert_response :success
  end

  test "a retype through the API that drops a filter or a calendar's date switches those links off, and the answer says so" do
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Due dates", "layout" => "calendar", "date_field" => @due.key).view
    calendar_token = make_link(calendar)
    _, token = create_agent(members(:owner), role: "editor")
    answer = api(:patch, "/api/v1/fields/#{@due.id}", token: token, params: { type: "text" })
    assert_response :success
    assert_equal [ "The public link on Due dates is switched off: its date field Due no longer applies. Make a new link when the view is right." ], answer["notices"]
    answer = api(:patch, "/api/v1/fields/#{@jobs.price.id}", token: token, params: { type: "text" })
    assert_equal [ "The public link on Cheap is switched off: its filter on Price no longer applies. Make a new link when the view is right." ], answer["notices"]
    get public_view_path(calendar, token: calendar_token)
    assert_response :not_found
    get public_view_path(@cheap, token: @tokens[@cheap])
    assert_response :not_found
    get public_view_path(@plain, token: @tokens[@plain])
    assert_response :success
  end

  test "removing a board's hidden column switches its link off" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Stages", "layout" => "board",
      "group_by" => { "field" => @jobs.status.key, "direction" => "asc" }, "hidden_columns" => [ @jobs.done ]).view
    token = make_link(board)
    get public_view_row_path(board, @jobs.fence, token: token)
    assert_response :not_found

    result = Fields::Shape.new(members(:owner), @jobs.table).update_choices(@jobs.status, [ { "id" => @jobs.open, "name" => "Open" } ])
    assert_equal [ "The public link on Stages is switched off: a column it hid was removed. Make a new link when the view is right." ], result.notices
    get public_view_row_path(board, @jobs.fence, token: token)
    assert_response :not_found
  end

  test "a view sorted by a person field cannot be shared, and a shared view that gains such a sort has its link switched off, saying so" do
    lead = add_field(@jobs.table, "Lead", "person")
    sentence = "It sorts by Lead, a person field. Public links never show or order by people."
    sorted = Views::Edit.new(members(:owner), @jobs.table).create("name" => "By lead", "sorts" => [ { "field" => lead.key, "direction" => "asc" } ]).view
    assert_raises(Sharing::Refused, match: sentence) { Sharing.new(members(:owner), @jobs.table).create_view_link(sorted) }
    filtered = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Mine", "filters" => [ { "field" => lead.key, "op" => "is_not_empty" } ]).view
    assert Sharing.new(members(:owner), @jobs.table).create_view_link(filtered), "a filter on a person field stays allowed"

    sign_in_as members(:editor)
    patch page_view_path(@jobs.table, @plain, format: :json), params: { view: { add_sorts: [ { field: lead.key, direction: "desc" } ] } }, as: :json
    assert_response :success
    assert_equal [ "The public link on Every job is switched off. #{sentence}" ], response.parsed_body["notices"]
    get page_view_path(@jobs.table, @plain)
    assert_select ".view-link-note", /The public link on this view was switched off\. It sorts by Lead/
    sign_out
    get public_view_path(@plain, token: @tokens[@plain])
    assert_response :not_found
    get public_view_path(@open, token: @tokens[@open])
    assert_response :success, "another view's link is untouched"
  end

  test "a change through the views API (#116's settings too) that leaves a shared view unshareable switches its link off" do
    lead = add_field(@jobs.table, "Lead", "person")
    _, token = create_agent(members(:owner), role: "editor")
    answer = api(:patch, "/api/v1/views/#{@open.id}", token: token, params: { row_height: "tall", summaries: { "Price" => "sum" } })
    assert_response :success
    assert_nil answer["notices"], "a change that leaves the view shareable keeps its link"
    get public_view_path(@open, token: @tokens[@open])
    assert_response :success

    answer = api(:patch, "/api/v1/views/#{@open.id}", token: token, params: { sorts: [ { field: "Lead", direction: "asc" } ] })
    assert_response :success
    assert_equal [ "The public link on Open jobs is switched off. It sorts by #{lead.name}, a person field. Public links never show or order by people." ], answer["notices"]
    assert_equal false, answer.dig("data", "public_link")
    get public_view_path(@open, token: @tokens[@open])
    assert_response :not_found
  end

  test "a member who sees the note can dismiss it, and making a new link clears it" do
    Fields::Shape.new(members(:owner), @jobs.table).delete(@jobs.price)
    sign_in_as members(:editor)
    get page_view_path(@jobs.table, @cheap)
    assert_select ".view-link-note", /switched off/
    delete page_view_public_link_path(@jobs.table, @cheap), params: { dismiss: 1 }
    get page_view_path(@jobs.table, @cheap)
    assert_select ".view-link-note", 0
    get page_sharing_path(@jobs.table)
    assert_select "#view-link-#{@cheap.id}", text: /switched off/, count: 0
  end

  test "a field added to the table is hidden in each grid view with a live link, on the page and the row, until a member shows it" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Stages", "layout" => "board",
      "group_by" => { "field" => @jobs.status.key, "direction" => "asc" }).view
    board_token = make_link(board)
    unshared = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Mine").view

    sign_in_as members(:owner)
    post page_fields_path(@jobs.table), params: { field: { name: "Margin", type: "text" } }
    assert_equal "Margin is hidden in Open jobs, Cheap, and Every job, which have public links.", flash[:notice]
    sign_out
    margin = @jobs.table.fields.reload.find { it.name == "Margin" }
    Rows::Write.new(members(:owner)).update(@jobs.roof, { margin.key => "Thirty percent" })
    assert_includes @plain.reload.hidden_fields, margin.key
    assert_not_includes unshared.reload.hidden_fields, margin.key, "a view without a link shows it as before"
    assert_empty board.reload.hidden_fields, "a board lists its card fields, so it needs no change"

    [ public_view_path(@plain, token: @tokens[@plain]), public_view_row_path(@plain, @jobs.roof, token: @tokens[@plain]),
      public_view_path(board, token: board_token) ].each do |url|
      get url
      assert_response :success, url
      assert_not_includes response.body, "Thirty percent", url
      assert_not_includes response.body, "Margin", url
    end

    assert Views::Edit.new(members(:editor), @jobs.table, confirm_public: true).update(@plain.reload, { "show" => [ margin.key ] }).ok?
    get public_view_path(@plain, token: @tokens[@plain])
    assert_includes response.body, "Thirty percent", "shown on purpose, it is shared"
  end

  test "a link field's partner arriving on a shared table is hidden there too, and the API answer says so" do
    clients = Page.add_table(created_by: members(:owner), title: "Clients")
    _, token = create_agent(members(:owner), role: "editor")
    answer = api(:post, "/api/v1/tables/#{clients.id}/fields", token: token, params: { name: "Jobs", type: "link", options: { table: @jobs.table.id } })
    assert_response :created
    assert_equal [ "Clients is hidden in Open jobs, Cheap, and Every job, which have public links." ], answer["notices"]
    partner = @jobs.table.fields.reload.find { it.name == "Clients" }
    [ @open, @cheap, @plain ].each { assert_includes it.reload.hidden_fields, partner.key }
  end

  test "a calendar month draws at most 5 entries a day and says how many more, however many rows fall on it" do
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Due dates", "layout" => "calendar", "date_field" => @due.key).view
    token = make_link(calendar)
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, Array.new(499) { |i| { @jobs.name.key => "Job #{i}", @due.key => "2027-02-08" } })
    get public_view_path(calendar, token: token, month: "2027-02")
    assert_response :success
    day = css_select(".public-calendar__day[data-day='2027-02-08']").sole
    assert_equal 5, day.css(".calendar-entry").size
    assert_includes day.text, "495 more", "500 rows on the day, Roof among them"
    assert_operator response.body.bytesize, :<, 80_000
  end

  private
    def make_link(view)
      Sharing.new(members(:owner), @jobs.table).create_view_link(view).token
    end
end
