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

  test "the fields' answer to a list that a wider window replaced does not change the grid's export link" do
    viewport(*PHONE)
    open_view page_path(@jobs.table), ".row-card"
    hold "/views/"
    page.execute_script("#{controller("grid")}.grid.reloadShape()")
    settled { held == 1 }
    viewport(*ApplicationSystemTestCase::DESKTOP)
    assert_selector ".grid-row[data-row]"
    page.execute_script("#{controller("grid")}.grid.applyPrivate({ filters: [ { field: arguments[0], op: 'is', value: 'Done' } ] })", @jobs.status.key)
    assert_text "1 row"
    assert_includes export_link, "filters"
    release
    assert_includes export_link, "filters"
  end

  test "a board left between two pages of a column asks for no more pages, of that column or the next" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 320.times.map { { @jobs.name.key => "Job #{it}", @jobs.status.key => it.even? ? "Open" : "Done" } })
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    open_view page_view_path(@jobs.table, board), ".board-column .card"
    loaded = page.evaluate_async_script(<<~JS)
      const done = arguments[0], board = #{controller("board")}.layout, long = board.columns.filter(column => column.count > 100);
      (async () => {
        for (const column of long) while (column.rows.length < 150 && await board.loadMore(column)) {}
        done(long.map(column => column.rows.length))
      })()
    JS
    assert_equal [ 150, 150 ], loaded
    hold "offset=50"
    page.execute_script("#{controller("board")}.layout.load()")
    settled { held == 1 }
    assert_equal 1, held
    leave
    release
    assert_nothing_asked
  end

  test "a filter by linked rows asks for no rows to pick from once its view is left" do
    clients = create_jobs_table(members(:owner), title: "Clients")
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    view = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "grid", "name" => "Roof's", "filters" => [ { "field" => client.key, "op" => "has_any_of", "value" => [ clients.roof.id ] } ]).view
    open_view page_view_path(@jobs.table, view), ".grid-viewport"
    hold "link_rows.json?ids="
    click_on "Filter"
    settled { held == 1 }
    assert_equal 1, held
    leave
    release
    assert_nothing_asked
  end

  test "a view that was left reads nothing, even for the first time" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    { page_path(@jobs.table) => [ ".grid-row[data-row]", "#{controller("grid")}.grid" ],
      page_view_path(@jobs.table, board) => [ ".board-column .card", "#{controller("board")}.layout" ] }.each do |path, (ready, view)|
      open_view path, ready
      page.execute_script("window.leftView = #{view}")
      leave
      page.execute_script("window.leftView.read(arguments[0])", "#{page_path(@jobs.table)}/rows.json")
      assert_nothing_asked
    end
  end

  test "what a field's menu read opens nothing on the page the member went to" do
    menu = { "deleteField(field)" => "Delete Price", "editFieldPanel(field, grid.viewport)" => "Edit Price", "formulaPanel(field, grid.viewport)" => "Formula of Price" }
    open_it = ->(call) { page.execute_script("const grid = #{controller("grid")}.grid, field = grid.fields.find(field => field.name === 'Price'); grid.#{call}") }
    menu.each do |call, title|
      open_view page_path(@jobs.table), ".grid-row[data-row]"
      hold "/edit.json"
      open_it.(call)
      settled { held == 1 }
      assert_equal 1, held, call
      leave
      release
      assert_no_selector "[role=dialog], dialog[open]", text: title
      assert_no_text title
    end

    open_view page_path(@jobs.table), ".grid-row[data-row]" # and a read given up while the workspace is busy
    page.execute_script("window.busy = '/edit.json'; window.waits = []")
    open_it.("deleteField(field)")
    settled { page.evaluate_script("window.waits.length") == 1 }
    leave
    page.execute_script("window.waits.splice(0).forEach(action => action())")
    sleep 0.5
    assert_no_selector "dialog[open]"
    assert_nothing_asked
  end

  test "a view left while a busy workspace is waited for does not ask again" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    { page_path(@jobs.table) => [ ".grid-row[data-row]", "/rows.json", "#{controller("grid")}.grid.reload()" ],
      page_view_path(@jobs.table, board) => [ ".board-column .card", "/board.json", "#{controller("board")}.layout.load()" ] }.each do |path, (ready, part, read)|
      open_view path, ready
      page.execute_script("window.busy = arguments[0]; window.waits = []; #{read}", part)
      settled { page.evaluate_script("window.waits.length") == 1 }
      assert_equal 1, page.evaluate_script("window.waits.length"), "#{part} waits to ask again"
      leave
      page.execute_script("window.waits.splice(0).forEach(action => action())")
      assert_nothing_asked
      page.execute_script("window.busy = null; window.waits = null")
    end
  end

  test "a save refused after the member left asks nothing on the page they went to" do
    board = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "board", "name" => "By status").view
    grid = @jobs.table.default_view
    [ [ grid, ApplicationSystemTestCase::DESKTOP, ".grid-row[data-row]", "#{controller("grid")}.grid" ],
      [ grid, PHONE, ".row-card", "#{controller("grid")}.grid" ],
      [ board, ApplicationSystemTestCase::DESKTOP, ".board-column .card", "#{controller("board")}.layout", 2 ] ].each do |view, size, ready, open, held_back = 1|
      viewport(*size)
      open_view page_view_path(@jobs.table, view), ready
      Sharing.new(members(:owner), @jobs.table).create_view_link(view) # while it is open, so only the server knows
      hold "/views/#{view.id}"
      page.execute_script("#{open}.applyPrivate({ sorts: [ { field: arguments[0], direction: 'desc' } ] }); #{open}.savePrivate()", @jobs.price.key)
      settled { held == held_back } # the save, and the board's cards in their new order
      assert_equal held_back, held
      leave
      release
      assert_no_selector "dialog[open]"
      assert_empty view.reload.sorts
      Share.where(view: view).destroy_all
    end
  end

  test "a filter the server no longer takes leaves the export link too, on a wide window and a phone" do
    path = page_view_export_path(@jobs.table, @jobs.table.default_view)
    [ ApplicationSystemTestCase::DESKTOP, PHONE ].each do |size|
      viewport(*size)
      notes = add_field(@jobs.table, "Notes #{size.first}", "text")
      visit page_path(@jobs.table)
      assert_selector ".row-card, .grid-row[data-row]", minimum: 2
      page.execute_script("#{controller("grid")}.grid.applyPrivate({ filters: [ { field: arguments[0], op: 'contains', value: 'x' } ] })", notes.key)
      assert_includes export_link, "filters"
      leave_table
      Fields::Shape.new(members(:owner), @jobs.table).retype(notes, type: "number")
      visit page_path(@jobs.table)
      assert_selector ".row-card, .grid-row[data-row]", minimum: 2
      assert_text "were reset."
      assert_equal path, export_link
    end
  end

  test "a filter refused while a calendar is open leaves the export link, on a wide window and a phone" do
    due = add_field(@jobs.table, "Due", "date")
    calendar = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "calendar", "date_field" => due.key).view
    [ ApplicationSystemTestCase::DESKTOP, PHONE ].each do |size|
      viewport(*size)
      notes = add_field(@jobs.table, "Notes #{size.first}", "text")
      visit page_view_path(@jobs.table, calendar)
      assert_selector "[data-reads]"
      page.execute_script("#{controller("calendar")}.layout.applyPrivate({ filters: [ { field: arguments[0], op: 'contains', value: 'x' } ] })", notes.key)
      assert_includes export_link, "contains"
      hold_live "calendar", "layout"
      Fields::Shape.new(members(:owner), @jobs.table).retype(notes, type: "number")
      find("[data-calendar-target=next]").click
      assert_text "Private filters and sorts were reset."
      assert_equal page_view_export_path(@jobs.table, calendar), export_link
      release_live "calendar", "layout"
      assert_text "Private filters and sorts were reset."
      assert_equal 200, page.evaluate_async_script("fetch(arguments[0]).then(answer => arguments[1](answer.status))", export_link)
    end
  end

  test "a filter that no longer fits a changed field is reset with a word, on a board, a calendar and a phone's list" do
    due = add_field(@jobs.table, "Due", "date")
    views = Views::Edit.new(members(:owner), @jobs.table)
    board = views.create("layout" => "board", "name" => "By status").view
    calendar = views.create("layout" => "calendar", "name" => "By day", "date_field" => due.key).view
    [ [ board, "board", "layout", ApplicationSystemTestCase::DESKTOP, "[data-reads]" ],
      [ calendar, "calendar", "layout", ApplicationSystemTestCase::DESKTOP, "[data-reads]" ],
      [ calendar, "calendar", "layout", PHONE, "[data-reads]" ],
      [ @jobs.table.default_view, "grid", "grid", PHONE, ".row-card" ] ].each.with_index do |(view, name, held_in, size, ready), index|
      viewport(*size)
      notes = add_field(@jobs.table, "Notes #{index}", "text")
      visit page_view_path(@jobs.table, view)
      assert_selector ready
      assert_no_text "were reset."
      page.execute_script("#{controller(name)}.#{held_in}.applyPrivate({ filters: [ { field: arguments[0], op: 'contains', value: 'x' } ] })", notes.key)
      assert_includes export_link, "contains"
      assert_no_text "Roof" # the filtered rows are here, so the change of field is the only news left
      Fields::Shape.new(members(:owner), @jobs.table).retype(notes, type: "number")
      assert_text "Some of your own changes to this view no longer fit its fields and were reset."
      assert_equal page_view_export_path(@jobs.table, view), export_link
    end
  end

  test "saving a view with changes of your own in it does not say that any were reset" do
    due = add_field(@jobs.table, "Due", "date")
    views = Views::Edit.new(members(:owner), @jobs.table)
    board = views.create("layout" => "board", "name" => "By status").view
    calendar = views.create("layout" => "calendar", "name" => "By day", "date_field" => due.key).view
    [ [ board, "#{controller("board")}.layout", ApplicationSystemTestCase::DESKTOP, "[data-reads]" ],
      [ calendar, "#{controller("calendar")}.layout", ApplicationSystemTestCase::DESKTOP, "[data-reads]" ],
      [ @jobs.table.default_view, "#{controller("grid")}.grid", PHONE, ".row-card" ] ].each do |view, open, size, ready|
      viewport(*size)
      visit page_view_path(@jobs.table, view)
      assert_selector ready
      page.execute_script(<<~JS, @jobs.price.key)
        const open = #{open}, say = open.say
        window.sentences = []
        open.say = function (text, ...rest) { window.sentences.push(text); return say.call(this, text, ...rest) }
        open.applyPrivate({ filters: [ { field: arguments[0], op: ">", value: 500 } ], sorts: [ { field: arguments[0], direction: "desc" } ] })
      JS
      assert_includes export_link, "filters"
      if view != @jobs.table.default_view # a phone's list has no settings to save but these
        saved = page.evaluate_async_script("#{open}.saveView({ card_fields: [ arguments[0] ] }).then(answer => arguments[1](answer.ok))", @jobs.status.key)
        assert saved, "the card fields were not saved"
        assert_equal [ @jobs.status.key ], view.reload.card_fields
        assert_includes export_link, "filters", "the member's own filter stays"
      end
      page.execute_script("#{open}.savePrivate()")
      assert_text "Saved for everyone."
      assert_equal 1, view.reload.filters.size
      assert_equal page_view_export_path(@jobs.table, view), export_link
      assert_equal [ "Saving for everyone…", "Saved for everyone." ], page.evaluate_script("window.sentences")
    end
  end

  test "a field's panel, the formula editor and the link editor left while the workspace is busy do not ask again" do
    clients = create_jobs_table(members(:owner), title: "Clients")
    client = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    add_field(@jobs.table, "Total", "formula", { "formula" => "{Price} * 2" })
    grid = "const grid = #{controller("grid")}.grid, field = name => grid.fields.find(field => field.name === name);"
    type = ->(name) { page.execute_script("#{grid} grid.addFieldPanel(grid.viewport)"); within("[role=dialog]") { select name, from: "Type" } }
    [ [ page_path(@jobs.table), ".grid-row[data-row]", "/fields/new.json", -> { type.("Link") } ],
      [ page_path(@jobs.table), ".grid-row[data-row]", "/formula.json", -> { type.("Formula") } ],
      [ page_path(@jobs.table), ".grid-row[data-row]", "/formula.json", -> { page.execute_script("#{grid} grid.formulaPanel(field('Total'), grid.viewport)") } ],
      [ page_path(@jobs.table), ".grid-row[data-row]", "/link_rows.json",
        -> { page.execute_script("#{grid} grid.moveTo(0, grid.columns.list.findIndex(column => column.field.name === 'Client')); grid.startEdit()") } ],
      [ page_path(@jobs.roof), ".link-field__choose", "/link_rows.json", -> { find(".link-field__choose").click } ],
      [ page_path(@jobs.table), ".grid-row[data-row]", "/formula.json", # the field list's own form, closed below the grid
        -> { page.execute_script("document.querySelector('[data-controller=formula-editor] textarea').dispatchEvent(new Event('input'))") } ]
    ].each do |path, ready, part, open|
      open_view path, ready
      page.execute_script("window.busy = arguments[0]; window.waits = []", part)
      open.call
      settled { page.evaluate_script("window.waits.length") == 1 }
      assert_equal 1, page.evaluate_script("window.waits.length"), "#{path}: #{part} waits to ask again"
      leave
      page.execute_script("window.waits.splice(0).forEach(action => action())")
      sleep 0.3
      assert_empty page.evaluate_script("window.asked").grep(/#{Regexp.escape(part)}/), "#{path}: #{part} asked again after leaving"
    end
  end

  private
    # What the table's stream says waits, and is then heard, with what it reads.
    def hold_live(name, held_in)
      page.execute_script("const open = #{controller(name)}.#{held_in}; window.said = []; open.heard = signal => window.said.push(signal)")
    end

    def release_live(name, held_in)
      settled { page.evaluate_script("window.said.some(signal => signal.event === 'fields')") }
      assert page.evaluate_async_script(<<~JS), "the field's change was not heard"
        const open = #{controller(name)}.#{held_in}, heard = window.said.some(signal => signal.event === "fields")
        delete open.heard
        open.reloadShape().then(() => arguments[0](heard))
      JS
    end

    def controller(name) = "window.Stimulus.controllers.find(c => c.identifier === '#{name}')"

    # Answers whose URL holds part wait until release.
    def hold(part) = page.execute_script("window.holding = arguments[0]; window.held = []", part)
    def held = page.evaluate_script("window.held.length")

    def release
      page.execute_script("window.holding = null; window.held.splice(0).forEach(go => go())")
      sleep 0.5 # the answer, and what it would set off
    end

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
        window.busy = window.holding = window.waits = null
        window.setTimeout = (action, delay, ...rest) => window.waits && delay >= 1000 ? window.waits.push(action) : wait(action, delay >= 1000 ? 100 : delay, ...rest)
        window.fetch = (input, options) => {
          const url = String(input.url || input)
          window.asked.push(url)
          if (window.busy && url.includes(window.busy)) return Promise.resolve(new Response("{}", { status: 503 }))
          if (window.holding && url.includes(window.holding)) return ask(input, options).then(answer => new Promise(go => window.held.push(() => go(answer))))
          return window.failRows && url.includes("/rows.json") ? Promise.reject(new TypeError("offline")) : ask(input, options)
        }
      JS
    end

    def asked(part) = page.evaluate_script("window.asked.filter(url => url.includes(#{part.to_json})).length")

    def leave
      page.execute_script("window.Turbo.visit(arguments[0])", page_path(pages(:handbook)))
      assert_current_path page_path(pages(:handbook))
      assert_selector ".body-head"
      assert_no_selector "[data-controller~=grid], [data-controller~=calendar], [data-controller~=board]"
      page.execute_script("window.asked = []")
    end

    # Longer than several of the shortened waits.
    def assert_nothing_asked
      sleep 1
      assert_empty page.evaluate_script("window.asked").grep(%r{/pages/#{@jobs.table.id}/}), "asked for after leaving"
    end
end
