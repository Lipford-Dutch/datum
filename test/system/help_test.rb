require "application_system_test_case"

# #100: the account menu's Workspace screen (owners) and Help (everyone): the
# docs, the keyboard shortcuts sheet, also on "?", and datum's version.
class HelpTest < ApplicationSystemTestCase
  test "an owner's menu has Workspace and Help; the sheet opens from it or on ?, and Escape closes it" do
    sign_in_as members(:owner)
    open_account_menu
    assert_link "Workspace", href: workspace_path
    assert_link "Docs", href: Datum.docs_url
    assert_text "datum #{Datum::VERSION}"
    click_on "Keyboard shortcuts"

    assert_selector "dialog#help-sheet[open]"
    within("dialog#help-sheet") do
      assert_selector "h2", text: "Keyboard shortcuts"
      assert_selector "h3", text: "Grid: moving around"
      # Cmd on a Mac, Ctrl elsewhere: asked of the page, as the sheet decides.
      assert_selector ".help-sheet__item", text: /#{mac_page? ? "Cmd" : "Ctrl"}\s*\+\s*F\s*Find in this table/
    end
    send_keys :escape
    assert_no_selector "dialog#help-sheet[open]"
    assert_no_selector ".header-menu[open]"
    assert_selector "summary[aria-label='Account menu']:focus" # focus goes back to the menu's button

    send_keys "?"
    assert_selector "dialog#help-sheet[open]"
    send_keys :escape
    assert_no_selector "dialog#help-sheet[open]"
  end

  # #133: a way a Mac does not have (Ctrl+Y for Redo) is hidden there, and
  # stays hidden whatever the sheet's own styles say.
  test "on a Mac the sheet shows Cmd and hides Ctrl+Y; elsewhere it shows Ctrl and both ways to redo" do
    sign_in_as members(:editor)

    reported_platform(:mac)
    visit root_path
    assert mac_page?
    within(open_shortcuts) do
      redo_item = find(".help-sheet__item", text: "Redo")
      assert_equal "Cmd + Shift + Z Redo", redo_item.text.squish
      assert_no_selector ".help-sheet__item", text: /Ctrl/
      assert_selector ".help-sheet__item", text: /Cmd\s*\+\s*F\s*Find in this table/
    end

    reported_platform(:linux)
    visit root_path
    assert_not mac_page?
    within(open_shortcuts) do
      redo_item = find(".help-sheet__item", text: "Redo")
      assert_equal "Ctrl + Shift + Z Ctrl + Y Redo", redo_item.text.squish
      assert_selector ".help-sheet__item", text: /Ctrl\s*\+\s*F\s*Find in this table/
      assert_no_selector ".help-sheet__item", text: /Cmd/
    end
  end

  test "an editor has Help but no Workspace" do
    sign_in_as members(:editor)
    open_account_menu
    assert_no_link "Workspace"
    assert_link "Docs"
    assert_button "Keyboard shortcuts"
  end

  test "? typed in a cell or a text field is typed, not the sheet" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    assert_selector "[role=row][data-row]", minimum: 1
    (all("[data-grid-target=toolbar] button").last || find(".view-tabs__tab[aria-current=page]")).send_keys(:tab)
    assert_selector "[role=grid] :focus"
    send_keys :down, "?"
    assert_selector ".grid-editor"
    assert_equal "?", find(".grid-editor input, .grid-editor textarea").value
    assert_no_selector "dialog#help-sheet[open]"
    send_keys :escape
    assert_no_selector ".grid-editor"

    visit page_path(pages(:handbook))
    find_field("Title").send_keys(:end, "?")
    assert_field "Title", with: "Handbook?"
    assert_no_selector "dialog#help-sheet[open]"
    assert_selector ".save-status", text: "Saved" # so nothing is left to save when the browser is reset (#237)
  end

  test "a workspace setting saves as it changes and says so" do
    sign_in_as members(:owner)
    open_account_menu
    click_on "Workspace"
    assert_selector "h1", text: "Workspace"
    assert_no_button "Save" # the fallback, for a browser without JavaScript

    select "Monday", from: "Weeks in calendars start on"
    assert_selector "[role=status]", text: "Weeks now start on Monday."
    assert_equal 1, Workspace.current.reload.week_start
  end

  private
    def open_shortcuts
      open_account_menu
      click_on "Keyboard shortcuts"
      find("dialog#help-sheet[open]")
    end
end
