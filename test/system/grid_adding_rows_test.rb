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
  BACK = [ :tab, [ :shift, :tab ] ].freeze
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

  test "a paste while a row is being added goes to that row; several lines, and values past the last field, are given back" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    paste "Gate\t75"
    let_go
    assert_rows %w[Roof Gate Fence]
    assert_equal [ 1200, 75, 450.5 ], live_rows.map { value_of(it, @jobs.price) }

    hold "rows.json"
    choose @jobs.fence, @jobs.name
    send_keys [ :shift, :enter ]
    paste "Barn\nShed"
    let_go
    assert_returned [ "Several lines were pasted before the new row was there. Paste them again.", "Barn Shed" ]
    assert_rows [ "Roof", "Gate", "Fence", "" ]
    click_on "Dismiss this message"

    hold "rows.json"
    choose @jobs.fence, @jobs.price
    send_keys [ :shift, :enter ]
    paste "80\tDone\textra"
    let_go
    assert_returned [ "Not saved: these pasted values are past the last field.", "extra" ]
    wait_for { live_rows.size == 5 && value_of(live_rows.fourth, @jobs.status) == @jobs.done }
    assert_equal 80, value_of(live_rows.fourth, @jobs.price)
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
  test "a correction typed as the row arrives takes the place of what was typed first: text, a number, text opened with F2" do
    open_grid
    [ [ @jobs.name, "Gaet", "Gate", [ :tab, [ :shift, :tab ], "Ga" ], [ "te" ] ],
      [ @jobs.price, "57", 75, [ [ :shift, :tab ], :right, "7" ], [ "5" ] ],
      [ @jobs.name, "Shed", "Sheds", [ :tab, [ :shift, :tab ], :f2 ], [ :end, "s" ] ] ].each.with_index(3) do |(field, first, last, before, after), rows|
      hold "rows.json"
      choose @jobs.roof, field
      send_keys [ :shift, :enter ], first, *before
      let_go holding: "/cells"
      assert_selector ".grid-editor input"
      assert_equal first, find(".grid-editor input").value if before.last == :f2
      send_keys(*after, :enter)
      assert_no_selector ".grid-editor"
      let_go
      wait_for { added_below_roof?(rows) && value_of(live_rows.second, field) == last }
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
    assert_selector ".grid-editor input[type=date]"
    assert_equal "2026-03-05", find(".grid-editor input").value
    let_go
    wait_for { added_below_roof?(3) && !value_of(live_rows.second, paid) && value_of(live_rows.second, due) == "2026-03-05" }
    assert_no_selector ".grid-problem"
  end

  # Each field type in the same four moments as its keys can come: typed
  # before the row is there; typed again before it is there; edited once, and
  # twice, while the first value is being saved. Several fields share each
  # row, left to right. held: typed while the row is on its way, each time
  # then Tab and back. cell: the same in the cell, as in a row that was there
  # all along, which must come to the same values.
  back = [ :tab, [ :shift, :tab ] ]
  up = [ :enter, :up ]
  tick = [ :enter, *back ]
  colors = { "choices" => %w[Red Blue Green] }
  {
    "words and numbers" => {
      "text" => { values: %w[Gaet Gate Gale] },
      "long_text" => { held: [ [ "Gaet", [ :shift, :enter ], "one" ], [ "Gate", [ :shift, :enter ], "two" ] ],
        cell: [ [ "Gaet", [ :shift, :enter ], "one", *back ], [ "Gate", [ :shift, :enter ], "two", *back ], [ "Gale", *back ] ], values: [ "Gaet\none", "Gate\ntwo", "Gale" ] },
      "number" => { held: [ %w[1,057.5], %w[75] ], cell: [ [ "1,057.5", *back ], [ "75", *back ], [ "80", *back ] ], values: [ 1057.5, 75, 80 ] },
      "currency" => { held: [ %w[$1.005], %w[75] ], cell: [ [ "$1.005", *back ], [ "75.555", *back ], [ "80", *back ] ], values: [ 1.01, 75.56, 80 ], again: 75 },
      "percent" => { held: [ %w[57%], %w[75] ], cell: [ [ "57%", *back ], [ "75", *back ], [ "80", *back ] ], values: [ 57, 75, 80 ] }
    },
    "addresses and dates" => {
      "url" => { values: %w[https://a.example https://b.example https://c.example] },
      "email" => { values: %w[a@example.com b@example.com c@example.com] },
      "phone" => { values: %w[555-0101 555-0102 555-0103] },
      "date" => { held: [ %w[2027-03-05], %w[2027-04-06] ], cell: [ [ "03052027", *back ], [ "04062027", *back ], [ "05072027", *back ] ], values: %w[2027-03-05 2027-04-06 2027-05-07] },
      "date with a time" => { type: "date", options: { "include_time" => true }, held: [ [ "2027-03-05 14:02" ], [ "2027-04-06 15:03" ] ],
        cell: [ [ "03052027", :right, "020200PM", *back ], [ "04062027", :right, "030300PM", *back ], [ "05072027", :right, "040400PM", *back ] ],
        values: %w[2027-03-05T14:02:00Z 2027-04-06T15:03:00Z 2027-05-07T16:04:00Z] }
    },
    "boxes, choices, members and links" => {
      "checkbox" => { held: [ [ :space ], [ :space ] ], cell: [ [ :space ], [ :space ], [ :space ] ], values: [ true, nil, true ] },
      "single_select" => { options: colors, held: [ %w[Red], %w[Blue] ], cell: [ [ "Red", *up ], [ "Blue", *up ], [ "Green", *up ] ], values: %w[Red Blue Green] },
      "multi_select" => { options: colors, held: [ %w[Red], %w[Blue] ], cell: [ [ "Red", *tick ], [ "Blue", *tick ], [ "Red", *tick ] ], values: [ %w[Red], %w[Red Blue], %w[Blue] ] },
      "person" => { held: [ %w[Owner], %w[Editor] ], cell: [ [ "Owner", *up ], [ "Editor", *up ], [ "Owner", *up ] ], values: [ "Olive Owner", "Eddie Editor", "Olive Owner" ] },
      "link" => { held: [ %w[Oak], %w[Elm] ], cell: [ [ "Oak", :option, *tick ], [ "Elm", :option, *tick ], [ "Fir", :option, *tick ] ], values: [ %w[Oak], %w[Oak Elm], %w[Oak Elm Fir] ] },
      "link to one row" => { type: "link", options: { "many" => false }, held: [ %w[Oak], %w[Elm] ], cell: [ [ "Oak", :option, *tick ], [ "Elm", :option, *tick ], [ "Oak", :option, *tick ] ], values: [ %w[Oak], %w[Elm], %w[Oak] ] }
    }
  }.each do |kind, plans|
    test "what is typed around a new row's arrival comes to what it does in any row: #{kind}" do
      trees = create_jobs_table(title: "Trees", names: %w[Oak Elm]) if plans["link"]
      Rows::Write.new(members(:owner)).create(trees.table, { trees.name.key => "Fir" }) if trees
      fields = plans.to_h do |name, plan|
        type = plan[:type] || name
        options = plan[:options] || {}
        options = options.merge("table" => trees.table.id) if type == "link"
        [ name, add_field(@jobs.table, "It: #{name}", type, options) ]
      end
      add_field(@jobs.table, "Next", "text")
      held = plans.map { |_, plan| plan[:held] || plan[:values].first(2).map { [ it ] } }
      cell = plans.map { |_, plan| plan[:cell] || plan[:values].map { [ it, *back ] } }
      open_grid
      rows = 2
      # In each field, then Tab to the next, and back to the first.
      type_across = ->(keys) { press(*keys.flat_map { [ *it, :tab ] }[..-2], *[ [ :shift, :tab ] ] * (keys.size - 1)) }
      come_to = lambda do |moment, &value|
        wanted = plans.to_h { |name, plan| [ name, value.call(plan) ] }
        now = -> { fields.transform_values { |field| named_value(live_rows.second, field) } }
        settled { added_below_roof?(rows) && nothing_on_its_way? && now.call == wanted }
        assert_equal [ rows, wanted ], [ live_rows.size, now.call ], moment
        assert_no_selector ".grid-problem", wait: 0
        assert_no_selector ".grid-returned__line", wait: 0
        assert_no_selector ".grid-editor", wait: 0
      end
      begin_row = lambda do
        hold "rows.json"
        choose @jobs.roof, fields.values.first
        send_keys [ :shift, :enter ]
        rows += 1
      end

      begin_row.call
      let_go
      settled { added_below_roof?(rows) }
      assert_no_status
      3.times do |turn|
        type_across.call(cell.map { it[turn] })
        come_to.call("in a row that was there, turn #{turn + 1}") { |plan| plan[:values][turn] }
      end

      begin_row.call
      type_across.call(held.map { [ *it.first, *back ] })
      let_go
      come_to.call("typed before") { |plan| plan[:values].first }

      begin_row.call
      type_across.call(held.map { [ *it.first, *back, *it.second, *back ] })
      let_go
      come_to.call("typed again before") { |plan| plan[:again] || plan[:values].second }

      [ [ "once", [ 1 ] ], [ "twice", [ 1, 2 ] ] ].each do |times, turns|
        begin_row.call
        type_across.call(held.map { [ *it.first, *back ] })
        let_go holding: "/cells"
        assert_no_status
        type_across.call(cell.map { |edits| edits.values_at(*turns).flatten(1) })
        let_go
        come_to.call("edited #{times} while the first is saved") { |plan| plan[:values][turns.last] }
      end
    end
  end

  test "text typed in a field that takes none is given back" do
    add_field(@jobs.table, "Plan", "attachment")
    add_field(@jobs.table, "Double", "formula", { "formula" => "{Price} * 2" })
    add_field(@jobs.table, "Made", "created_time")
    %w[Plan Double Made].each_with_index do |name, k|
      k.zero? ? open_grid : visit(page_path(@jobs.table))
      hold "rows.json"
      choose @jobs.roof, @jobs.table.fields.find_by!(name: name)
      send_keys [ :shift, :enter ], "one", :enter
      let_go
      assert_selector ".grid-returned__line", count: 1, text: "Not saved: #{name}"
      assert_selector ".grid-returned__line", text: "“one”"
      assert_equal k + 3, live_rows.size
    end
  end

  test "a value cleared while the first is being saved, then typed anew, is the last one typed" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gaet", :tab, [ :shift, :tab ]
    let_go holding: "/cells"
    assert_no_status
    send_keys :delete, "New", :enter
    let_go
    wait_for { added_below_roof?(3) && nothing_on_its_way? && live_rows.second.title == "New" }
    assert_no_selector ".grid-problem"
  end

  test "in a row that was there all along, too, a second value typed while the first is being saved is kept and stays in sight" do
    back = [ :tab, [ :shift, :tab ] ]
    open_grid
    hold "/values"
    choose @jobs.roof, @jobs.price
    send_keys "75.555", *back, "80", *back # the first is saved as 75.56
    let_go
    wait_for { nothing_on_its_way? && value_of(@jobs.roof, @jobs.price) == 80 }

    hold "/cells"
    choose @jobs.roof, @jobs.name
    paste "Gate"
    send_keys "Shed", *back
    let_go
    wait_for { nothing_on_its_way? && @jobs.roof.reload.title == "Shed" }

    hold "/values"
    choose @jobs.fence, @jobs.name
    send_keys "Barn", *back, "Yard", *back
    assert_active "Yard", @jobs.name
    page.execute_script(<<~JS)
      const shown = window.shown = []
      const look = () => { const cell = document.querySelector(".grid-cell--active"); if (cell && shown.at(-1) !== cell.innerText.trim()) shown.push(cell.innerText.trim()) }
      look()
      new MutationObserver(look).observe(document.querySelector(".grid-viewport"), { childList: true, subtree: true, characterData: true })
    JS
    let_go
    wait_for { nothing_on_its_way? && @jobs.fence.reload.title == "Yard" }
    assert_equal [ "Yard" ], page.evaluate_script("window.shown")
    assert_no_selector ".grid-problem"
  end

  test "an edit begun while a pasted value that is refused is being saved gives way to another member's change not seen yet" do
    open_grid
    hold "/cells"
    choose @jobs.fence, @jobs.price
    paste "lots"
    send_keys "80", *BACK
    change @jobs.fence, @jobs.price => "999"
    let_go
    assert_kept_theirs @jobs.fence

    # Seen first, it is the member's to change.
    hold "/cells"
    choose @jobs.roof, @jobs.price
    paste "lots"
    change @jobs.roof, @jobs.price => "998"
    assert_active "$998.00", @jobs.price
    send_keys "80", *BACK
    let_go
    wait_for { nothing_on_its_way? && value_of(@jobs.roof, @jobs.price) == 80 }
    assert_no_selector ".grid-problem"
  end

  test "an edit begun while a new row's value that is refused is being saved gives way to another member's change not seen yet" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ], "9e20", *BACK
    let_go holding: "/cells"
    assert_no_status
    send_keys "80", *BACK
    change live_rows.second, @jobs.price => "999"
    let_go
    assert_returned [ "Not saved: Price is too large.", "9e20" ]
    assert_kept_theirs live_rows.second
  end

  test "an edit begun while one that changes nothing is being saved gives way to another member's change not seen yet" do
    open_grid
    hold "/values"
    choose @jobs.fence, @jobs.price
    send_keys "75.555", *BACK, "75.56", *BACK, "80", *BACK # the first is saved as 75.56
    let_go holding: "/values"
    wait_for { value_of(@jobs.fence, @jobs.price) == 75.56 }
    change @jobs.fence, @jobs.price => "999"
    let_go
    assert_kept_theirs @jobs.fence
  end

  # Linked rows, tags and files are lists: what another member did to them
  # between two changes of mine, the second made before it could be seen.
  test "a linked row picked while another is being saved is added or taken out by what the list showed, whatever another member did" do
    trees = create_jobs_table(title: "Trees", names: %w[Oak Elm])
    link = add_field(@jobs.table, "Tree", "link", { "table" => trees.table.id })
    oak, elm = trees.roof, trees.fence
    open_grid
    pick = ->(name) { press :enter, name, :option, :enter, :escape }
    # They take Oak out as I take it out; it stays out.
    change @jobs.roof, link => [ oak.id ]
    choose @jobs.roof, link
    assert_selector ".grid-cell--active", text: "Oak"
    hold "/values"
    pick.call "Elm"
    pick.call "Oak"
    change @jobs.roof, link => { "remove" => [ oak.id ] }
    let_go
    wait_for { nothing_on_its_way? && named_value(@jobs.roof, link) == %w[Elm] }

    # They take Elm out, and I have seen it: picking it adds it.
    hold "/values"
    pick.call "Oak"
    change @jobs.roof, link => { "remove" => [ elm.id ] }
    assert_no_selector ".grid-cell--active", text: "Elm"
    pick.call "Elm"
    let_go
    wait_for { nothing_on_its_way? && named_value(@jobs.roof, link).sort == %w[Elm Oak] }

    # They add Elm as I add it: it is there once.
    change @jobs.fence, link => []
    choose @jobs.fence, link
    hold "/values"
    pick.call "Oak"
    press :enter, "Elm", :option
    change @jobs.fence, link => { "add" => [ elm.id ] }
    send_keys :enter, :escape
    let_go
    wait_for { nothing_on_its_way? && named_value(@jobs.fence, link).sort == %w[Elm Oak] }
    assert_no_selector ".grid-problem"
  end

  test "a tag ticked or unticked while another is being saved gives way to another member's change not seen yet" do
    tags = add_field(@jobs.table, "Tags", "multi_select", { "choices" => %w[Oak Elm Fir] })
    oak, elm, = tags.value_type.choices.pluck("id")
    open_grid
    pick = ->(name) { send_keys :enter, name, :enter, *BACK }
    { @jobs.roof => [ "Oak", [ elm ], %w[Elm] ], @jobs.fence => [ "Elm", [ oak, elm ], %w[Oak Elm] ] }.each do |row, (mine, theirs, left)|
      change row, tags => [ oak ]
      choose row, tags
      assert_selector ".grid-cell--active", text: "Oak"
      hold "/values"
      pick.call "Fir"
      pick.call mine
      change row, tags => theirs
      let_go
      assert_selector ".grid-problem", text: "Someone else changed Tags while you were editing."
      wait_for { nothing_on_its_way? }
      assert_equal left, named_value(row, tags)
      send_keys :escape
    end
  end

  test "a file taken out while another is being taken out stays out, and one added stays, whatever another member did" do
    plans = add_field(@jobs.table, "Plans", "attachment")
    file = ->(name) { Rack::Test::UploadedFile.new(StringIO.new(name), "text/plain", original_filename: name) }
    names = -> { Array(value_of(@jobs.roof, plans)).map { ActiveStorage::Blob.find_signed(it).filename.to_s } }
    change @jobs.roof, plans => %w[one.txt two.txt].map(&file)
    open_grid
    choose @jobs.roof, plans
    # They take one.txt out as I take it out.
    hold "/values"
    send_keys :enter
    within(".grid-editor--files") { click_on "Remove one.txt" }
    change @jobs.roof, plans => [ value_of(@jobs.roof, plans).last ]
    let_go
    wait_for { nothing_on_its_way? && names.call == %w[two.txt] }
    within(".grid-editor--files") { assert_no_text "one.txt" }

    # They add a file of the same name as mine: both are kept, being two files (#234).
    hold "/values"
    find(".grid-editor--files input[type=file]", visible: :all).set(Rails.root.join("public/icon.png").to_s)
    change @jobs.roof, plans => [ *value_of(@jobs.roof, plans), file.call("icon.png") ]
    let_go
    wait_for { nothing_on_its_way? && names.call == %w[two.txt icon.png icon.png] }
  end

  test "past a refused paste, an edit starts from the change before it" do
    open_grid
    hold "/values"
    choose @jobs.fence, @jobs.price
    send_keys "60.555", *BACK
    paste "lots"
    send_keys "80", *BACK
    let_go
    wait_for { nothing_on_its_way? && value_of(@jobs.fence, @jobs.price) == 80 }
    assert_no_selector ".grid-problem"
  end

  test "what is said about a value that was not saved goes when a later one is" do
    open_grid
    hold "/values", status: 0
    choose @jobs.fence, @jobs.price
    send_keys "75", *BACK, "80", *BACK
    let_go holding: "/values"
    assert_selector ".grid-problem", text: "Not saved. Check the connection and try again."
    let_go
    wait_for { nothing_on_its_way? && value_of(@jobs.fence, @jobs.price) == 80 }
    assert_no_selector ".grid-problem"
  end

  test "the value still shown, typed while a paste over it is being saved, is saved after it; opening the cell alone changes nothing" do
    open_grid
    hold "/cells"
    choose @jobs.roof, @jobs.name
    paste "Gate"
    send_keys "Roof", *BACK
    let_go
    wait_for { nothing_on_its_way? && Change.where(page_id: @jobs.roof.id).order(:id).last(2).map(&:new_value) == %w[Gate Roof] }

    hold "/cells"
    choose @jobs.fence, @jobs.name
    paste "Shed"
    send_keys :f2, *BACK
    let_go
    wait_for { nothing_on_its_way? && @jobs.fence.reload.title == "Shed" }
    assert_active "Shed", @jobs.name
    assert_no_selector ".grid-problem"
  end

  test "a box shows the last turn, not an earlier one that was just saved, and turns from it" do
    paid = add_field(@jobs.table, "Paid", "checkbox")
    open_grid
    hold "rows.json"
    choose @jobs.roof, paid
    send_keys [ :shift, :enter ], :space
    let_go holding: "/cells"
    assert_selector ".grid-cell--active", text: "Ticked", exact_text: true, normalize_ws: true
    send_keys :space
    let_go holding: "/values"
    settled { value_of(live_rows.second, paid) }
    assert_selector ".grid-cell--active", text: "Not ticked"
    send_keys :space
    let_go
    wait_for { added_below_roof?(3) && nothing_on_its_way? && value_of(live_rows.second, paid) }
    assert_no_selector ".grid-problem"
  end

  test "an edit begun before the first value is refused is saved, and the first is given back" do
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.price
    send_keys [ :shift, :enter ], "9e20", :tab, [ :shift, :tab ]
    let_go holding: "/cells"
    assert_no_status
    send_keys "75", :enter
    let_go
    wait_for { added_below_roof?(3) && nothing_on_its_way? && value_of(live_rows.second, @jobs.price) == 75 }
    assert_returned [ "Not saved: Price is too large.", "9e20" ]
    assert_no_selector ".grid-problem"
  end

  test "a checkbox and a list gone back to before the row is there say in the line what they hold" do
    paid = add_field(@jobs.table, "Paid", "checkbox")
    tags = add_field(@jobs.table, "Tags", "multi_select", { "choices" => %w[Red Blue] })
    open_grid
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate", :tab, :tab, :tab, :space
    assert_typed "Gate · Paid ticked"
    send_keys :tab, "Red", [ :shift, :tab ], :space
    assert_typed "Gate · Red · Paid not ticked"
    send_keys :space, :tab, "Blue"
    assert_typed "Gate · Paid ticked · Red, Blue"
    send_keys :enter
    let_go
    wait_for { added_below_roof?(3) && nothing_on_its_way? && value_of(live_rows.second, paid) && named_value(live_rows.second, tags) == %w[Red Blue] }
    assert_selector ".grid-editor" # Enter picks, and the list stays open
  end

  test "a date half typed as the row arrives goes to it whole" do
    due = add_field(@jobs.table, "Due", "date")
    open_grid
    hold "rows.json"
    choose @jobs.roof, due
    send_keys [ :shift, :enter ], "2027-0"
    let_go
    wait_for { added_below_roof?(3) }
    assert_status ADDING
    send_keys "2-03", :enter
    wait_for { value_of(live_rows.second, due) == "2027-02-03" }
    assert_no_status
    assert_no_selector ".grid-returned__line"
  end

  test "a cell filled down while its first value is being saved gives that value" do
    clients = create_jobs_table(title: "Clients", names: %w[Oak Elm])
    link = add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    add_field(@jobs.table, "Next", "text")
    back = [ :tab, [ :shift, :tab ] ]
    open_grid
    [ [ @jobs.name, "Gate", "Gate" ], [ link, "Oak", %w[Oak] ] ].each do |field, text, value|
      hold "rows.json"
      choose @jobs.roof, field
      send_keys [ :shift, :enter ], text, *back
      let_go holding: "/cells"
      assert_no_status
      below = live_rows.third
      target = find("[role=row][data-row='#{below.id}'] [aria-colindex='#{column_of(field)}']")
      page.driver.browser.action.click_and_hold(find(".grid-fill-handle").native).move_to(target.native).release.perform
      let_go
      settled { nothing_on_its_way? && named_value(below, field) == value }
      assert_equal [ value, value ], [ live_rows.second, below ].map { named_value(it, field) }
    end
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

    a_moment_later
    hold "rows.json"
    find_button("Add a row").send_keys(:enter)
    a_moment_later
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
    assert_button "Copy your text"
    assert_rows [ "Roof", "", "Fence", "" ]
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
    assert_presses_work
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

  test "a row that takes too long gives the text back; it still shows when it comes" do
    open_grid
    late = late_on_demand
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ], "Gate"
    late.call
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
    assert_status ADDING
    late.call
    assert_status LATE
    let_go
    assert_selector "[role=row][data-row]", count: 4
    assert_no_status
  end

  test "a word that is never finished does not hold the keys for ever" do
    open_grid
    late = late_on_demand
    hold "rows.json"
    choose @jobs.roof, @jobs.name
    send_keys [ :shift, :enter ]
    compose "にほ"
    2.times { late.call } # for the row, then for the word
    assert_returned [ "#{LATE} The last word was not finished, so check it.", "にほ" ]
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
          window.onTheirWay = (window.onTheirWay || 0) + 1
          try {
            if (held) await open
            if (held && status === 0) throw new TypeError("no connection")
            if (held && refuse) return new Response(JSON.stringify({ errors: [ refuse ] }), { status, headers: { "Content-Type": "application/json" } })
            return await ask(url, options)
          } finally {
            setTimeout(() => window.onTheirWay--) // once the grid has gone on from the answer
          }
        }
      JS
    end

    # The grid waits five seconds for a row, or a word: here, until it is
    # called. Answers what ends the wait that is on.
    def late_on_demand
      page.execute_script(<<~JS)
        const set = window.setTimeout, clear = window.clearTimeout, waits = new Map()
        window.setTimeout = (done, ms, ...rest) => {
          if (ms !== 5000) return set(done, ms, ...rest)
          const id = set(() => {}, 0)
          waits.set(id, done)
          return id
        }
        window.clearTimeout = id => { waits.delete(id); clear(id) }
        window.waits = waits
      JS
      lambda do
        settled { page.evaluate_script("window.waits.size").positive? }
        page.execute_script("const [ [ id, done ] ] = window.waits; window.waits.delete(id); done()")
      end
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

    # Another member's change.
    def change(row, values)
      result = Rows::Write.new(members(:owner)).update(row, values.transform_keys(&:key))
      assert result.ok?, result.problems.join(" ")
    end

    # Another member's 999 stays, and the grid says so.
    def assert_kept_theirs(row)
      assert_selector ".grid-problem", text: "Someone else changed Price while you were editing."
      wait_for { nothing_on_its_way? }
      assert_equal 999, value_of(row, @jobs.price)
    end

    def assert_rows(titles)
      wait_for { live_rows.map { it.title.to_s } == titles }
    end

    # A cell's value, with choices, members and rows by name.
    def named_value(row, field)
      value = value_of(row, field)
      case field.type
      when "single_select" then field.options["choices"].find { it["id"] == value }&.fetch("name")
      when "multi_select" then field.options["choices"].select { it["id"].in?(Array(value)) }.map { it["name"] }
      when "person" then value && Member.find(value).name
      when "link" then Array(value).map { Page.find(it).title }
      else value
      end
    end

    # Keys, with :option for the text before it to be what a list picks: the
    # list shows every row until the server has answered for the text.
    def press(*keys)
      before = nil
      keys.chunk_while { |*pair| pair.exclude?(:option) }.each do |part|
        next send_keys(*(before = part)) unless part == [ :option ]

        assert_selector ".grid-editor__option--active", text: before.last, exact_text: true
      end
    end

    # Whether every request the grid has made so far is answered.
    def nothing_on_its_way?
      page.evaluate_script("!window.onTheirWay")
    end

    def value_of(row, field)
      Page.find(row.id).value(field)
    end

    # Once is enough: the footer reads its summaries a moment after a save, so
    # nothing_on_its_way? may be over by a second look.
    def wait_for
      met = false
      settled { met = yield }
      assert met, "rows are #{live_rows.map { it.title.to_s }}"
    end
end
