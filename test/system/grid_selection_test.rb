require "application_system_test_case"

# #94: Delete, "Edit field…" and "Move to trash" act on the rows the person
# selected on screen: while Find is open (it hides no row, #101), and after
# an edit has taken a row out of the view's filter (it stays on screen with
# "Rows have changed").
class GridSelectionTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @paid = add_field(@jobs.table, "Paid", "checkbox")
    writer = Rows::Write.new(members(:owner))
    @rows = [ "Shed", "Write the proposal", "Deck", "Send the proposal", "Porch", "Gate" ].map do |name|
      writer.create(@jobs.table, @jobs.name.key => name, @jobs.price.key => "10", @jobs.status.key => "Open").row
    end
    sign_in_as members(:editor)
  end

  test "with Find open, Delete and Move to trash change the selected rows, matched or not" do
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 8
    click_on "Find"
    input = find("input[aria-label='Find in this table']")
    input.fill_in with: "proposal"
    assert_selector ".grid-find__count", text: "2 matches"
    assert_selector "[role=row][data-row]", count: 8

    # Write the proposal and Deck, the row under it.
    find(cell_selector("Write the proposal", "Price")).click
    send_keys [ :shift, :down ], :delete
    assert_text "Cleared 2 values."
    assert_equal [ nil, nil ], [ @rows[1], @rows[2] ].map { it.reload.value(@jobs.price) }
    assert_equal [ 1200, 450.5, 10, 10 ], [ @jobs.roof, @jobs.fence, @rows[0], @rows[3] ].map { it.reload.value(@jobs.price) }

    within(".grid-bulk") { click_on "Move to trash" }
    within("dialog") { click_on "Move to trash" }
    assert_text "2 rows are in the trash."
    assert_equal [ @rows[1].id, @rows[2].id ].sort, Page.rows.trashed.where(parent_id: @jobs.table.id).pluck(:id).sort
  end

  test "after a row leaves the filter, Delete, Edit field and Move to trash change the selected rows" do
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "filters" => [ { "field" => @paid.key, "op" => "is", "value" => false } ])
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 8
    roof, fence, shed, proposal, deck, second, porch, gate = [ @jobs.roof, @jobs.fence, *@rows ]

    # Tick the top row's Paid: it stays on screen. Then clear the next two rows' Price.
    pay(roof)
    select_two(fence, "Price")
    send_keys :delete
    assert_text "Cleared 2 values."
    assert_equal [ nil, nil, 10 ], [ fence, shed, proposal ].map { it.reload.value(@jobs.price) }
    assert_no_selector "[role=row][data-row='#{roof.id}']"

    pay(fence)
    select_two(shed, "Name")
    within(".grid-bulk") { click_on "Edit field…" }
    within("[role=dialog][aria-label='Edit 2 rows']") do
      select "Price", from: "Field"
      fill_in "Value", with: "5"
      click_on "Apply to 2 rows"
    end
    assert_text "Updated 2 rows."
    assert_equal [ 5, 5, 10 ], [ shed, proposal, deck ].map { it.reload.value(@jobs.price) }
    assert_no_selector "[role=row][data-row='#{fence.id}']"

    pay(shed)
    select_two(proposal, "Name")
    within(".grid-bulk") { click_on "Move to trash" }
    within("dialog") { click_on "Move to trash" }
    assert_text "2 rows are in the trash."
    assert_equal [ proposal.id, deck.id ].sort, Page.rows.trashed.where(parent_id: @jobs.table.id).pluck(:id).sort
    assert_not second.reload.trashed?
    assert_equal [ 10, 10 ], [ porch, gate ].map { it.reload.value(@jobs.price) }
  end

  test "a selection past the loaded rows clears every row in it, the loaded ones by id and the rest by place" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 450.times.map { |n| { @jobs.name.key => "Row #{n}", @jobs.price.key => "3" } })
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", minimum: 10

    find(cell_selector("Fence", "Price")).click
    send_keys [ :shift, :control, :end ], :delete
    within("dialog") { click_on "Clear" }
    assert_text "Cleared 464 values." # 457 prices and 7 statuses
    assert_equal 1200, @jobs.roof.reload.value(@jobs.price)
    assert_equal 0, @jobs.table.live_rows.where.not(id: @jobs.roof.id).where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").count
  end

  test "a selection past the loaded rows is refused, changing nothing, when other rows are at its ends now" do
    added = Rows::Write.new(members(:owner)).create_rows(@jobs.table, 450.times.map { |n| { @jobs.name.key => "Row #{n}", @jobs.price.key => "3" } })
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", minimum: 10
    find(cell_selector("Fence", "Price")).click
    send_keys [ :shift, :control, :end ]
    assert_selector ".grid-bulk", text: "457 rows selected"
    assert_selector "[role=row][data-row]", text: "Row 449"

    # A row in the part never loaded goes before its news reaches this grid:
    # every place after it now holds the next row.
    Page.where(id: added[300].row.id).update_all(trashed_at: Time.current)
    within(".grid-bulk") { click_on "Move to trash" }
    within("dialog") { click_on "Move to trash" }
    assert_text "These rows have changed. Refresh and select again."
    assert_equal [ added[300].row.id ], Page.rows.trashed.where(parent_id: @jobs.table.id).pluck(:id)
  end

  test "a selection past the loaded rows is refused by the grid itself, changing nothing, once it has heard rows changed (#125)" do
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "filters" => [ { "field" => @paid.key, "op" => "is", "value" => false } ])
    added = Rows::Write.new(members(:owner)).create_rows(@jobs.table,
      450.times.map { |n| { @jobs.name.key => "Row #{n}", @jobs.price.key => "3", @paid.key => n == 300 } }).map(&:row)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", minimum: 10
    find(cell_selector("Fence", "Price")).click
    send_keys [ :shift, :control, :end ]
    assert_selector ".grid-bulk", text: "456 rows selected"
    assert_selector "[role=row][data-row]", text: "Row 449"

    # Someone else takes a row out of the part never loaded and puts another
    # in: the count, the ends and the view's total are as the grid read them.
    writer = Rows::Write.new(members(:owner))
    writer.update(added[250], { @paid.key => true })
    writer.update(added[300], { @paid.key => false })
    assert_text "Rows have changed"
    within(".grid-bulk") { click_on "Move to trash" }
    within("dialog") { click_on "Move to trash" }
    assert_text "These rows have changed. Refresh and select again."
    assert_empty Page.rows.trashed.where(parent_id: @jobs.table.id)

    assert_presses_work
    click_on "Refresh"
    assert_no_text "Rows have changed"
    find(cell_selector("Fence", "Price")).click
    send_keys [ :shift, :control, :end ], :delete
    within("dialog") { click_on "Clear" }
    assert_text "Cleared 463 values." # 456 prices and 7 statuses
    assert_equal 3, added[250].reload.value(@jobs.price)
    assert_nil added[300].reload.value(@jobs.price)
  end

  test "a long selection over a collapsed group clears the rows shown, by id and by place, and none in the group" do
    writer = Rows::Write.new(members(:owner))
    done = writer.create_rows(@jobs.table, 250.times.map { |n| { @jobs.name.key => "Done #{n}", @jobs.price.key => "3", @jobs.status.key => "Done" } })
    writer.create_rows(@jobs.table, 400.times.map { |n| { @jobs.name.key => "Row #{n}", @jobs.price.key => "3" } })
    @jobs.table.default_view.update!(group_by: { field: @jobs.status.key })
    # Lines: Open (Roof and the six above, places 0-6), Done (Fence and 250 more,
    # 7-257) collapsed, then Empty (258-657), over four blocks of 200; under
    # 500 rows, so it clears in the request.
    visit page_path(@jobs.table)
    find(".grid-row--group", text: "Done").click
    assert_selector ".grid-row--group[aria-expanded=false]", text: "Done"

    find(cell_selector("Roof", "Price")).click
    send_keys [ :shift, :control, :end ]
    assert_selector "[role=row][data-row]", text: "Row 399"
    send_keys [ :shift, :left ], [ :shift, :left ]
    assert_selector ".grid-bulk", text: "407 rows selected"
    send_keys :delete
    assert_text "Cleared 407 values."
    priced = @jobs.table.live_rows.where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").pluck(:id)
    assert_equal [ @jobs.fence.id, *done.map { it.row.id } ].sort, priced.sort
  end

  test "a long selection under a private sort clears the rows in the order the person sees" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 450.times.map { |n| { @jobs.name.key => "Row #{n}", @jobs.price.key => (n + 1).to_s } })
    visit page_path(@jobs.table)
    click_on "Sort"
    within("[role=dialog][aria-label=Sorts]") do
      click_on "Add a sort"
      select "Price", from: "Field"
      select "Descending", from: "Direction"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_empty @jobs.table.default_view.reload.sorts

    # Roof ($1,200), Fence ($450.50), Row 449 ($450), then Row 448 to the end.
    find(cell_selector("Row 448", "Price")).click
    send_keys [ :shift, :control, :end ]
    assert_selector "[role=row][data-row]", text: "Row 0"
    send_keys [ :shift, :left ], [ :shift, :left ]
    assert_selector ".grid-bulk", text: "455 rows selected"
    send_keys :delete
    assert_text "Cleared 455 values."
    priced = @jobs.table.live_rows.where("json_extract(vals, ?) IS NOT NULL", "$.\"#{@jobs.price.key}\"").pluck(:title)
    assert_equal [ "Fence", "Roof", "Row 449" ], priced.sort
  end

  test "Ctrl+A selects every cell of the view, and in a cell being edited its text; Shift+click and Ctrl+Shift+Home select a block" do
    visit page_path(@jobs.table)
    find(cell_selector("Deck", "Price")).click
    send_keys [ :control, "a" ]
    assert_selector ".grid-bulk", text: "8 rows selected"
    send_keys :escape
    assert_no_selector ".grid-bulk"

    find(cell_selector("Deck", "Name")).click
    send_keys :enter
    input = find(".grid-editor input, .grid-editor textarea", match: :first)
    send_keys [ :control, "a" ]
    assert_equal [ 0, 4 ], page.evaluate_script("[document.activeElement.selectionStart, document.activeElement.selectionEnd]")
    assert_no_selector ".grid-bulk"
    input.send_keys :escape

    find(cell_selector("Fence", "Name")).click
    find(cell_selector("Deck", "Price")).click(:shift)
    assert_selector ".grid-bulk", text: "4 rows selected"
    send_keys [ :control, :shift, :home ]
    assert_selector ".grid-bulk", text: "2 rows selected" # from Fence, the anchor, up to Roof
  end

  test "Edit field's Apply waits for a value or Clear value" do
    visit page_path(@jobs.table)
    find(cell_selector("Roof", "Name")).click
    send_keys [ :shift, :down ]
    within(".grid-bulk") { click_on "Edit field…" }
    within("[role=dialog][aria-label='Edit 2 rows']") do
      select "Status", from: "Field"
      assert_button "Apply to 2 rows", disabled: true
      assert_text "Choose a value, or tick Clear value."
      select "Done", from: "Value"
      assert_button "Apply to 2 rows", disabled: false
      select "Choose…", from: "Value"
      assert_button "Apply to 2 rows", disabled: true
      check "Clear value"
      assert_button "Apply to 2 rows", disabled: false
      uncheck "Clear value"
      select "Price", from: "Field"
      assert_button "Apply to 2 rows", disabled: true
      fill_in "Value", with: "7"
      assert_button "Apply to 2 rows", disabled: false
    end
  end

  private
    # Ticks a row's Paid; the grid keeps the row on screen and says the rows have changed.
    def pay(row)
      find(cell_selector(row.title, "Paid")).click
      send_keys :space
      assert_text "Rows have changed"
      assert_equal true, row.reload.value(@paid)
    end

    def select_two(row, field_name)
      find(cell_selector(row.title, field_name)).click
      send_keys [ :shift, :down ]
      assert_selector ".grid-bulk", text: "2 rows selected"
    end

    def cell_selector(title, field_name)
      col = find(:grid_header, field_name)["aria-colindex"]
      row = find("[role=row][data-row]", text: title)["data-row"]
      "[role=row][data-row='#{row}'] [role=gridcell][aria-colindex='#{col}']"
    end
end
