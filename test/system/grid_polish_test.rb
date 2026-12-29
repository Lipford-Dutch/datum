require "application_system_test_case"

# The grid's smaller promises (#73): what stays on screen, what a value
# opens, setting a field up from its header, undo after a delete, and copying
# in Safari's way.
class GridPolishTest < ApplicationSystemTestCase
  setup { @jobs = create_jobs_table }

  test "scrolled sideways the first field's header and cells stay put, and nothing shows over them" do
    12.times { add_field(@jobs.table, "Extra #{it}", "text") }
    open_table
    page.execute_script("document.querySelector('.grid-viewport').scrollLeft = 700")
    assert_selector :grid_header, "Extra 6"
    left = page.evaluate_script("document.querySelector('.grid-viewport').getBoundingClientRect().left")
    [ "[role=columnheader][aria-colindex='1']", "[role=row][data-row] [aria-colindex='1']" ].each do |cell|
      assert_in_delta left, page.evaluate_script("document.querySelector(arguments[0]).getBoundingClientRect().left", cell), 2, cell
    end
    covers = page.evaluate_script(<<~JS)
      (() => { const r = document.querySelector("[role=columnheader][aria-colindex='1']").getBoundingClientRect()
        return document.elementFromPoint(r.left + r.width - 12, r.top + r.height / 2).closest("[role=columnheader]").getAttribute("aria-colindex") })()
    JS
    assert_equal "1", covers
  end

  test "a table fits a laptop's window: its last row and Add a row are on screen" do
    Rows::Write.new(members(:owner)).create_rows(@jobs.table, 80.times.map { { @jobs.name.key => "Row #{it}" } })
    open_table
    bottom = page.evaluate_script("document.querySelector('.grid-footer__add').getBoundingClientRect().bottom - window.innerHeight")
    assert_operator bottom, :<=, 0, "Add a row is below the window"
    title, actions = page.evaluate_script("[ ...document.querySelectorAll('.page-head h1, .page-head .page-actions') ].map(el => { const r = el.getBoundingClientRect(); return r.top + r.height / 2 })")
    assert_in_delta title, actions, 12, "the page's actions are on its title's line"
  end

  test "an empty table says so and adds its first row; a filter that hides every row says that" do
    empty = Page.add_table(created_by: members(:owner), title: "Empty")
    sign_in_as members(:editor)
    visit page_path(empty)
    assert_text "No rows yet."
    click_on "Add the first row"
    wait_for { empty.live_rows.count == 1 }
    assert_no_text "No rows yet."

    @jobs.table.default_view.update!(filters: [ { field: @jobs.name.key, op: "contains", value: "zzz" } ])
    visit page_path(@jobs.table)
    assert_text "No rows match this view's filters."
    assert_no_button "Add the first row"
  end

  test "a web address, an email and a phone number open from the grid, for a viewer too, and a script never does" do
    site, mail, phone = %w[url email phone].map { add_field(@jobs.table, "Its #{it}", it) }
    Rows::Write.new(members(:owner)).update(@jobs.roof, { site.key => "https://example.com/a", mail.key => "sam@example.com", phone.key => "+1 336 555 0100" })
    Page.where(id: @jobs.fence.id).update_all(vals: @jobs.fence.values.merge(site.key => "javascript:alert(1)").to_json)
    open_table members(:viewer)
    { "Open https://example.com/a" => "https://example.com/a", "Email sam@example.com" => "mailto:sam@example.com", "Call +1 336 555 0100" => "tel:+13365550100" }.each do |name, href|
      link = find("[role=row][data-row='#{@jobs.roof.id}'] a[aria-label='#{name}']")
      assert_equal href, link["href"], name
      assert link.has_selector?("svg"), "#{name} shows its icon"
    end
    within("[role=row][data-row='#{@jobs.fence.id}']") { assert_no_selector "[data-link]", visible: :all }
    page.execute_script("window.open = (...args) => { window.opened = args }")
    find("[aria-label='Open https://example.com/a']").click
    opened = page.evaluate_script("window.opened")
    assert_equal "https://example.com/a", opened.first
    assert_match(/noopener/, opened.join(" "))
  end

  test "Edit field, from a header: its name, a currency's symbol, a select's choices" do
    open_table
    edit_field "Price"
    within("[role=dialog]") do
      fill_in "Name", with: "Cost"
      fill_in "Currency symbol", with: "€"
      fill_in "Decimal places", with: "0"
      click_on "Save field"
    end
    assert_selector :grid_header, "Cost"
    assert_selector "[role=gridcell]", text: "€1,200"

    edit_field "Status"
    within("[role=dialog]") do
      fill_in "Name of Open", with: "To do"
      fill_in "More choices, one per line", with: "Paid\nLate"
      click_on "Save field"
    end
    assert_selector "[role=gridcell]", text: "To do"
    assert_equal [ "To do", "Done", "Paid", "Late" ], @jobs.status.reload.value_type.choices.map { it["name"] }
    assert_equal @jobs.open, @jobs.roof.reload.value(@jobs.status)
  end

  test "a select is made with its choices" do
    open_table
    find("[role=columnheader][aria-label='Add a field']").click
    within("[role=dialog][aria-label='Add a field']") do
      fill_in "Name", with: "Stage"
      select "Single select", from: "Type"
      fill_in "Choices, one per line", with: "Bid\nWon"
      click_on "Add field"
    end
    assert_selector :grid_header, "Stage"
    assert_equal %w[Bid Won], @jobs.table.fields.find_by!(name: "Stage").value_type.choices.map { it["name"] }
  end

  test "a row deleted comes back with Undo" do
    open_table
    find("[role=row][data-row='#{@jobs.roof.id}'] .grid-cell__title").right_click
    within("[role=menu]") { click_on "Delete row" }
    assert_no_selector "[role=row][data-row='#{@jobs.roof.id}']"
    assert @jobs.roof.reload.trashed?
    within(".toast") { click_on "Undo" }
    assert_selector "[role=row][data-row='#{@jobs.roof.id}']"
    assert_not @jobs.roof.reload.trashed?
    assert_no_selector ".toast"
  end

  test "the selection asks for copy and paste before the browser decides there is nothing to do (Safari)" do
    open_table
    find("[role=row][data-row='#{@jobs.roof.id}'] .grid-cell__title").click
    asked = ->(kind) { page.evaluate_script("!document.activeElement.dispatchEvent(new ClipboardEvent(arguments[0], { bubbles: true, cancelable: true }))", kind) }
    %w[beforecopy beforepaste].each { |kind| assert asked.(kind), "#{kind} is taken" }
    send_keys :enter
    assert_selector ".grid-editor input"
    %w[beforecopy beforepaste].each { |kind| assert_not asked.(kind), "#{kind} is left to the editor" }
  end

  test "a selected range is outlined in the brand color; grouped rows are a treegrid" do
    open_table
    find("[role=row][data-row='#{@jobs.roof.id}'] [aria-colindex='2']").click
    send_keys [ :shift, :right ], [ :shift, :down ]
    assert_selector "[role=gridcell][aria-selected=true]", count: 4
    edges = page.evaluate_script(<<~JS)
      [ ...document.querySelectorAll("[role=gridcell][aria-selected=true]") ].map(cell => {
        const drawn = [ getComputedStyle(cell), getComputedStyle(cell, "::after") ].map(style => style.boxShadow + style.borderColor + style.outlineColor + style.backgroundImage).join(" ")
        return drawn
      })
    JS
    brand = page.evaluate_script("(() => { const el = document.createElement('i'); el.style.color = 'var(--brand)'; document.body.append(el); const c = getComputedStyle(el).color; el.remove(); return c })()")
    assert edges.all? { it.include?(brand) }, edges.inspect

    assert_selector ".grid-viewport[role=grid]"
    @jobs.table.default_view.update!(group_by: { field: @jobs.status.key })
    visit page_path(@jobs.table)
    assert_selector ".grid-viewport[role=treegrid]"
    assert_selector "[role=row][data-row][aria-level='2']", count: 2
  end

  test "a filter's field changed keeps the focus on it" do
    open_table
    click_on "Filter"
    within("[role=dialog]") do
      click_on "Add a filter"
      field = first("select")
      field.select "Price"
      assert_selector "select:focus"
      assert_equal "Price", page.evaluate_script("document.activeElement.selectedOptions[0].text")
    end
  end

  test "a view of a table, or its sharing, marks the table in the sidebar" do
    second = Views::Edit.new(members(:owner), @jobs.table).create("name" => "Second").view
    sign_in_as members(:editor)
    [ page_view_path(@jobs.table, second), page_sharing_path(@jobs.table) ].each do |path|
      visit path
      within("#sidebar") { assert_selector "[role=treeitem][aria-current=page]", text: "Jobs" }
    end
  end

  test "a narrow window worked with a mouse keeps the grid; a touched tablet that wide gets the list" do
    open_table
    viewport(700, 800, touch: false)
    visit page_path(@jobs.table)
    assert_selector "[role=grid] [role=row][data-row]", count: 2
    assert_no_selector ".row-card"
    assert_button "Show pages"
    assert_no_sideways_scroll
    viewport(560, 800, touch: false)
    visit page_path(@jobs.table)
    assert_selector ".row-card", count: 2
    viewport(820, 1180)
    visit page_path(@jobs.table)
    assert_selector ".row-card", count: 2
  ensure
    viewport(*DESKTOP)
  end

  test "a member is named in a page's body with @" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    editor = rich_text_editor(".page-form")
    editor.click
    editor.send_keys("Ask @")
    option = ".page-form .lexxy-prompt-menu--visible [role=option][aria-selected]"
    assert_selector option, text: "Eddie Editor"
    editor.send_keys("Ver")
    find("#{option}:only-child", text: members(:viewer).name).click
    assert_selector ".page-form lexxy-editor .mention", text: members(:viewer).name
    assert_selector ".save-status", text: /\ASaved\z/
    wait_for { Mentions.in(pages(:handbook).reload.body) == [ members(:viewer) ] }
  end

  test "the page's menu works from the keyboard" do
    sign_in_as members(:editor)
    visit page_path(pages(:handbook))
    summary = find("summary[aria-label='Page actions']")
    summary.send_keys(:down)
    assert_selector "[role=menuitem]:focus", text: "Move to…"
    send_keys :down
    assert_selector "[role=menuitem]:focus", text: "Move to trash"
    send_keys :down
    assert_selector "[role=menuitem]:focus", text: "Move to…"
    send_keys :escape
    assert_no_selector "[role=menuitem]"
    assert_selector "summary[aria-label='Page actions']:focus"
  end

  private
    def open_table(member = members(:editor))
      sign_in_as member
      visit page_path(@jobs.table)
      assert_selector "[role=row][data-row]", minimum: 2
    end

    def edit_field(name)
      find(:grid_header, name).click
      within("[role=menu]") { click_on "Edit field…" }
    end

    def wait_for(seconds = Capybara.default_max_wait_time)
      deadline = Time.current + seconds
      sleep 0.05 until yield || Time.current > deadline
      assert yield, "waited #{seconds} seconds"
    end
end
