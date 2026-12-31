require "application_system_test_case"

# The grid in a real browser: the keyboard alone, its ARIA roles and names,
# a refused edit, copy and paste, two members at once, and a viewer.
class GridTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
  end

  test "undo and redo each edit, paste and clear as a single change" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    edit "Roof", "Price", "99"
    assert_value @jobs.roof, @jobs.price, 99
    send_keys [ :control, "z" ]
    assert_value @jobs.roof, @jobs.price, 1200
    send_keys [ :control, :shift, "z" ]
    assert_value @jobs.roof, @jobs.price, 99

    go_to "Roof", "Price"
    clipboard_event("paste", "10\n20")
    assert_text "Pasted 2 values"
    send_keys :delete
    assert_text "Cleared 2 values"
    send_keys [ :control, "z" ]
    assert_value @jobs.roof, @jobs.price, 10
    assert_value @jobs.fence, @jobs.price, 20
    send_keys [ :control, "z" ]
    assert_value @jobs.roof, @jobs.price, 99
    assert_value @jobs.fence, @jobs.price, 450.5
    send_keys [ :control, :shift, "z" ]
    assert_value @jobs.fence, @jobs.price, 20
    send_keys [ :control, :shift, "z" ]
    assert_value @jobs.roof, @jobs.price, nil
    assert_value @jobs.fence, @jobs.price, nil
  end

  test "a conflicting undo leaves both the other member's edit and the rest of the paste intact" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Price"
    clipboard_event("paste", "10\n20")
    assert_text "Pasted 2 values"
    Rows::Write.new(members(:owner)).update(@jobs.fence, { @jobs.price.key => 30 })
    send_keys [ :control, "z" ]
    assert_text "That change can't be undone: someone has edited the cell since."
    assert_value @jobs.roof, @jobs.price, 10
    assert_value @jobs.fence, @jobs.price, 30
  end

  test "dragging a selection fills editable cells in one undo step" do
    add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Twice"
    assert_no_selector ".grid-fill-handle"
    go_to "Roof", "Price"
    send_keys [ :shift, :right ]
    find(".grid-fill-handle").drag_to(find(cell_selector("Fence", "Status")))
    assert_text "Filled 2 values"
    assert_value @jobs.fence, @jobs.price, 1200
    assert_value @jobs.fence, @jobs.status, @jobs.open
    send_keys [ :control, "z" ]
    assert_value @jobs.fence, @jobs.price, 450.5
    assert_value @jobs.fence, @jobs.status, @jobs.done
  end

  test "horizontal fill skips formulas, reports invalid cells and drops redo after a new edit" do
    twice = add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2" })
    notes = add_field(@jobs.table, "Notes", "text")
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Name"
    find(".grid-fill-handle").drag_to(find(cell_selector("Roof", "Notes")))
    assert_text "Filled 1 value."
    assert_text "2 refused"
    assert_value @jobs.roof, notes, "Roof"
    assert_value @jobs.roof, twice, 2400
    send_keys [ :control, "z" ]
    assert_value @jobs.roof, notes, nil
    edit "Roof", "Price", "80"
    assert_value @jobs.roof, @jobs.price, 80
    send_keys [ :control, :shift, "z" ]
    assert_text "Nothing to redo."
  end

  test "the whole grid works from the keyboard: move, select, edit each field type, add a row, open a row" do
    fields = add_every_type
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid

    assert_active "Roof", "Name"
    send_keys :right
    assert_active "Roof", "Price"
    send_keys [ :shift, :right ], [ :shift, :down ]
    assert_selector "[role=gridcell][aria-selected=true]", count: 4
    assert_text "4 cells selected"
    send_keys :escape
    assert_selector "[role=gridcell][aria-selected=true]", count: 1
    assert_active "Fence", "Status"

    go_to "Roof", "Price"
    edit "Roof", "Price", "1,500.25"
    assert_value @jobs.roof, @jobs.price, 1500.25
    assert_active "Fence", "Price"

    edit "Roof", "Notes", "First line", [ :shift, :enter ], "Second line"
    assert_value @jobs.roof, fields["Notes"], "First line\nSecond line"

    edit "Roof", "Count", "abc"
    assert_selector ".grid-editor [role=alert]", text: "Count is not a number"
    send_keys :escape
    edit "Roof", "Count", "42"
    assert_value @jobs.roof, fields["Count"], 42

    edit "Roof", "Share", "12.5%"
    assert_value @jobs.roof, fields["Share"], 12.5

    go_to "Roof", "Done"
    send_keys :space
    assert_selector cell_selector("Roof", "Done") + " .grid-check--ticked"
    assert_value @jobs.roof, fields["Done"], true

    go_to "Roof", "Due"
    send_keys :enter
    find(".grid-editor input[type=date]").send_keys("11292026")
    send_keys :enter
    wait_for { value_of(@jobs.roof, fields["Due"]) == "2026-11-29" }

    go_to "Roof", "Status"
    send_keys "Do"
    assert_selector "[role=listbox] [role=option]", text: "Done"
    send_keys :enter
    wait_for { value_of(@jobs.roof, @jobs.status) == @jobs.done }

    go_to "Roof", "Tags"
    send_keys :enter
    send_keys "Red", :enter
    send_keys [ :backspace ] * 3, "Blue", :enter, :tab
    tags = fields["Tags"].value_type.choices.to_h { [ it["name"], it["id"] ] }
    wait_for { value_of(@jobs.roof, fields["Tags"]) == tags.values_at("Red", "Blue") }

    go_to "Roof", "Lead"
    send_keys "Olive", :enter
    wait_for { value_of(@jobs.roof, fields["Lead"]) == members(:owner).id }

    edit "Roof", "Site", "example.com/roof"
    wait_for { value_of(@jobs.roof, fields["Site"]) == "https://example.com/roof" }
    edit "Roof", "Email", "sam@example.com"
    edit "Roof", "Phone", "+1 407 555 0100"
    wait_for { value_of(@jobs.roof, fields["Phone"]) == "+1 407 555 0100" }

    go_to "Roof", "Number"
    send_keys :enter
    assert_selector ".grid-problem", text: "Number is set by datum and cannot be changed."
    send_keys :escape

    # Shift+Enter adds a row below; it is named by typing.
    go_to "Roof", "Name"
    send_keys [ :shift, :enter ]
    assert_text "3 rows"
    assert_active "", "Name"
    send_keys "Gate", :enter
    wait_for { @jobs.table.live_rows.ordered.map(&:title) == %w[Roof Gate Fence] }

    # Ctrl+Enter opens the row beside the grid; Escape closes it.
    go_to "Roof", "Name"
    send_keys [ :control, :enter ]
    within(".row-panel") do
      assert_selector "h1 input"
      assert_field "Price", with: "1500.25"
    end
    send_keys :escape
    assert_no_selector ".row-panel"
    assert_active "Roof", "Name"
  end

  test "typing into a cell of every editable field type saves exactly what was typed" do
    fields = add_every_type
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    tags = fields["Tags"].value_type.choices.to_h { [ it["name"], it["id"] ] }
    {
      [ "Name", "Gutter" ] => [ @jobs.name, "Gutter" ],
      [ "Price", "99.95" ] => [ @jobs.price, 99.95 ],
      [ "Status", "Done" ] => [ @jobs.status, @jobs.done ],
      [ "Notes", "Two words" ] => [ fields["Notes"], "Two words" ],
      [ "Count", "1234.5" ] => [ fields["Count"], 1234.5 ],
      [ "Share", "12.5" ] => [ fields["Share"], 12.5 ],
      [ "Due", "11292026" ] => [ fields["Due"], "2026-11-29" ],
      [ "Tags", "Blue" ] => [ fields["Tags"], [ tags["Blue"] ] ],
      [ "Lead", "Vera" ] => [ fields["Lead"], members(:viewer).id ],
      [ "Site", "example.com" ] => [ fields["Site"], "https://example.com" ],
      [ "Email", "sam@example.com" ] => [ fields["Email"], "sam@example.com" ],
      [ "Phone", "4075550100" ] => [ fields["Phone"], "4075550100" ]
    }.each do |(name, typed), (field, saved)|
      title = Page.find(@jobs.fence.id).title
      go_to title, name
      send_keys(*typed.chars)
      assert_selector ".grid-editor"
      name == "Tags" ? send_keys(:enter, :tab) : send_keys(:enter)
      assert_value @jobs.fence, field, saved
      assert_no_selector ".grid-editor"
    end
  end

  test "an attachment is added and removed in its panel" do
    files = add_field(@jobs.table, "Photos", "attachment")
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Photos"
    send_keys :enter
    within(".grid-editor--files") do
      assert_text "No files yet."
      attach_file "Add files", Rails.root.join("public/icon.png"), make_visible: true
      assert_link "icon.png"
    end
    assert_selector cell_selector("Roof", "Photos"), text: "1 file"
    wait_for { value_of(@jobs.roof, files)&.size == 1 }

    within(".grid-editor--files") { click_on "Remove icon.png" }
    within(".grid-editor--files") { assert_text "No files yet." }
    wait_for { value_of(@jobs.roof, files).nil? }
  end

  # Each change says what it adds or takes out, not which files to keep (#234).
  { "in the same panel" => false, "in the panel opened again" => true }.each do |name, again|
    test "a file added while another is being saved keeps both: #{name}" do
      photos = open_files "Roof"
      hold_values
      add_file "one.txt"
      assert_selector ".grid-editor--files", text: "Saving…"
      if again
        within(".grid-editor--files") { click_on "Close" }
        send_keys :enter
      end
      add_file "two.txt"
      release_values
      within(".grid-editor--files") { %w[ one.txt two.txt ].each { assert_link it } }
      assert_equal %w[ one.txt two.txt ], files_of(@jobs.roof, photos)
    end
  end

  test "a file added or removed in its panel leaves what someone else did to the cell meanwhile" do
    photos = open_files "Roof", holding: %w[ oak.txt ash.txt elm.txt ]
    writer = Rows::Write.new(members(:owner))
    ids = @jobs.roof.reload.values[photos.key]

    hold_values
    add_file "yew.txt"
    assert_selector ".grid-editor--files", text: "Saving…"
    assert writer.update(@jobs.roof, { photos.key => ids.drop(1) + [ upload("fir.txt") ] }).ok?
    release_values
    within(".grid-editor--files") do
      assert_link "yew.txt"
      assert_link "fir.txt"
      assert_no_link "oak.txt"
    end
    assert_equal %w[ ash.txt elm.txt fir.txt yew.txt ], files_of(@jobs.roof, photos)

    hold_values
    within(".grid-editor--files") { click_on "Remove ash.txt" }
    assert_selector ".grid-editor--files", text: "Saving…"
    assert writer.update(@jobs.roof, { photos.key => @jobs.roof.reload.values[photos.key] - [ ids.last ] + [ upload("bay.txt") ] }).ok?
    release_values
    within(".grid-editor--files") do
      assert_link "bay.txt"
      assert_no_link "ash.txt"
    end
    assert_equal %w[ bay.txt fir.txt yew.txt ], files_of(@jobs.roof, photos)
  end

  test "the panel shows files only, and changes them beside something in the list that is no file (#281)" do
    photos = open_files "Roof", holding: %w[ oak.txt ash.txt ] do |held|
      @jobs.roof.update_columns(vals: @jobs.roof.reload.values.merge(held => [ 5, *@jobs.roof.values[held] ]).to_json)
    end
    before = @jobs.roof.reload.values[photos.key]
    within(".grid-editor--files") { assert_selector "li", count: 2 }
    add_file "yew.txt"
    within(".grid-editor--files") do
      assert_link "yew.txt"
      click_on "Remove oak.txt"
      assert_no_link "oak.txt"
      click_on "Close"
    end
    assert_equal %w[ ash.txt yew.txt ], files_of(@jobs.roof, photos)
    [ 4, 3 ].each do |entries|
      send_keys [ :control, "z" ]
      wait_for { @jobs.roof.reload.values[photos.key].size == entries }
    end
    assert_equal before, @jobs.roof.reload.values[photos.key]
  end

  test "the grid's roles, names and counts follow the ARIA grid pattern" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 2

    grid = find("[role=grid]")
    assert_equal "Rows of Jobs", grid["aria-label"]
    assert_equal "3", grid["aria-rowcount"] # the header and two rows
    assert_equal "4", grid["aria-colcount"] # three fields and "Add a field"
    assert_equal "true", grid["aria-multiselectable"]
    assert_selector "[role=grid] > [role=rowgroup] > [role=row][aria-rowindex='1'] > [role=columnheader]", count: 4
    assert_columns %w[Name Price Status]
    assert_selector "[role=columnheader][aria-label='Add a field']"
    assert_equal %w[2 3], all("[role=rowgroup] [role=row][data-row]").map { it["aria-rowindex"] }
    assert_selector "[role=row][data-row] > [role=gridcell][aria-colindex]", count: 6
    assert_selector "[role=grid] [tabindex='0']", count: 1
    assert_selector "[role=gridcell][aria-selected=true]", count: 1
    assert_selector "[role=gridcell] button[aria-label='Open Roof']"

    enter_grid
    go_to "Roof", "Status"
    send_keys :enter
    combobox = find(".grid-editor [role=combobox]")
    assert_equal "Status", combobox["aria-label"]
    assert_equal find(".grid-editor [role=listbox]")["id"], combobox["aria-controls"]
    assert combobox["aria-activedescendant"].present?
    send_keys :escape

    send_keys [ :control, :home ], :up
    assert_selector ".grid-head__cell--active[aria-colindex='1']"
    send_keys :enter
    assert_selector "[role=menu][aria-label='Name field'] [role=menuitem]", text: "Rename…"
    send_keys :escape
    assert_no_selector "[role=menu]"
  end

  test "a refused edit puts the old value back and shows the server's sentence" do
    email = add_field(@jobs.table, "Email", "email")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { email.key => "sam@example.com" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid

    # The browser lets anything through an email input's text; the server refuses it.
    edit "Roof", "Email", "not an address"
    assert_selector ".grid-problem[role=alert]", text: "Email must be an email address, like sam@example.com."
    assert_selector cell_selector("Roof", "Email"), text: "sam@example.com"
    assert_value @jobs.roof, email, "sam@example.com"
  end

  test "copying a 2 by 2 selection gives tab-separated text; pasting it writes four cells in one request, reporting a bad one" do
    gate = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate" }).row
    shed = Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Shed" }).row
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Price"
    send_keys [ :shift, :right ], [ :shift, :down ]

    assert_equal "1200.00\tOpen\n450.50\tDone", clipboard_event("copy")
    send_keys [ :shift, :left ]
    assert_text "2 cells selected · sum 1,650.50"

    go_to "Gate", "Price"
    count_requests
    clipboard_event("paste", "1200.00\tOpen\nlots\tDone")
    assert_text "Pasted 3 values. 1 refused: Price is not a number"
    assert_equal 1, page.evaluate_script("window.batchRequests")
    assert_equal [ 1200, @jobs.open ], [ value_of(gate, @jobs.price), value_of(gate, @jobs.status) ]
    assert_equal [ nil, @jobs.done ], [ value_of(shed, @jobs.price), value_of(shed, @jobs.status) ]
    assert_selector cell_selector("Shed", "Price") + ".grid-cell--refused"
  end

  test "an edit in one session appears in another without a reload, and never under a cell being edited" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[data-live=connected]"

    using_session(:owner) do
      sign_in_as members(:owner)
      visit page_path(@jobs.table)
      assert_selector "[data-live=connected]"
      enter_grid
      go_to "Roof", "Price"
      send_keys "999"
      assert_selector ".grid-editor input"
    end

    enter_grid
    edit "Roof", "Status", nil
    send_keys "Done", :enter
    go_to "Roof", "Price"
    edit "Roof", "Price", "75"

    using_session(:owner) do
      assert_selector cell_selector("Roof", "Status"), text: "Done"
      assert_equal "999", find(".grid-editor input").value
      send_keys :escape
      assert_selector cell_selector("Roof", "Price"), text: "$75.00"
    end
  end

  test "a viewer sees the values, scrolls, selects and copies, and has no way to change anything" do
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=grid][aria-readonly=true]"
    assert_no_selector "[role=columnheader][aria-label='Add a field']"
    assert_no_button "Add a row"
    assert_button "Fields" # #102: only for them
    assert_button "Group"
    assert_no_button "Save for everyone"
    assert_button "Filter"
    assert_button "Sort"
    assert_no_selector ".grid-fill-handle", visible: :all
    assert_no_selector ".grid-grip", visible: :all

    enter_grid
    go_to "Roof", "Price"
    send_keys :enter
    assert_no_selector ".grid-editor"
    send_keys [ :shift, :down ]
    assert_equal "1200.00\n450.50", clipboard_event("copy")
    send_keys :delete
    send_keys [ :control, :home ], :up, :enter
    assert_no_selector "[role=menu]"
    assert_value @jobs.roof, @jobs.price, 1200
  end

  test "a view's sort and hidden field, set from the header menu and saved for everyone, survive a reload; another view keeps its own" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    send_keys :up, :right, :right, :enter
    within("[role=menu]") { click_on "Sort descending" }
    assert_selector :grid_header, "Status", sort: "descending"
    assert_titles %w[Fence Roof]
    send_keys :left, :enter
    within("[role=menu]") { click_on "Hide" }
    assert_no_selector :grid_header, "Price"
    assert_empty @jobs.table.default_view.reload.hidden_fields # #102: only for them until saved
    click_on "Save for everyone"
    wait_for { @jobs.table.default_view.reload.hidden_fields == [ @jobs.price.key ] }

    find(".view-tabs__add > summary").click
    click_on "Add a view"
    assert_selector ".view-tabs [aria-current=page]", text: "Grid 2"
    assert_selector :grid_header, "Price"
    assert_titles %w[Roof Fence]

    click_on "All rows"
    assert_selector :grid_header, "Status", sort: "descending"
    assert_no_selector :grid_header, "Price"
    assert_titles %w[Fence Roof]
  end

  test "filter, sort and group from the controls above the grid; groups collapse; the page fits a phone" do
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "80", @jobs.status.key => "Open" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_text "3 rows"

    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Open", from: "Value"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_text "2 rows"
    assert_button "Filter: 1"
    assert_button "Save for everyone"

    click_on "Sort"
    within("[role=dialog][aria-label=Sorts]") do
      click_on "Add a sort"
      select "Price", from: "Field"
      select "Descending", from: "Direction"
      assert_text "Only for you."
    end
    send_keys :escape
    assert_titles %w[Roof Gate]
    assert_empty @jobs.table.default_view.reload.filters
    assert_empty @jobs.table.default_view.reload.sorts

    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_no_button "Save for everyone"

    click_on "Group"
    within("[role=dialog][aria-label=Group]") do
      select "Price", from: "Group by"
      assert_text "Only for you."
    end
    send_keys :escape
    click_on "Save for everyone"
    assert_text "Saved for everyone."
    assert_selector ".grid-row--group[aria-expanded=true]", count: 2
    assert_selector ".grid-row--group", text: /\$1,200.00\s+1 row/
    find(".grid-row--group", text: "$80.00").click
    assert_selector ".grid-row--group[aria-expanded=false]", text: "$80.00"
    assert_titles %w[Roof]

    view = @jobs.table.default_view.reload
    assert_equal [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ], view.filters
    assert_equal({ "field" => @jobs.price.key, "direction" => "asc" }, view.group_by)

    # A phone: the same rows as a list of cards (M14), filtered by the same view.
    viewport(360, 740)
    assert_selector ".row-card", text: "Roof"
    assert_no_selector ".row-card", text: "Fence"
    assert_no_sideways_scroll
  ensure
    viewport(1280, 800)
  end

  test "a header is matched while the grid keeps drawing it anew" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_columns %w[Name Price Status]
    page.execute_script(<<~JS)
      setInterval(() => document.querySelectorAll("[role=columnheader]").forEach(cell => cell.replaceWith(cell.cloneNode(true))), 1)
    JS
    20.times { assert_columns %w[Name Price Status] }
  end

  test "with the pointer: resize and reorder fields, saved to the view for everyone, and drag a row to a new place" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 2
    mouse = page.driver.browser.action

    edge = find(:grid_header, "Price").find(".grid-head__edge")
    mouse.click_and_hold(edge.native).move_by(60, 0).release.perform
    assert_button "Save for everyone"

    status = find(:grid_header, "Status")
    mouse.click_and_hold(status.native).move_by(-150, 0).move_by(-200, 0).release.perform
    assert_columns %w[Name Status Price]
    assert_empty @jobs.table.default_view.reload.field_order # #102: only for them until saved
    click_on "Save for everyone"
    wait_for { @jobs.table.default_view.reload.field_widths[@jobs.price.key] == 240 }
    wait_for { @jobs.table.default_view.reload.field_order.first == @jobs.status.key }

    fence = find("[role=row][data-row='#{@jobs.fence.id}']")
    fence.hover
    mouse.click_and_hold(fence.find(".grid-grip").native).move_by(0, -40).release.perform
    wait_for { @jobs.table.live_rows.ordered.map(&:title) == %w[Fence Roof] }
    assert_titles %w[Fence Roof]
  end

  test "fields from the header: add a choice from the editor, rename, change type after the count, delete" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    enter_grid
    go_to "Roof", "Status"
    send_keys "Waiting"
    assert_selector "[role=option]", text: "Add a choice “Waiting”"
    send_keys :enter
    wait_for { @jobs.status.reload.value_type.choices.map { it["name"] } == %w[Open Done Waiting] }
    wait_for { @jobs.roof.reload.value(@jobs.status) == @jobs.status.value_type.choices.last["id"] }
    assert_selector cell_selector("Roof", "Status"), text: "Waiting"

    send_keys [ :control, :home ], :up, :right, :enter
    within("[role=menu]") { click_on "Rename…" }
    within("[role=dialog]") do
      fill_in "Field name", with: "Cost"
      click_on "Rename"
    end
    assert_selector :grid_header, "Cost"
    cost_cell = cell_selector("Roof", "Cost")
    find(:grid_header, "Cost").click
    within("[role=menu]") { click_on "Change type…" }
    within("[role=dialog]") do
      select "Text", from: "New type"
      assert_text "All 2 values will convert."
      click_on "Change type"
    end
    # The database changes before the grid fetches its new fields. Wait
    # for the unformatted cell before asking for the new header.
    assert_selector cost_cell, exact_text: "1200.00"
    assert_equal "text", @jobs.price.reload.type

    find(:grid_header, "Cost").click
    answer_confirm(with: "Delete field") { within("[role=menu]") { click_on "Delete field…" } }
    # A negative assertion would read the old header for its failure message.
    assert_selector :grid_header, "Status", column: 2
    assert_no_selector :grid_header, "Cost"
    assert_not Field.exists?(@jobs.price.id)
  end

  test "with more than 40 fields only those on screen are drawn, and the rest come as the grid scrolls sideways" do
    60.times { add_field(@jobs.table, "Extra #{it}", "text") }
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 2
    assert_equal "63", find("[role=grid]")["aria-colcount"]
    assert_operator all("[role=columnheader]").size, :<, 20
    assert_operator find("[role=row][data-row='#{@jobs.roof.id}']").all("[role=gridcell]").size, :<, 20
    page.execute_script("document.querySelector('[role=grid]').scrollLeft = 1e6")
    assert_selector :grid_header, "Extra 59", column: 63
    assert_selector :grid_header, "Name", column: 1
    assert_operator all("[role=columnheader]").size, :<, 20
  end

  test "when the table is restricted away from the member, the grid says it is no longer available and stops" do
    jobs = create_jobs_table(parent: pages(:projects))
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    assert_selector "[data-live=connected]"
    assert_selector "[role=row][data-row]", count: 2

    Sharing.new(members(:owner), pages(:projects)).restrict
    assert_text "This table is no longer available to you."
    assert_selector "[data-live=closed]"
    assert_no_selector "[role=row][data-row]"
    Rows::Write.new(members(:owner)).update(jobs.roof, { jobs.price.key => "5" })
    assert_no_selector "[role=row][data-row]"
  end

  teardown { FileUtils.rm_rf(@files) if @files }

  private
    # The panel of a row's files, in a field added for it.
    def open_files(row, holding: [])
      add_field(@jobs.table, "Photos", "attachment").tap do |photos|
        Rows::Write.new(members(:owner)).update(@jobs.roof, { photos.key => holding.map { upload(it) } }) if holding.any?
        yield photos.key if block_given?
        sign_in_as members(:editor)
        visit page_path(@jobs.table)
        enter_grid
        go_to row, "Photos"
        send_keys :enter
        assert_selector ".grid-editor--files"
      end
    end

    def upload(name) = Rack::Test::UploadedFile.new(StringIO.new(name), "text/plain", original_filename: name)

    def add_file(name)
      path = File.join(@files ||= Dir.mktmpdir, name)
      File.write(path, name)
      within(".grid-editor--files") { attach_file "Add files", path, make_visible: true }
    end

    def files_of(row, field) = field.value_type.blobs(row.reload.values[field.key]).map { it.filename.to_s }.sort

    # Saves of a row's values wait, as on a slow connection, until released.
    def hold_values
      page.execute_script(<<~JS)
        const send = window.fetch
        const held = new Promise(resolve => { window.releaseValues = () => { window.fetch = send; resolve() } })
        window.fetch = (address, options) => String(address).endsWith("/values") ? held.then(() => send(address, options)) : send(address, options)
      JS
    end

    def release_values = page.execute_script("window.releaseValues()")

    def add_every_type
      {
        "Notes" => add_field(@jobs.table, "Notes", "long_text"),
        "Count" => add_field(@jobs.table, "Count", "number"),
        "Share" => add_field(@jobs.table, "Share", "percent"),
        "Done" => add_field(@jobs.table, "Done", "checkbox"),
        "Due" => add_field(@jobs.table, "Due", "date"),
        "Tags" => add_field(@jobs.table, "Tags", "multi_select", { choices: %w[Red Green Blue] }),
        "Lead" => add_field(@jobs.table, "Lead", "person"),
        "Site" => add_field(@jobs.table, "Site", "url"),
        "Email" => add_field(@jobs.table, "Email", "email"),
        "Phone" => add_field(@jobs.table, "Phone", "phone"),
        "Number" => add_field(@jobs.table, "Number", "autonumber")
      }
    end

    # Tab from the toolbar into the grid: the keyboard's way in.
    def enter_grid
      assert_selector "[role=row][data-row]", minimum: 1
      start = all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")
      start.send_keys(:tab)
      assert_selector "[role=grid] :focus"
    end

    # find, not all(...).find: it tries again when the header is drawn anew
    # under it (after a retype), where a list read once goes stale.
    def column_of(name)
      find(:grid_header, name)["aria-colindex"]
    end

    def cell_selector(title, field_name)
      row = Page.rows.find_by!(parent: @jobs.table, title: title)
      "[role=row][data-row='#{row.id}'] [aria-colindex='#{column_of(field_name)}']"
    end

    # Moves the active cell with the arrow keys to a row and field.
    def go_to(title, field_name)
      target_line = find("[role=row][data-row='#{Page.rows.find_by!(parent: @jobs.table, title: title).id}']")["aria-rowindex"].to_i
      target_col = column_of(field_name).to_i
      line, col = active_position
      send_keys(*([ line < target_line ? :down : :up ] * (target_line - line).abs))
      send_keys(*([ col < target_col ? :right : :left ] * (target_col - col).abs))
      assert_active title, field_name
    end

    def active_position
      cell = find("[role=grid] .grid-cell--active, [role=grid] .grid-head__cell--active")
      line = cell.find(:xpath, "..")["aria-rowindex"].to_i
      [ line, cell["aria-colindex"].to_i ]
    end

    # Waits for the row too: an added row is counted before it is read and made active.
    def assert_active(title, field_name)
      assert_selector ".grid-cell--active[aria-colindex='#{column_of(field_name)}']"
      active = nil
      settled { (active = active_title) == title }
      assert_equal title, active
    end

    # The title of the active cell's row, read in the browser at one moment.
    def active_title
      page.evaluate_script("document.querySelector('.grid-cell--active')?.parentElement.querySelector('.grid-cell__title')?.textContent.trim() ?? ''")
    end

    # Moves to a row's field, opens its editor, types, and presses Enter.
    def edit(title, field_name, *keys)
      go_to title, field_name
      return if keys == [ nil ]

      send_keys :enter
      assert_selector ".grid-editor"
      find(".grid-editor input, .grid-editor textarea").send_keys([ SELECT_ALL, "a" ], :backspace) unless keys.first.is_a?(Array)
      send_keys(*keys, :enter)
    end

    def value_of(row, field)
      Page.find(row.id).value(field)
    end

    def assert_value(row, field, expected)
      wait_for { value_of(row, field) == expected }
    end

    # The rows' titles top to bottom, read in one go (the grid may redraw
    # them at any moment), waiting until they are as expected.
    def assert_titles(expected)
      titles = -> {
        page.evaluate_script(<<~JS)
          [ ...document.querySelectorAll("[role=row][data-row]") ].filter(row => row.dataset.row)
            .sort((a, b) => Number(a.getAttribute("aria-rowindex")) - Number(b.getAttribute("aria-rowindex")))
            .map(row => row.querySelector(".grid-cell__title")?.textContent)
        JS
      }
      wait_for { titles.() == expected }
      assert_equal expected, titles.()
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end

    # Fires a copy or paste event on the focused cell, as Ctrl+C and Ctrl+V
    # do, and answers the text a copy put on the clipboard.
    def clipboard_event(kind, text = nil)
      page.evaluate_script(<<~JS, kind, text)
        ((kind, text) => {
          const data = new DataTransfer()
          if (text) data.setData("text/plain", text)
          document.activeElement.dispatchEvent(new ClipboardEvent(kind, { clipboardData: data, bubbles: true, cancelable: true }))
          return data.getData("text/plain")
        })(arguments[0], arguments[1])
      JS
    end

    def count_requests
      page.execute_script(<<~JS)
        window.batchRequests = 0
        const original = window.fetch
        window.fetch = (url, options) => {
          if (String(url).endsWith("/cells")) window.batchRequests++
          return original(url, options)
        }
      JS
    end
end
