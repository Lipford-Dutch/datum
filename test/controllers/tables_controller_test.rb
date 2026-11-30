require "test_helper"

# The HTML screens for tables and rows: adding a table, its field list, its
# views and the grid's frame (the grid reads rows as JSON), and a row page
# with an input per field type, all through the same objects the JSON uses.
# Viewers see values and no inputs.
class TablesControllerTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
  end

  test "an editor adds a table at the top level and inside a page, but not inside a table or a row" do
    sign_in_as members(:editor)
    post tables_path
    table = Page.last
    assert_redirected_to page_path(table)
    assert table.table?
    assert_equal [ "Name" ], table.fields.map(&:name)

    post tables_path, params: { parent_id: pages(:handbook).id }
    assert_equal pages(:handbook), Page.last.parent

    assert_no_difference -> { Page.count } do
      post tables_path, params: { parent_id: @jobs.table.id }
      post tables_path, params: { parent_id: @jobs.roof.id }
      post pages_path, params: { parent_id: @jobs.table.id }
    end
    assert_equal "Pages cannot be added inside a table: add a row instead.", flash[:alert]
  end

  test "the sidebar offers a table and a page screen offers one inside it; a table offers no page inside" do
    sign_in_as members(:editor)
    get page_tree_path
    assert_select "form[action='#{tables_path}'] button", "Add a table"
    get page_path(pages(:handbook))
    assert_select "form[action='#{tables_path}'] input[name=parent_id][value='#{pages(:handbook).id}']"
    get page_path(@jobs.table)
    assert_select "button", text: "Add a page inside", count: 0
    get root_page_children_path
    assert_select "[data-page-id='#{@jobs.table.id}'] .tree__add", 0
  end

  test "the table page lists its fields, its views and the grid of the first, and an editor's controls" do
    sign_in_as members(:editor)
    get page_path(@jobs.table)

    assert_response :success
    assert_equal %w[Name Price Status], css_select("#fields .field-item__name").map(&:text)
    assert_select "#fields [data-field-key='#{@jobs.price.key}'] turbo-frame[src='#{edit_page_field_path(@jobs.table, @jobs.price)}']"
    get edit_page_field_path(@jobs.table, @jobs.price)
    assert_select "turbo-frame button", text: "Delete"
    get edit_page_field_path(@jobs.table, @jobs.name)
    assert_select "turbo-frame button", text: "Delete", count: 0
    assert_select "turbo-frame input[name='field[name]'][value=Name]"
    get page_path(@jobs.table)
    view = @jobs.table.views.sole
    assert_select ".view-tabs a[href='#{page_view_path(@jobs.table, view)}'][aria-current=page]", "All rows"
    assert_select "[data-controller=grid][data-grid-table-value='#{@jobs.table.id}'][data-grid-editable-value=true]"
    assert_select "[data-grid-target=viewport][aria-label='Rows of Jobs']"
    assert_select "button", text: "Add a row"
    assert_select "form[action='#{page_views_path(@jobs.table)}'] button", "Add a view"
    assert_select "form#new_field"
  end

  test "a viewer sees the fields and rows with no controls" do
    sign_in_as members(:viewer)
    get page_path(@jobs.table)
    assert_response :success
    assert_select "#fields .field-item", 3
    # Only the comment box (M10): commenting is not editing.
    assert_select "main form:not(.comment-form)", 0
    assert_select "[data-grid-editable-value=false]"
    assert_select "main button", text: /Add/, count: 0
    assert_select "main summary", text: "View options", count: 0

    get page_path(@jobs.roof)
    assert_select "main h1", "Roof"
    assert_select "main dd", text: "$1,200.00"
    assert_empty css_select("main input").reject { it.ancestors(".comment-form").any? }
    assert_select "main form:not(.comment-form)", 0
  end

  test "an editor adds, renames, reorders and deletes fields by form" do
    sign_in_as members(:editor)
    post page_fields_path(@jobs.table), params: { field: { name: "Crew", type: "single_select", choices_text: "North\nSouth\n" } }
    assert_redirected_to page_path(@jobs.table, anchor: "fields")
    crew = @jobs.table.fields.reload.last
    assert_equal %w[North South], crew.value_type.choices.map { it["name"] }

    post page_fields_path(@jobs.table), params: { field: { name: "crew", type: "text" } }
    assert_equal "This table already has a field called crew.", flash[:alert]

    north, south = crew.value_type.choices.map { it["id"] }
    patch page_field_path(@jobs.table, crew), params: { field: { name: "Team", choices: { "0" => { id: north, name: "Northside" }, "1" => { id: south, name: "" } }, choices_text: "East" } }
    assert_equal [ "Team", %w[Northside East] ], [ crew.reload.name, crew.value_type.choices.map { it["name"] } ]

    patch page_field_move_path(@jobs.table, crew), params: { direction: "up" }
    assert_equal %w[Name Price Team Status], @jobs.table.fields.reload.map(&:name)

    delete page_field_path(@jobs.table, crew)
    assert_equal "Team is deleted.", flash[:notice]
    assert_equal %w[Name Price Status], @jobs.table.fields.reload.map(&:name)
  end

  test "retyping shows how many values will not convert, then converts" do
    notes = add_field(@jobs.table, "Notes", "text")
    write = Rows::Write.new(members(:owner))
    write.update(@jobs.roof, { notes.key => "12" })
    write.update(@jobs.fence, { notes.key => "twelve" })
    sign_in_as members(:editor)

    get edit_page_field_retype_path(@jobs.table, notes, type: "number")
    assert_response :success
    assert_select ".retype-preview", text: /1 row of 2 with a value has a value that will not convert to number/
    assert_equal "text", notes.reload.type

    patch page_field_retype_path(@jobs.table, notes), params: { type: "number", options: { decimals: "1" } }
    assert_redirected_to page_path(@jobs.table, anchor: "fields")
    assert_equal [ "number", 1 ], [ notes.reload.type, notes.options["decimals"] ]
    assert_equal 12, Page.find(@jobs.roof.id).values[notes.key]
  end

  test "the row page has an input that suits each field type" do
    table = @jobs.table
    { "Notes" => "long_text", "Done" => "checkbox", "Due" => "date", "Tags" => "multi_select", "Lead" => "person",
      "Site" => "url", "Email" => "email", "Phone" => "phone", "Photos" => "attachment", "No" => "autonumber" }.each do |name, type|
      add_field(table, name, type, type == "multi_select" ? { choices: %w[A B] } : {})
    end
    sign_in_as members(:editor)
    get page_path(@jobs.roof)

    assert_response :success
    keyed = ->(name) { "values[#{table.fields.reload.find { it.name == name }.key}]" }
    assert_select "h1 input[name='#{keyed.("Name")}'][value=Roof]"
    assert_select "input[name='#{keyed.("Price")}'][inputmode=text][value='1200.00']"
    assert_select "select[name='#{keyed.("Status")}'] option[selected]", "Open"
    assert_select "textarea[name='#{keyed.("Notes")}']"
    assert_select "input[type=checkbox][name='#{keyed.("Done")}']"
    assert_select "input[type=date][name='#{keyed.("Due")}']"
    assert_select "input[type=checkbox][name='#{keyed.("Tags")}[]']", 2
    assert_select "select[name='#{keyed.("Lead")}'] option", text: "Eddie Editor"
    assert_select "input[type=url][name='#{keyed.("Site")}']"
    assert_select "input[type=email][name='#{keyed.("Email")}']"
    assert_select "input[type=tel][name='#{keyed.("Phone")}']"
    assert_select "input[type=file][name='#{keyed.("Photos")}[]']"
    assert_select "input[name='#{keyed.("No")}']", 0
    assert_select "lexxy-editor[name='page[body]']"
  end

  test "the row form saves through the write path and keeps the member's text when refused" do
    sign_in_as members(:editor)
    get page_path(@jobs.roof)
    expected = css_select("input[name=expected]").sole["value"]

    patch page_values_path(@jobs.roof), params: { expected: expected, values: { @jobs.name.key => "Roof", @jobs.price.key => "lots", @jobs.status.key => @jobs.open } }
    assert_response :unprocessable_entity
    assert_select ".flash--alert", /1 field needs a change/
    # M14: the sentence beside its field, which is marked and described by it.
    assert_select "#problem_#{@jobs.price.key}", "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50."
    assert_select "input[name='values[#{@jobs.price.key}]'][value=lots][aria-invalid=true][aria-describedby=problem_#{@jobs.price.key}]"

    patch page_values_path(@jobs.roof), params: { expected: expected, values: { @jobs.name.key => "New roof", @jobs.price.key => "1300", @jobs.status.key => @jobs.open } }
    assert_redirected_to page_path(@jobs.roof)
    assert_equal [ "New roof", 1300 ], [ @jobs.roof.reload.title, @jobs.roof.values[@jobs.price.key] ]
    assert_equal 2, Change.where(page: @jobs.roof).where("created_at > ?", 1.minute.ago).where(member: members(:editor)).count
  end

  test "a row form left open does not undo another member's change to a field it did not touch" do
    sign_in_as members(:editor)
    get page_path(@jobs.roof)
    expected = css_select("input[name=expected]").sole["value"]
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.status.key => "Done", @jobs.price.key => "5" })

    patch page_values_path(@jobs.roof), params: { expected: expected, values: { @jobs.name.key => "Roof", @jobs.price.key => "1200.00", @jobs.status.key => @jobs.open } }
    assert_redirected_to page_path(@jobs.roof)
    assert_equal [ @jobs.done, 5 ], @jobs.roof.reload.values.values_at(@jobs.status.key, @jobs.price.key)

    patch page_values_path(@jobs.roof), params: { expected: expected, values: { @jobs.price.key => "7" } }
    assert_response :conflict
    assert_select ".flash--alert li", /Someone else changed Price/
  end

  test "saving the row form as it was shown records nothing, even for values that would not read back the same" do
    due = add_field(@jobs.table, "Due", "date", { include_time: true })
    done = add_field(@jobs.table, "Paid", "checkbox")
    @jobs.price.update!(options: @jobs.price.options.merge("decimals" => 1))
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => "2026-11-29T14:02:37Z", @jobs.price.key => "1200.5" })
    @jobs.price.update!(options: @jobs.price.options.merge("decimals" => 0)) # now shown as 1201, which would save as 1201
    sign_in_as members(:editor)
    get page_path(@jobs.roof)

    form = css_select("form#row_values").sole
    assert_select "input[type=datetime-local][value='2026-11-29T14:02:37']"
    values = form.css("input[name^='values['], select[name^='values['], textarea[name^='values[']").each_with_object({}) do |input, sent|
      next if input["type"] == "checkbox" && !input["checked"]

      sent[input["name"][/\Avalues\[(\w+)\]/, 1]] = input.name == "select" ? input.at_css("option[selected]")&.[]("value").to_s : input["value"].to_s
    end
    assert_equal "1201", values[@jobs.price.key]
    assert_equal "false", values[done.key]

    assert_no_difference -> { Change.count } do
      patch page_values_path(@jobs.roof), params: { expected: form.at_css("input[name=expected]")["value"], values: values }
    end
    assert_redirected_to page_path(@jobs.roof)
    assert_equal [ "2026-11-29T14:02:37Z", 1200.5 ], Page.find(@jobs.roof.id).values.values_at(due.key, @jobs.price.key)
  end

  test "a row's title saves only when it is sent" do
    sign_in_as members(:editor)
    patch page_path(@jobs.roof), params: { other: "x" }, as: :json
    assert_response :bad_request
    patch page_path(@jobs.roof), params: { page: { body: "x" } }, as: :json
    assert_response :bad_request
    assert_equal [ "Roof", "Roof" ], [ @jobs.roof.reload.title, @jobs.roof.values[@jobs.name.key] ]
  end

  test "a table of 500 fields shows each on one line, its controls loaded when opened" do
    Field.insert_all(497.times.map { { table_id: @jobs.table.id, key: "f#{900_000 + it}", name: "Field #{it}", type: "text", position: it + 3, options: "{}", created_at: Time.current, updated_at: Time.current } })
    assert_equal 500, @jobs.table.fields.count
    sign_in_as members(:editor)

    get page_path(@jobs.table)
    assert_select "#fields .field-item", 500
    assert_select "#fields .field-item form", 0
    assert_operator response.body.bytesize, :<, 400.kilobytes
  end

  test "a row's title saves through the write path, and the row goes to the trash and back" do
    sign_in_as members(:editor)
    patch page_path(@jobs.roof), params: { page: { title: "Roof repair" } }, as: :json
    assert_response :no_content
    assert_equal "Roof repair", Page.find(@jobs.roof.id).values[@jobs.name.key]

    delete page_path(@jobs.roof)
    assert_redirected_to page_path(@jobs.table)
    post trash_page_restoration_path(@jobs.roof)
    assert_redirected_to page_path(@jobs.roof)
    refute @jobs.roof.reload.trashed?
  end

  test "a viewer's form write is refused" do
    sign_in_as members(:viewer)
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }
    assert_response :not_found
    post page_rows_path(@jobs.table), params: { values: { @jobs.name.key => "Mine" } }
    assert_response :not_found
    post page_fields_path(@jobs.table), params: { field: { name: "Mine", type: "text" } }
    assert_response :not_found
    assert_equal 1200, Page.find(@jobs.roof.id).values[@jobs.price.key]
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "signed out, the screens send the visitor to sign in" do
    get page_path(@jobs.table)
    assert_redirected_to new_session_url
    patch page_values_path(@jobs.roof), params: { values: { @jobs.price.key => "1" } }
    assert_redirected_to new_session_url
  end
end
