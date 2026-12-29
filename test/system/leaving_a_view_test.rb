require "application_system_test_case"

# A grid, a list, a board or a calendar the member has left does nothing
# more: Turbo keeps the window, so a timer or listener left behind would go
# on asking the server for a page nobody is looking at.
class LeavingAViewTest < ApplicationSystemTestCase
  PHONE = [ 390, 844 ].freeze

  setup do
    @jobs = create_jobs_table
    sign_in_as members(:editor)
  end

  test "a grid left while its background task runs stops asking after it" do
    task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:editor), items: [ @jobs.roof.id ], total: 1, options: { "keys" => [] }, state: "running")
    open_view page_path(@jobs.table), ".grid-row[data-row]"
    page.execute_script(<<~JS, task.id)
      window.Stimulus.controllers.find(c => c.identifier === "grid").grid.watchTask({ id: arguments[0], kind: "clear", state: "running", done: 0, total: 1 })
    JS
    settled { asked("/tasks/") > 1 }
    assert_operator asked("/tasks/"), :>, 1, "the open grid asks where the task is"
    leave
    assert_nothing_asked
  end

  test "a grid, and a phone's list, left while their rows cannot be read stop trying" do
    [ ApplicationSystemTestCase::DESKTOP, PHONE ].each do |size|
      viewport(*size)
      open_view page_path(@jobs.table), size == PHONE ? ".row-card" : ".grid-row[data-row]"
      page.execute_script(<<~JS)
        window.failRows = true
        window.Stimulus.controllers.find(c => c.identifier === "grid").grid.reload()
      JS
      assert_text "Could not load these rows. Trying again…"
      settled { asked("/rows.json") > 1 }
      leave
      assert_nothing_asked
    end
  end

  test "a calendar left behind does not load when the window crosses a phone's width" do
    due = add_field(@jobs.table, "Due", "date")
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "date_field" => due.key).view
    open_view page_view_path(@jobs.table, calendar), ".calendar-grid"
    leave
    viewport(*PHONE)
    assert_nothing_asked
  end

  test "on a phone, the export link exports the list as this member has it" do
    path = page_view_export_path(@jobs.table, @jobs.table.default_view)
    visit page_path(@jobs.table)
    click_on "Filter"
    within("[role=dialog][aria-label=Filters]") do
      click_on "Add a filter"
      select "Status", from: "Field"
      select "is", from: "Operator"
      select "Done", from: "Value"
      assert_text "Only for you."
    end
    viewport(*PHONE)
    visit page_path(@jobs.table)
    assert_selector ".row-card", count: 1
    assert_includes export_link, "filters"
    click_on "Reset"
    assert_selector ".row-card", minimum: 2
    assert_equal path, export_link
  end

  private
    def export_link = URI(find_link("Export this view to CSV")[:href]).request_uri

    # Opens a view, recording what the page asks for from then on, its waits
    # of a second and more cut short.
    def open_view(path, ready)
      visit path
      assert_selector ready
      page.execute_script(<<~JS)
        const wait = window.setTimeout, ask = window.fetch
        window.asked = []
        window.failRows = false
        window.setTimeout = (action, delay, ...rest) => wait(action, delay >= 1000 ? 100 : delay, ...rest)
        window.fetch = (input, options) => {
          const url = String(input.url || input)
          window.asked.push(url)
          return window.failRows && url.includes("/rows.json") ? Promise.reject(new TypeError("offline")) : ask(input, options)
        }
      JS
    end

    def asked(part) = page.evaluate_script("window.asked.filter(url => url.includes(#{part.to_json})).length")

    def leave
      page.execute_script("window.Turbo.visit(arguments[0])", page_path(pages(:handbook)))
      assert_selector ".body-head"
      assert_no_selector "[data-controller~=grid], [data-controller~=calendar]"
      page.execute_script("window.asked = []")
    end

    # Longer than several of the shortened waits.
    def assert_nothing_asked
      sleep 1
      assert_empty page.evaluate_script("window.asked").grep(%r{/pages/#{@jobs.table.id}/}), "asked for after leaving"
    end
end
