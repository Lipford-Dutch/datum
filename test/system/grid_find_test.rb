require "application_system_test_case"

# Find in this table (#101): a find, not a filter. Rows stay where they
# are; matches are highlighted, Enter and Shift+Enter step through them with
# a count, and a match is what the cell shows in the fields on screen.
class GridFindTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @notes = add_field(@jobs.table, "Notes", "long_text")
    write = Rows::Write.new(members(:owner))
    @gate = write.create(@jobs.table, { @jobs.name.key => "Gate", @jobs.price.key => "250", @jobs.status.key => "Open",
      @notes.key => "Wooden garden gate" }).row
  end

  test "rows stay; matches are highlighted and Enter and Shift+Enter step through them, wrapping" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 3
    find(cell_selector(@jobs.roof, "Name")).click

    send_keys [ :control, "f" ]
    input = find("input[aria-label='Find in this table']")
    assert_equal input, page.active_element
    input.send_keys("open")
    assert_selector ".grid-find__count", text: "2 matches"
    assert_selector "[role=row][data-row]", count: 3
    assert_text "3 rows"
    assert_selector ".grid-cell--match", count: 2
    assert_selector "#{cell_selector(@jobs.roof, "Status")}.grid-cell--match"
    assert_selector "#{cell_selector(@gate, "Status")}.grid-cell--match"

    input.send_keys(:enter)
    assert_selector ".grid-find__count", text: "1 of 2"
    assert_selector "#{cell_selector(@jobs.roof, "Status")}.grid-cell--active.grid-cell--match-current"
    assert_equal input, page.active_element
    input.send_keys(:enter)
    assert_selector ".grid-find__count", text: "2 of 2"
    assert_selector "#{cell_selector(@gate, "Status")}.grid-cell--active.grid-cell--match-current"
    assert_selector ".grid-cell--match-current", count: 1
    input.send_keys(:enter)
    assert_selector ".grid-find__count", text: "1 of 2"
    input.send_keys([ :shift, :enter ])
    assert_selector ".grid-find__count", text: "2 of 2"
    input.send_keys([ :shift, :enter ])
    assert_selector ".grid-find__count", text: "1 of 2"
    input.send_keys(:enter)

    # Escape closes Find and its highlights; the active cell stays on the last match.
    input.send_keys(:escape)
    assert_no_selector "input[aria-label='Find in this table']"
    assert_no_selector ".grid-cell--match"
    assert_selector "#{cell_selector(@gate, "Status")}.grid-cell--active"
    assert_equal find(cell_selector(@gate, "Status")), page.active_element

    # Ctrl+F opens it again with its text selected.
    send_keys [ :control, "f" ]
    input = find("input[aria-label='Find in this table']")
    assert_equal [ "open", 0, 4 ], page.evaluate_script("[ document.activeElement.value, document.activeElement.selectionStart, document.activeElement.selectionEnd ]")
  end

  test "a match is what the cell shows, in the fields on screen; none says No matches and the rows stay" do
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "hidden_fields" => [ @notes.key ])
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 3

    click_on "Find"
    input = find("input[aria-label='Find in this table']")
    input.send_keys("$1,200")
    assert_selector ".grid-find__count", text: "1 match"
    assert_selector "#{cell_selector(@jobs.roof, "Price")}.grid-cell--match"

    input.send_keys([ SELECT_ALL, "a" ], "garden")
    assert_selector ".grid-find__count", text: "No matches"
    assert_selector "[role=row][data-row]", count: 3
    assert_no_text "No rows match"
    assert_no_selector ".grid-cell--match"
  end

  test "stepping to a match far down loads its rows and scrolls to it" do
    owner = members(:owner)
    now = Time.current
    rows = 450.times.map do |i|
      title = i == 430 ? "Needle in a haystack" : "Row #{i}"
      { parent_id: @jobs.table.id, kind: "row", title: title, position: 100 + i, vals: JSON.generate(@jobs.name.key => title),
        created_by_id: owner.id, created_at: now, updated_at: now }
    end
    Page.insert_all(rows)
    needle = Page.rows.find_by!(parent: @jobs.table, title: "Needle in a haystack")
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", minimum: 3

    click_on "Find"
    input = find("input[aria-label='Find in this table']")
    input.send_keys("needle")
    assert_selector ".grid-find__count", text: "1 match"
    input.send_keys(:enter)
    assert_selector ".grid-find__count", text: "1 of 1"
    assert_selector "[role=row][data-row='#{needle.id}'] .grid-cell--active.grid-cell--match-current", text: "Needle in a haystack"
    assert_text "453 rows"
  end

  test "a match in a collapsed group opens the group when stepped to" do
    Views::Edit.new(members(:owner), @jobs.table).update(@jobs.table.default_view, "group_by" => { "field" => @jobs.status.key, "direction" => "asc" })
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    find(".grid-group__name", text: "Open").click
    assert_no_selector "[role=row][data-row='#{@gate.id}']"

    click_on "Find"
    input = find("input[aria-label='Find in this table']")
    input.send_keys("wooden")
    assert_selector ".grid-find__count", text: "1 match"
    input.send_keys(:enter)
    assert_selector "[role=row][data-row='#{@gate.id}'] .grid-cell--active.grid-cell--match-current", text: "Wooden garden gate"
    assert_selector ".grid-find__count", text: "1 of 1"
  end

  test "edits while Find is open refresh the matches and keep the editor" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    click_on "Find"
    input = find("input[aria-label='Find in this table']")
    input.send_keys("gate")
    assert_selector ".grid-find__count", text: "2 matches"

    find(cell_selector(@jobs.fence, "Notes")).double_click
    editor = find(".grid-editor textarea")
    editor.send_keys("A gate in the fence")
    # Someone else's change arrives while the editor is open.
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @jobs.name.key => "Roof by the gate" })
    assert_selector ".grid-find__count", text: "3 matches"
    assert_equal editor, page.active_element
    editor.send_keys(:enter)
    assert_selector ".grid-find__count", text: "4 matches"
    assert_selector "#{cell_selector(@jobs.fence, "Notes")}.grid-cell--match"
    assert_selector "[role=row][data-row]", count: 3
  end

  test "the row panel's Previous and Next follow the view, not the matches" do
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    click_on "Find"
    find("input[aria-label='Find in this table']").send_keys("gate")
    assert_selector ".grid-find__count", text: "2 matches"
    # Pointed at, as a person with a mouse would: the open button shows on
    # the hovered row (on a Mac, hover: hover), or always (Linux, hover: none).
    find("[role=row][data-row='#{@gate.id}']").hover
    find("[role=row][data-row='#{@gate.id}'] [data-open]").click
    assert_selector ".row-panel__pos", text: "3 of 3"
    find("button[aria-label='Previous row']").click
    assert_selector ".row-panel__pos", text: "2 of 3"
    assert_selector ".row-panel__body", text: "Fence"
  end

  private
    def column_of(name)
      find("[role=columnheader][aria-colindex]", exact_text: name)["aria-colindex"]
    end

    def cell_selector(row, field_name)
      "[role=row][data-row='#{row.id}'] [role=gridcell][aria-colindex='#{column_of(field_name)}']"
    end
end
