require "application_system_test_case"

# Multi-row bulk actions (edit + move to trash + undo) and column summary
# totals (grid footer + group footers + viewer read-only) in a real browser.
class GridBulkAndSummariesTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    @paid = add_field(@jobs.table, "Paid", "checkbox")
    writer = Rows::Write.new(members(:owner))
    writer.update(@jobs.roof, { @paid.key => true })
    @shed = writer.create(@jobs.table, { @jobs.name.key => "Shed", @jobs.price.key => 349.5, @jobs.status.key => @jobs.open }).row
  end

  test "editor selects multiple rows, bulk edits a field, and bulk trashes with undo" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 3
    assert_no_selector ".grid-bulk"

    # Select 2 rows (Roof and Fence) via Shift+Down.
    find(cell_selector("Roof", "Name")).click
    send_keys [ :shift, :down ]

    assert_selector ".grid-bulk", text: "2 rows selected"

    # Right-click menu also offers plural bulk actions instead of singular "Delete row".
    find(cell_selector("Roof", "Name")).right_click
    assert_selector "[role=menuitem]", text: "Edit 2 rows…"
    assert_selector "[role=menuitem]", text: "Move 2 rows to trash"
    assert_no_selector "[role=menuitem]", text: "Delete row"
    send_keys :escape

    # Bulk edit Status to Done across the 2 selected rows.
    within(".grid-bulk") { click_on "Edit field…" }
    within("[role=dialog][aria-label='Edit 2 rows']") do
      select "Status", from: "Field"
      select "Done", from: "Value"
      click_on "Apply to 2 rows"
    end
    assert_text "Updated 1 row." # Fence was already Done
    assert_equal @jobs.done, @jobs.roof.reload.values[@jobs.status.key]
    assert_equal @jobs.done, @jobs.fence.reload.values[@jobs.status.key]
    assert_equal @jobs.open, @shed.reload.values[@jobs.status.key]

    # Bulk move to trash with confirmation + 1-click Undo.
    within(".grid-bulk") { click_on "Move to trash" }
    within("dialog") { click_on "Move to trash" }
    assert_text "2 rows are in the trash."
    assert_selector "[role=row][data-row]", count: 1
    assert @jobs.roof.reload.trashed?
    assert @jobs.fence.reload.trashed?

    # Undo restores both rows.
    assert_presses_work
    within(".toast") { click_on "Undo" }
    assert_text "2 rows are restored."
    assert_selector "[role=row][data-row]", count: 3
    assert_not @jobs.roof.reload.trashed?
    assert_not @jobs.fence.reload.trashed?
  end

  test "grid summary footer shows formatted totals, updates on edit/filter, persists choice, and shows group footers" do
    sign_in_as members(:editor)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 3

    # Default summaries: Count 3 on Name, Sum $2,000.00 on Price.
    assert_selector ".grid-summary [data-summary-field='#{@jobs.name.key}']", text: /Count\s*3/
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Sum\s*\$2,000\.00/

    # Switch Price summary to Average and Paid to % Checked, persisted on view.
    find(".grid-summary [data-summary-field='#{@jobs.price.key}']").click
    find("[role=menuitem]", text: "Average").click
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Avg\s*\$666\.67/

    find(".grid-summary [data-summary-field='#{@paid.key}']").click
    find("[role=menuitem]", text: "% Checked").click
    assert_selector ".grid-summary [data-summary-field='#{@paid.key}']", text: /Checked\s*33\.3%/

    # Reload page: choices persist on the view.
    visit page_path(@jobs.table)
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Avg\s*\$666\.67/
    assert_selector ".grid-summary [data-summary-field='#{@paid.key}']", text: /Checked\s*33\.3%/

    # Switch Price back to Sum and group by Status -> group footers appear with per-group sums.
    find(".grid-summary [data-summary-field='#{@jobs.price.key}']").click
    find("[role=menuitem]", text: "Sum").click
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Sum\s*\$2,000\.00/

    click_on "Group"
    within("[role=dialog][aria-label=Group]") do
      select "Status", from: "Group by"
      assert_text "Only for you."
    end
    send_keys :escape

    assert_selector ".grid-row--group-summary", count: 2
    assert_selector ".grid-row--group-summary [data-summary-field='#{@jobs.price.key}']", text: /Sum\s*\$1,549\.50/
    assert_selector ".grid-row--group-summary [data-summary-field='#{@jobs.price.key}']", text: /Sum\s*\$450\.50/
  end

  test "viewer sees read-only summary totals and never sees bulk action controls" do
    sign_in_as members(:viewer)
    visit page_path(@jobs.table)
    assert_selector "[role=row][data-row]", count: 3

    # Viewer sees totals read-only (div, not interactive button).
    assert_selector ".grid-summary [data-summary-field='#{@jobs.price.key}']", text: /Sum\s*\$2,000\.00/
    assert_no_selector ".grid-summary button[data-summary-field]"

    # Selecting multiple rows never reveals a bulk action bar for a viewer.
    find(cell_selector("Roof", "Name")).click
    send_keys [ :shift, :down ]
    assert_no_selector ".grid-bulk"
  end

  private
    def cell_selector(title, field_name)
      col = find(:grid_header, field_name)["aria-colindex"]
      row = find("[role=row][data-row]", text: title)["data-row"]
      "[role=row][data-row='#{row}'] [role=gridcell][aria-colindex='#{col}']"
    end
end
