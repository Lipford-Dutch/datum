require "application_system_test_case"

# A view's public link (#103) in a browser: made from the view's menu on the
# Share screen, opened signed out as a grid, a board and a calendar, marked
# on its tab, and gone once switched off.
class PublicViewLinksTest < ApplicationSystemTestCase
  setup do
    @jobs = create_jobs_table
    due = add_field(@jobs.table, "Due", "date")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { due.key => Clock.today.iso8601 })
    edit = Views::Edit.new(members(:owner), @jobs.table)
    @grid = @jobs.table.default_view
    @board = edit.create("layout" => "board", "name" => "Stages", "group_by" => { "field" => @jobs.status.key, "direction" => "asc" }).view
    @calendar = edit.create("layout" => "calendar", "name" => "Due dates", "date_field" => due.key).view
  end

  test "an editor shares views from the view's menu; signed out they open as a grid, a board and a calendar; switched off, the address is gone" do
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @grid)
    find("summary", text: "View options").click
    click_on "Share this view…"
    assert_selector "#link-heading", text: "Public links"
    links = [ @grid, @board, @calendar ].map do |view|
      within("#view-link-#{view.id}") do
        assert_text "What a visitor sees" if view == @grid
        assert_text "Anyone with the link can see these rows and fields" if view == @grid
        click_on "Create a public link"
      end
      # Turbo replaces the whole share page. The previous view's label
      # still matches until this view gets its own Public mark.
      assert_selector "#view-link-#{view.id} .view-tabs__mark"
      assert_selector ".link-box__label", text: "The public link to the view #{view.name} is on."
      find(".link-box input").value
    end
    assert_equal 3, links.uniq.size

    visit page_view_path(@jobs.table, @grid)
    assert_selector ".view-tabs__mark", text: "Public", count: 3
    assert_text "This view has a public link. Changing its fields or filter changes what anyone with the link sees."
    sign_out
    assert_selector "h1", text: "Sign in" # the sign-out has landed before the next visit

    visit links[0]
    assert_selector "h1", text: "All rows"
    assert_selector "table.rows-table th[scope=row]", text: "Roof"
    assert_selector ".chip--option", text: "Open"
    click_on "Roof"
    assert_selector "h1", text: "Roof"
    click_on "Back to All rows"
    assert_selector "table.rows-table"

    visit links[1]
    assert_selector ".public-board__column-name", text: "Open"
    assert_selector ".public-board .card", text: "Fence"
    visit links[2]
    assert_selector ".public-calendar__day[data-day='#{Clock.today.iso8601}']", text: "Roof"
    click_on "Next month"
    assert_selector "h2", text: Clock.today.next_month.strftime("%B %Y")

    sign_in_as members(:editor)
    visit page_sharing_path(@jobs.table)
    within("#view-link-#{@grid.id}") { click_on "Switch off" }
    assert_text "The public link to the view All rows is off."
    sign_out
    assert_selector "h1", text: "Sign in" # the sign-out has landed before the next visit
    visit links[0]
    assert_selector "h1", text: "This link is no longer available."
    visit links[1]
    assert_selector ".public-board"
  end

  test "Save for everyone on a view with a public link asks first, in datum's own dialog" do
    Sharing.new(members(:owner), @jobs.table).create_view_link(@grid)
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @grid)
    assert_selector "[data-live=connected]"
    click_on "Row height"
    within("[role=dialog]") { choose "Tall (4 lines)" }
    send_keys :escape

    click_on "Save for everyone"
    within("dialog.dialog--confirm[open]") do
      assert_text "Save for everyone?"
      assert_text "This view has a public link: anyone with it will see this change."
      click_on "Cancel"
    end
    assert_equal "compact", @grid.reload.row_height, "cancelled: nothing saved"
    assert_button "Save for everyone"

    answer_confirm("This view has a public link", with: "Save for everyone") { click_on "Save for everyone" }
    assert_text "Saved for everyone."
    assert_equal "tall", @grid.reload.row_height
  end

  test "hiding a column of a board with a public link asks first, and the server saves only once asked (#129)" do
    Sharing.new(members(:owner), @jobs.table).create_view_link(@board)
    sign_in_as members(:editor)
    visit page_view_path(@jobs.table, @board)
    assert_selector ".board-column", text: "Done"

    find("button[aria-label='Options for the column Done']").click
    within("[role=menu]") { click_on "Hide" }
    within("dialog.dialog--confirm[open]") do
      assert_text "This view has a public link: anyone with it will see this change."
      click_on "Cancel"
    end
    assert_text "The view is not saved: Its public link stays as it was."
    assert_empty @board.reload.hidden_columns

    find("button[aria-label='Options for the column Done']").click
    answer_confirm("This view has a public link", with: "Save for everyone") { within("[role=menu]") { click_on "Hide" } }
    assert_no_selector ".board-column[data-name='Done']"
    assert_equal [ @jobs.status.value_type.choices.find { it["name"] == "Done" }["id"] ], @board.reload.hidden_columns
  end
end
