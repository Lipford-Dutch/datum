require "application_system_test_case"

class TablesTest < ApplicationSystemTestCase
  test "the focus a member moves while the sidebar follows a change stays where they put it (#216)" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)
    assert_selector "[data-live=connected]"
    find(".grid-cell", text: "Roof", match: :first).click

    # News for the sidebar arrives with the title in use, and the member goes
    # back to the cell before the next frame.
    page.execute_script(<<~JS)
      const cell = document.activeElement
      document.querySelector(".page-title__input").focus()
      window.Turbo.renderStreamMessage(`<turbo-stream action="reload_branch" target="none"></turbo-stream>`)
      cell.focus()
      requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => { window.done = true }, 0)))
    JS
    settled { page.evaluate_script("window.done === true") }
    send_keys "Gate", :enter
    settled { jobs.roof.reload.title == "Gate" }
    assert_equal "Gate", jobs.roof.reload.title
    assert_equal "Jobs", find(".page-title__input").value
  end

  test "a field a stream message replaces keeps the focus, unless the member has moved on" do
    table = create_jobs_table.table
    sign_in_as members(:editor)
    visit page_path(table)
    assert_selector "[data-live=connected]"
    replace = lambda do |after|
      page.evaluate_async_script(<<~JS)
        const done = arguments[0]
        document.querySelector("#replaced")?.remove()
        document.querySelector("main").insertAdjacentHTML("beforeend", `<input id="replaced">`)
        document.querySelector("#replaced").focus()
        window.Turbo.renderStreamMessage(`<turbo-stream action="replace" target="replaced"><template><input id="replaced" class="new"></template></turbo-stream>`)
        #{after}
        requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => done([ document.activeElement.id, document.activeElement.className ]), 0)))
      JS
    end
    assert_equal [ "replaced", "new" ], replace.call("")
    assert_equal "page_title", replace.call(%(document.querySelector(".page-title__input").focus())).first
  end

  test "an editor makes a table from the sidebar, adds a field and a row in the grid, and fills the row in beside it" do
    sign_in_as members(:editor)
    click_on "Add a table"
    fill_in "Title", with: "Jobs"
    assert_selector ".save-status", text: "Saved"

    find("[role=columnheader][aria-label='Add a field']").click
    within("[role=dialog][aria-label='Add a field']") do
      fill_in "Name", with: "Price"
      select "Currency", from: "Type"
      click_on "Add field"
    end
    assert_selector :grid_header, "Price"

    click_on "Add a row"
    find(".grid-editor input").send_keys("Roof", :tab)
    assert_no_selector ".grid-editor"
    send_keys "1200", :enter
    assert_selector "[role=gridcell]", text: "$1,200.00"

    find("[role=row]", text: "Roof").hover
    click_on "Open Roof"
    within(".row-panel") do
      assert_field "Price", with: "1200.00"
      fill_in "Price", with: "1300\t"
      assert_selector ".save-status", text: /\ASaved\z/
    end
    assert_selector "[role=gridcell]", text: "$1,300.00"
    assert_no_sideways_scroll
  end

  test "closing the Add view menu with Escape also collapses nested layout details" do
    jobs = create_jobs_table
    sign_in_as members(:editor)
    visit page_path(jobs.table)

    find("summary", text: "Add view").click
    find("summary", text: "Add a board").click
    assert_selector "details[open] > summary", text: "Add a board"

    send_keys :escape
    assert_no_selector "details[open] > summary", text: "Add view"
    assert_no_selector "details[open] > summary", text: "Add a board", visible: :all
  end
end
