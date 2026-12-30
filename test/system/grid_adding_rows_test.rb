require "application_system_test_case"

# What is typed while a new row is on its way goes to that row and to no
# other, and comes back to the member when there is no row to put it in. The
# grid's reads (or the request that adds the row) are held until the test
# lets them go, so each key lands while the row is still being added.
class GridAddingRowsTest < ApplicationSystemTestCase
  ADDING = "Adding a row…"
  LATE = "The new row is taking too long. It shows here when it is added."
  AFTER = "Not saved: this was typed after you left the new row, before it was there."
  CLOSED = "Not saved: the grid was closed before the new row was there."
  NOT_A_PRICE = "Not saved: Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50."
  HIDDEN = "The row is added. This view's filter does not show it."

  setup do
    @jobs = create_jobs_table
  end

  test "a name typed right after Shift+Enter names the new row, not the one it was pressed in" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    assert_status ADDING
    send_keys "Gate", :enter
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_no_status
    assert_active "Fence", @jobs.name # Enter went on down, as in any cell
  end

  test "text still being typed when the row arrives goes on in the new row's cell" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Ga"
    let_go
    assert_selector ".grid-editor input"
    send_keys "te", :enter
    assert_rows %w[Roof Gate Fence]
  end

  test "what is typed shows after Adding a row…, on one line, and goes when the row is there" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    assert_status ADDING
    assert_typed "Gate"
    send_keys :backspace, :tab, "75"
    assert_typed "Gat · 75"
    send_keys :escape
    assert_typed "Gat"
    send_keys "x" * 60, "the end"
    assert_typed "…#{"x" * 33}the end" # the last 40 letters
    assert page.evaluate_script(<<~JS), "it stays on its line"
      document.querySelector("[data-grid-target=typed]").clientHeight === document.querySelector("[data-grid-target=status]").clientHeight
    JS
    assert_equal ADDING, find("[role=status][data-grid-target=status]").text # nothing more to announce
    assert_selector "[data-grid-target=typed][aria-hidden=true]"
    send_keys :escape, [ :shift, :enter ]
    assert_typed nil # the next row's
    send_keys "Shed"
    assert_typed "Shed"
    let_go
    assert_rows [ "Roof", "Gat", "", "Fence" ]
    assert_selector ".grid-editor input"
    assert_typed nil
    assert_no_status
  end

  test "two rows typed quickly are both added, in order, across their fields" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate", :tab, "75", :enter, [ :shift, :enter ], "80", [ :shift, :tab ], "Shed", :enter
    let_go
    assert_rows %w[Roof Gate Shed Fence]
    assert_equal [ 1200, 75, 80, 450.5 ], live_rows.map { value_of(it, @jobs.price) }
  end

  test "Delete, Backspace and Space change no row while one is being added" do
    done = add_field(@jobs.table, "Paid", "checkbox")
    open_grid
    hold "rows.json"
    choose @jobs.roof, done
    send_keys [ :shift, :enter ], :delete, :backspace, :space
    let_go
    wait_for { added_below_roof?(3) && value_of(live_rows.second, done) == true }
    assert_not value_of(@jobs.roof, done)

    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ], :delete
    let_go
    assert_no_status
    assert_equal 1200, value_of(@jobs.roof, @jobs.price)
  end

  test "a paste while a row is being added goes to that row" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    paste "Gate\t75"
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_equal [ 1200, 75, 450.5 ], live_rows.map { value_of(it, @jobs.price) }
  end

  test "several lines pasted while a row is being added are given back, and change no row" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    paste "Gate\nShed"
    let_go
    assert_returned [ "Several lines were pasted before the new row was there. Paste them again.", "Gate Shed" ]
    assert_rows [ "Roof", "", "Fence" ]
  end

  test "a click on another cell while a row is being added wins: that cell stays the active one, and what was typed is saved in the new row" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    choose @jobs.fence, @jobs.price
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_active "$450.50", @jobs.price
    send_keys "500", :enter
    wait_for { value_of(@jobs.fence, @jobs.price) == 500 }
    assert_nil value_of(live_rows.second, @jobs.price)
  end

  test "a cell opened while a row is being added keeps its editor and its text" do
    open_grid
    hold "rows.json"
    click_on "Add a row"
    choose @jobs.fence, @jobs.price
    send_keys "50"
    let_go
    assert_selector "[role=row][data-row]", count: 3
    send_keys "0", :enter
    wait_for { value_of(@jobs.fence, @jobs.price) == 500 }
    assert_rows [ "Roof", "Fence", "" ]
  end

  test "a row that is not added gives the text back, and the next keys change nothing" do
    open_grid
    hold "/rows", refuse: "Jobs is full."
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    let_go
    assert_returned [ "Not added: Jobs is full.", "Gate" ]
    send_keys "house", :enter
    assert_rows %w[Roof Fence]
  end

  test "a row the view's filter hides stays as it was added, and the text is given back" do
    view = @jobs.table.views.first
    result = Views::Edit.new(members(:owner), @jobs.table).update(view, "filters" => [ { "field" => @jobs.price.key, "op" => ">", "value" => "1" } ])
    assert result.ok?
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate", :enter
    let_go
    assert_returned [ HIDDEN, "Gate" ]
    send_keys "house", :enter
    assert_equal [ "Roof", "", "Fence" ], live_rows.map { it.title.to_s }
  end

  test "a row that takes too long gives the text back; it still shows when it comes" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    assert_returned [ LATE, "Gate" ]
    send_keys "house", :enter
    let_go
    assert_selector "[role=row][data-row]", count: 3
    assert_rows [ "Roof", "", "Fence" ]
    assert_returned [ LATE, "Gate" ]

    # With nothing typed, the sentence goes once the row shows.
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    assert_status LATE
    let_go
    assert_selector "[role=row][data-row]", count: 4
    assert_no_status
  end

  test "a row that is added but cannot be read says that, not that a filter hides it" do
    open_grid
    choose @jobs.roof, @jobs.name
    hold "rows.json", refuse: "Try later.", status: 500
    send_keys [ :shift, :enter ], "Gate"
    let_go
    assert_returned [ "The row is added, but it could not be shown yet.", "Gate" ]
    assert_rows [ "Roof", "", "Fence" ]
  end

  test "another member's row read at the same time does not lose what is typed" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    wait_for { live_rows.size == 3 }
    Rows::Write.new(members(:owner)).create(@jobs.table, { @jobs.name.key => "Late" })
    let_go
    assert_selector ".grid-editor input"
    send_keys :enter
    assert_rows %w[Roof Gate Fence Late]
  end

  test "leaving the page while a row is being added gives the text back there" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    page.execute_script("Turbo.visit(arguments[0])", page_path(pages(:handbook)))
    assert_selector ".toast", text: "Not saved: the grid was closed before the new row was there. Your text: “Gate”"
    assert_button "Copy your text"
    assert_rows [ "Roof", "", "Fence" ]
  end

  test "keys typed after Duplicate row go to the copy" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    find(".grid-cell--active").right_click
    click_on "Duplicate row"
    send_keys "Gate", :enter
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_equal 1200, value_of(live_rows.second, @jobs.price)
  end

  # Each edit begins while the value typed first is still on its way.
  { "text" => [ :name, "Gaet", "Gate", [ :tab, [ :shift, :tab ], "Ga" ], [ "te" ] ],
    "a number" => [ :price, "57", 75, [ [ :shift, :tab ], :right, "7" ], [ "5" ] ],
    "text opened with F2" => [ :name, "Shed", "Sheds", [ :tab, [ :shift, :tab ], :f2 ], [ :end, "s" ] ] }.each do |what, (name, first, last, before, after)|
    test "a correction typed as the row arrives takes the place of what was typed first: #{what}" do
      field = @jobs.public_send(name)
      open_grid
      hold "rows.json"
      choose @jobs.roof, field
      send_keys [ :shift, :enter ], first, *before
      let_go holding: "/cells"
      assert_selector ".grid-editor input"
      assert_equal first, find(".grid-editor input").value if what.end_with?("F2")
      send_keys(*after, :enter)
      assert_no_selector ".grid-editor"
      let_go
      wait_for { added_below_roof?(3) && value_of(live_rows.second, field) == last }
      assert_no_selector ".grid-problem"
      assert_no_selector ".grid-returned__line"
    end
  end

  test "F2 on a field typed in before opens it with its text, before the row is there too" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Shed", :tab, [ :shift, :tab ], :f2
    assert_typed "Shed"
    send_keys :end, "s", :tab, "7", :tab, [ :shift, :tab ], :f2, :backspace
    assert_typed "Sheds"
    send_keys :tab
    let_go
    wait_for { added_below_roof?(3) && live_rows.second.title == "Sheds" }
    assert_nil live_rows.second.values[@jobs.price.key]
    assert_no_selector ".grid-returned__line"
  end

  test "a correction left with Escape leaves what was typed first, and an edit begun after the row came starts from it too" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate", :tab, [ :shift, :tab ], "Sh"
    let_go holding: "/cells"
    assert_selector ".grid-editor input"
    send_keys :escape
    assert_no_selector ".grid-editor"
    send_keys :f2
    assert_equal "Gate", find(".grid-editor input").value
    send_keys :escape, "Shed", :enter
    let_go
    wait_for { added_below_roof?(3) && live_rows.second.title == "Shed" }
    assert_no_selector ".grid-problem"
  end

  test "a checkbox and a date changed as the row arrives start from what was typed first" do
    paid = add_field(@jobs.table, "Paid", "checkbox")
    due = add_field(@jobs.table, "Due", "date")
    open_grid
    hold "rows.json"
    choose @jobs.roof, paid
    send_keys [ :shift, :enter ], :f2, :tab, "2026-03-05", [ :shift, :tab ]
    let_go holding: "/cells"
    assert_selector ".grid-cell--active[aria-colindex='#{column_of(paid)}']"
    assert_no_status
    send_keys :space, :tab, :f2
    assert_no_selector ".grid-editor" # it opens once the server has read the date
    let_go
    assert_selector ".grid-editor input[type=date]"
    assert_equal "2026-03-05", find(".grid-editor input").value
    wait_for { added_below_roof?(3) && !value_of(live_rows.second, paid) && value_of(live_rows.second, due) == "2026-03-05" }
    assert_no_selector ".grid-problem"
  end

  test "a correction still gives way to another member's change made after what was typed first" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gaet", :tab, [ :shift, :tab ], "Ga"
    let_go
    wait_for { added_below_roof?(3) && live_rows.second.title == "Gaet" }
    Rows::Write.new(members(:owner)).update(live_rows.second, { @jobs.name.key => "Theirs" })
    send_keys "te", :enter
    assert_selector ".grid-problem", text: "Someone else changed Name while you were editing."
    assert_equal "Theirs", live_rows.second.title
  end

  test "Add a row takes the keys at once: what is typed names the row, and a second Enter adds no other" do
    open_grid
    hold "rows.json"
    find_button("Add a row").send_keys(:enter)
    send_keys "Gate", :enter
    let_go
    assert_rows %w[Roof Fence Gate]

    hold "rows.json"
    find_button("Add a row").send_keys(:enter)
    send_keys :enter
    let_go
    assert_rows [ "Roof", "Fence", "Gate", "" ]
  end

  test "a choice typed by its first letters is chosen in the new row, and one it cannot be is given back" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.status
    send_keys [ :shift, :enter ], "Don", :enter
    let_go
    wait_for { added_below_roof?(3) && value_of(live_rows.second, @jobs.status) == @jobs.done }
    assert_equal @jobs.open, value_of(@jobs.roof, @jobs.status)

    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ], "cheap", :enter
    let_go
    assert_returned [ NOT_A_PRICE, "cheap" ]
    assert_equal 1200, value_of(@jobs.roof, @jobs.price)
  end

  test "a list takes the choice that is exactly the text, typed or pasted, and gives back what fits several" do
    stage = add_field(@jobs.table, "Stage", "single_select", { "choices" => [ "Not done", "Done", "Donated" ] })
    lead = add_field(@jobs.table, "Lead", "person")
    open_grid
    exact = stage.value_type.choices.second["id"]
    hold "rows.json"
    choose @jobs.roof, stage
    send_keys [ :shift, :enter ], "Done", :enter
    let_go
    wait_for { added_below_roof?(3) && value_of(live_rows.second, stage) == exact }

    hold "rows.json"
    choose @jobs.roof, stage
    send_keys [ :shift, :enter ]
    paste "Done"
    let_go
    wait_for { added_below_roof?(4) && value_of(live_rows.second, stage) == exact }
    assert_no_selector ".grid-returned__line"

    hold "rows.json"
    choose @jobs.roof, stage
    send_keys [ :shift, :enter ], "Don", :tab, "e", :enter # "e" is in more than one member's name
    let_go
    assert_returned [ "Not saved: more than one name in Stage matches.", "Don" ], [ "Not saved: more than one name in Lead matches.", "e" ]
    wait_for { added_below_roof?(5) }
    assert_nil value_of(live_rows.second, stage)
    assert_nil value_of(live_rows.second, lead)
  end

  test "Tab past either end leaves the new row, as in the grid, and what is typed after is given back" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.status
    send_keys [ :shift, :enter ], "Done", :tab, "Open", :enter
    let_go
    wait_for { added_below_roof?(3) && value_of(live_rows.second, @jobs.status) == @jobs.done }
    assert_returned [ AFTER, "Open" ]
    click_on "Dismiss this message"

    hold "rows.json"
    choose @jobs.fence, @jobs.name
    send_keys [ :shift, :enter ], "Gate", [ :shift, :tab ], "Shed", :enter
    let_go
    assert_rows [ "Roof", "", "Fence", "Gate" ]
    assert_returned [ AFTER, "Shed" ]
  end

  test "every text given back stays until it is copied or dismissed, whatever the grid says" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ], "cheap", :enter, [ :shift, :enter ], "free", :enter, "more"
    let_go
    assert_returned [ NOT_A_PRICE, "cheap" ], [ NOT_A_PRICE, "free" ], [ AFTER, "more" ]
    choose @jobs.fence, @jobs.price
    paste "10"
    assert_status "Pasted 1 value."
    assert_returned [ NOT_A_PRICE, "cheap" ], [ NOT_A_PRICE, "free" ], [ AFTER, "more" ]
    find(".grid-returned__line", text: "free").click_on("Dismiss")
    assert_returned [ NOT_A_PRICE, "cheap" ], [ AFTER, "more" ]
  end

  test "leaving the page while two rows are being added gives the text of both back, and it stays" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    choose @jobs.fence, @jobs.name
    send_keys [ :shift, :enter ], "Shed"
    page.execute_script("Turbo.visit(arguments[0])", page_path(pages(:handbook)))
    assert_selector ".toast", text: "#{CLOSED} Your text: “Gate Shed”", normalize_ws: true
    # Another message does not take it away.
    page.execute_script("import('toast').then(({ toast }) => toast('Another message.'))")
    assert_selector ".toast", text: "Another message."
    assert_selector ".toast", text: "“Gate Shed”", normalize_ws: true
  end

  test "access that ends gives back both the open edit's text and the new row's" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    choose @jobs.fence, @jobs.price
    send_keys "77"
    assert_selector ".grid-editor input"
    Sharing.new(members(:owner), @jobs.table).restrict
    gone = "This table is no longer available to you. Reload the page to see what you can."
    assert_returned [ "#{gone} Your edit was not saved.", "77" ], [ "#{gone} The new row's text was not saved.", "Gate" ]
  end

  test "the arrows, Home and End move in the new row as they do in the grid" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], :right, "75", :tab, :home, "Gate", :enter
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_equal 75, value_of(live_rows.second, @jobs.price)

    hold "rows.json"
    choose @jobs.fence, @jobs.name
    send_keys [ :shift, :enter ], "Shed", :down, "Barn"
    let_go
    assert_rows %w[Roof Gate Fence Shed]
    assert_returned [ AFTER, "Barn" ]
  end

  test "Add a row pressed before the first rows are read says why it added none" do
    sign_in_as members(:editor)
    # Held from the start of the page, before the grid asks for its rows.
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      const ask = window.fetch
      window.fetch = (url, options) => {
        if (String(url).includes("rows.json")) return new Promise(() => {})
        if (String(url).endsWith("/rows")) return Promise.resolve(new Response(JSON.stringify({ errors: [ "Jobs is full." ] }), { status: 422 }))
        return ask(url, options)
      }
    JS
    page.visit page_path(@jobs.table)
    assert_selector ".grid-viewport[role=grid]"
    click_on "Add a row"
    assert_status "Not added: Jobs is full."
  ensure
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"]) if script
  end

  test "with no connection the sentence is a plain one" do
    open_grid
    choose @jobs.roof, @jobs.name
    hold "/rows", status: 0
    send_keys [ :shift, :enter ], "Gate"
    let_go
    assert_returned [ "Not added. Check the connection and try again.", "Gate" ]
  end

  test "a word an input method is in the middle of is waited for, and is kept" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    compose "にほ"
    let_go
    assert_selector "[role=row][data-row]", count: 3
    assert_status ADDING
    page.driver.browser.execute_cdp("Input.insertText", text: "日本")
    assert_selector ".grid-editor input"
    send_keys :enter
    assert_rows %w[Roof 日本 Fence]
  end

  test "a word that is never finished does not hold the keys for ever" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    compose "にほ"
    assert_returned [ "#{LATE} The last word was not finished, so check it.", "にほ" ], wait: 15
    assert_no_selector "textarea[aria-label='New row']", visible: :all
  end

  test "Space and a typed choice change what a duplicated row already holds, as they do in any row" do
    paid = add_field(@jobs.table, "Paid", "checkbox")
    tags = add_field(@jobs.table, "Tags", "multi_select", { "choices" => %w[Red Blue] })
    red, blue = tags.value_type.choices.pluck("id")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { paid.key => true, tags.key => [ red ] })
    open_grid
    hold "rows.json"
    choose @jobs.roof, paid
    find(".grid-cell--active").right_click
    click_on "Duplicate row"
    send_keys :space, :tab, "Blue", :enter
    let_go
    wait_for { added_below_roof?(3) && value_of(live_rows.second, tags) == [ red, blue ] }
    assert_not value_of(live_rows.second, paid)
    assert value_of(@jobs.roof, paid)
  end

  test "pasted values past the last field are given back" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ]
    paste "75\tDone\textra"
    let_go
    assert_returned [ "Not saved: these pasted values are past the last field.", "extra" ]
    wait_for { added_below_roof?(3) && value_of(live_rows.second, @jobs.status) == @jobs.done }
    assert_equal 75, value_of(live_rows.second, @jobs.price)
  end

  private
    def open_grid
      sign_in_as members(:editor)
      visit page_path(@jobs.table)
      assert_selector "[data-live=connected]"
      assert_selector "[role=row][data-row]", minimum: 2
    end

    # Requests whose address ends in, or has, path wait for let_go; refuse
    # answers them with that sentence instead of asking the server.
    def hold(path, refuse: nil, status: 422)
      page.execute_script(<<~JS, path, refuse, status)
        const [ path, refuse, status ] = arguments
        const ask = window.plainFetch ||= window.fetch
        const open = new Promise(resolve => { window.letGo = resolve })
        window.fetch = async (url, options) => {
          const held = path === "/rows" ? String(url).endsWith("/rows") : String(url).includes(path)
          if (held) await open
          if (held && status === 0) throw new TypeError("no connection")
          if (held && refuse) return new Response(JSON.stringify({ errors: [ refuse ] }), { status, headers: { "Content-Type": "application/json" } })
          return ask(url, options)
        }
      JS
    end

    # An input method's unfinished word.
    def compose(text)
      page.driver.browser.execute_cdp("Input.imeSetComposition", text: text, selectionStart: text.size, selectionEnd: text.size)
    end

    # holding: what is held from now on instead.
    def let_go(holding: nil)
      page.execute_script("window.letGoFirst = window.letGo")
      hold(holding) if holding
      page.execute_script("window.letGoFirst()")
    end

    def choose(row, field)
      cell = "[role=row][data-row='#{row.id}'] [aria-colindex='#{column_of(field)}']"
      find(cell).click
      assert_selector "#{cell}.grid-cell--active"
    end

    def column_of(field)
      find(:grid_header, field.name)["aria-colindex"]
    end

    def paste(text)
      page.execute_script(<<~JS, text)
        const data = new DataTransfer()
        data.setData("text/plain", arguments[0])
        document.activeElement.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
      JS
    end

    def assert_status(text)
      text = /\A#{Regexp.escape(text)}\z/ if text.is_a?(String)
      assert_selector "[data-grid-target=status]", text: text, normalize_ws: true
    end

    # What was given back, a line each: [ sentence, text ].
    def assert_returned(*lines, wait: Capybara.default_max_wait_time)
      assert_selector ".grid-returned__line", count: lines.size, wait: wait
      lines.each do |sentence, text|
        assert_selector ".grid-returned__line", text: "#{sentence} Your text: “#{text}” Copy your text Dismiss", exact_text: true, normalize_ws: true
      end
    end

    def assert_typed(text)
      if text
        assert_selector "[data-grid-target=typed]", text: text, exact_text: true
      else
        assert_selector "[data-grid-target=typed]:empty", visible: :all
      end
    end

    def assert_no_status
      assert_selector "[data-grid-target=status]:empty", visible: :all
    end

    def assert_active(text, field)
      assert_selector ".grid-cell--active[aria-colindex='#{column_of(field)}']", text: text
    end

    def live_rows
      @jobs.table.live_rows.ordered.to_a
    end

    # Whether there are that many rows and the newest is in its place: it is
    # last until it is moved there, with another row below Roof.
    def added_below_roof?(size)
      rows = live_rows
      rows.size == size && rows.second == rows.max_by(&:id)
    end

    def assert_rows(titles)
      wait_for { live_rows.map { it.title.to_s } == titles }
    end

    def value_of(row, field)
      Page.find(row.id).value(field)
    end

    def wait_for
      settled { yield }
      assert yield, "rows are #{live_rows.map { it.title.to_s }}"
    end
end
