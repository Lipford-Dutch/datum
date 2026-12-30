require "application_system_test_case"

# The press that answers a question in datum's own dialog (confirm.js) answers
# it and presses nothing on the page, however the press is made.
class AnswerOnceTest < ApplicationSystemTestCase
  QUIET = 0.5

  setup do
    Sharing.new(members(:owner), pages(:handbook)).restrict
    sign_in_as members(:owner)
    @sent = Queue.new
    @listening = ActiveSupport::Notifications.subscribe("start_processing.action_controller") { |*, request| @sent << "#{request[:method]} #{request[:path]}" unless request[:method] == "GET" }
  end

  teardown do
    ActiveSupport::Notifications.unsubscribe(@listening)
    slow_down 0
  end

  test "a second press right after Cancel presses nothing" do
    { "a double click" => [ 2, ->(_) { press_again } ], "two clicks far apart" => [ 2, ->(try) { press_again after: 0.4 - 0.05 * try, counted: false } ],
      "three clicks" => [ 3, ->(_) { press_again times: 2, after: 0.3 } ], "a double tap" => [ 2, ->(_) { tap_twice } ] }.each do |name, (count, presses)|
      answer_in_time(name, count, &presses)
      assert_no_selector "dialog.dialog--confirm", visible: :all
      assert_presses_work
      assert_equal 0, page.evaluate_script("window.pressed"), name
      assert_equal "Remove its own list", page.evaluate_script("document.activeElement.textContent.trim()"), "the button that asked has the focus" unless name == "a double tap"
      assert_empty sent, name
    end
    assert_predicate Sharing.new(members(:owner), pages(:handbook)).decider, :present?
  end

  test "more presses right after yes press nothing, on this page or the next, and send its request once" do
    [ 0, 250 ].each do |delay|
      Sharing.new(members(:owner), pages(:handbook)).restrict
      ask
      slow_down delay
      put_button_behind "Remove its own list"
      page.execute_script("window.after = 0; addEventListener('pointerdown', () => { if (document.querySelector('main').textContent.includes('Open: every member')) window.after++ }, true)")
      press_at(*@place)
      settled do
        press_at(*@place, count: 2)
        page.evaluate_script("window.after") >= 2 # the next page is there, and was pressed
      end
      assert_operator page.evaluate_script("window.after"), :>=, 2
      assert_message "Handbook no longer has its own list."
      assert_presses_work
      assert_operator longest_pause, :<, QUIET * 1_000, "the machine made two presses too far apart; the case was not tested"
      assert_equal 0, page.evaluate_script("window.pressed")
      assert_equal [ "PATCH #{page_sharing_path(pages(:handbook))}" ], sent
      slow_down 0
    end
  end

  test "Space pressed again right after Cancel does not ask again" do
    ask
    count_questions
    2.times { send_space }
    assert_no_selector "dialog.dialog--confirm", visible: :all
    assert_presses_work
    assert_equal 0, page.evaluate_script("window.asked")
    assert_empty sent
  end

  test "a press that is held past the quiet time, and let go, still presses nothing" do
    ask
    put_button_behind "Cancel"
    x, y = place_of("Cancel")
    press_at x, y
    hear_presses
    mouse "mousePressed", x, y
    assert_page_stays_quiet
    mouse "mouseReleased", x, y
    assert_presses_work
    assert_equal 0, page.evaluate_script("window.pressed")
    assert_empty heard
  end

  test "a press goes one way from its start to its end, wherever it is let go" do
    visit root_path
    put_on_page "<div><input id='control' style='width: 100px'><button id='other' style='display: block; margin-top: 60px'>Go</button></div>"
    { %w[#control #other] => %w[pointerdown mousedown pointerup mouseup click], %w[#other #control] => [] }.each do |(from, to), whole|
      answer_by_script
      hear_presses
      mouse "mousePressed", *place_in_page(from)
      mouse "mouseMoved", *place_in_page(to)
      mouse "mouseReleased", *place_in_page(to)
      assert_presses_work
      assert_equal whole, heard, "from #{from} to #{to}"
    end
  end

  test "a press whose release never arrives does not keep the next click from working" do
    visit root_path
    put_on_page "<div><input id='control' style='width: 100px'><button id='other' style='display: block; margin-top: 60px'>Go</button></div>"
    answer_by_script
    mouse "mousePressed", *place_in_page("#other")
    press_at(*place_in_page("#control"))
    assert_presses_work
    hear_presses
    press_at(*place_in_page("#other"))
    assert_includes heard, "click"
  end

  test "a press held with one device stays ignored when another device presses, and so does its click" do
    visit root_path
    cdp("Emulation.setTouchEmulationEnabled", enabled: true)
    put_on_page "<div><input id='control' style='width: 100px'><button id='other' style='display: block; margin: 60px 0'>Go</button><button id='more'>More</button></div>"
    place = %w[#control #other #more].index_with { place_in_page(it) }
    page.execute_script("window.clicks = []; for (const id of [ 'other', 'more' ]) document.getElementById(id).addEventListener('click', () => clicks.push(id))")
    %w[mouse pen touch].permutation(2).each do |held, second|
      answer_by_script
      device held, :down, place["#other"]
      device second, :down, place["#more"]
      device second, :up, place["#more"]
      assert_page_stays_quiet
      device held, :up, place["#other"]
      assert_presses_work
      assert_empty page.evaluate_script("clicks"), "#{held} held, #{second} pressed"
    end
    %w[mouse pen].each do |second|
      answer_by_script
      device "touch", :down, place["#other"]
      device second, :down, place["#control"]
      device "touch", :up, place["#other"]
      device second, :up, place["#control"]
      assert_presses_work
      assert_empty page.evaluate_script("clicks"), "a finger's click while the #{second} is in a field"
    end
  ensure
    cdp("Emulation.setTouchEmulationEnabled", enabled: false)
  end

  test "a double click on Cancel in the grid, the second click moving, does nothing, then or later" do
    jobs = create_jobs_table
    Rows::Write.new(members(:owner)).create_rows(jobs.table, Array.new(5) { { jobs.name.key => "Job #{it}", jobs.price.key => 100 + it } })
    viewport 1200, 700, touch: false
    visit page_path(jobs.table)
    assert_selector "[data-live=connected]"
    price = column "Price"
    cell = ->(name) { find("[role=row][data-row='#{jobs.table.live_rows.find { |row| row.title == name }.id}'] [aria-colindex='#{price}']") }
    prices = -> { jobs.table.live_rows.map { it.value(jobs.price)&.to_f } }
    before = prices.call
    cell.call("Job 0").click
    page.execute_script(<<~JS, Array.new(400) { "7" }.join("\n"))
      const data = new DataTransfer()
      data.setData("text/plain", arguments[0])
      document.activeElement.dispatchEvent(new ClipboardEvent("paste", { clipboardData: data, bubbles: true, cancelable: true }))
    JS
    assert_selector "dialog.dialog--confirm[open]", text: "new rows"
    sent
    put_question_over ".grid-fill-handle"
    x, y = place_of("Cancel")
    press_at x, y
    sleep 0.08
    mouse "mousePressed", x, y, 2
    mouse "mouseMoved", x, y + 7, 2
    mouse "mouseReleased", x, y + 7, 2
    assert_presses_work
    cell.call("Job 3").click
    cell.call("Job 4").click
    assert_no_selector ".grid-cell--fill"
    assert_equal before, prices.call
    assert_empty sent
  end

  test "Enter held on Cancel answers once and does not ask again; other keys and later presses work" do
    ask
    count_questions
    hold_enter
    assert_no_selector "dialog.dialog--confirm", visible: :all
    assert_equal 0, page.evaluate_script("window.asked")
    assert_presses_work
    assert_empty sent

    ask
    within("dialog.dialog--confirm") { click_on "Remove its own list" }
    assert_message "Handbook no longer has its own list."
    assert_equal 1, sent.size
  end

  test "Enter held on a question of the grid answers it once" do
    jobs = open_jobs last: { "Done" => "checkbox" }
    done = jobs.table.fields.find_by!(name: "Done")
    { "Cancel" => 0, "Clear" => 1 }.each do |answer, requests|
      visit page_path(jobs.table)
      assert_selector "[data-live=connected]"
      find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='#{column "Done"}']").click
      ask_to_clear
      sent
      send_keys :tab if answer == "Clear"
      hold_enter
      assert_no_selector "dialog.dialog--confirm", visible: :all
      assert_presses_work
      assert_equal requests, sent.size, answer
      assert_nil jobs.roof.reload.values[done.key]
    end
  end

  test "text can be typed right after an answer, spaces too, and Enter does not send it" do
    ask
    put_on_page "<input>"
    press_at(*place_of("Cancel"))
    press_at(*place_in_page("#control")) # the cursor goes there
    send_keys "a b c ", :enter
    pause = Time.current
    send_keys " " while page.has_selector?("html[data-answered]", wait: 0) && pause > 5.seconds.ago
    assert_no_selector "html[data-answered]", wait: 0 # the spaces did not make it longer
    assert_equal "a b c", find("#control").value.strip
    assert_empty sent
  end

  test "the page's editor takes text right after an answer, spaces too, and its links and cards wait" do
    view = create_jobs_table.table.views.first
    pages(:handbook).update!(body: %(<p>Some words</p><p><a href="https://example.com/">A link</a></p><action-text-attachment sgid="#{view.attachable_sgid}"></action-text-attachment>))
    visit page_path(pages(:handbook), edit: "body")
    editor = ".page-form lexxy-editor [contenteditable=true]"
    { "#{editor} p" => true, "#{editor} a" => false, "#{editor} .embed-card" => false }.each do |part, takes|
      assert_selector part, match: :first
      assert_equal [ takes, false ], press_and_space_after_answer(part, space: false), part
    end
    answer_by_script
    find("#{editor} p", match: :first).click
    send_keys :end, " a b c"
    assert_selector editor, text: "Some words a b c"
  end

  test "only plain text fields take a press or a space right after an answer, of every kind of control" do
    both, typed_only = %w[text email url tel password], %w[search]
    types = both + typed_only + %w[button checkbox color date datetime-local file image month number radio range reset submit time week]
    controls = types.to_h { |type| [ "<input type='#{type}'>", [ both.include?(type), (both + typed_only).include?(type) ] ] }
    controls["<textarea></textarea>"] = [ true, true ]
    controls["<input list='some'>"] = controls["<input role='combobox'>"] = [ false, true ]
    [ "<button>Go</button>", "<a href='#here'>Go</a>", "<select><option>Go</option></select>", "<details><summary id='control'>Go</summary></details>", "<label tabindex='0'>Go</label>",
      "<div contenteditable='true'>Go</div>", "<div role='checkbox' tabindex='0'>Go</div>", "<div role='option' tabindex='0'>Go</div>", "<div tabindex='0'>Go</div>", "<made-up tabindex='0'>Go</made-up>" ].each { controls[it] = [ false, false ] }
    visit root_path
    controls.each do |html, takes|
      put_on_page html
      assert_equal takes, press_and_space_after_answer("#control"), html
    end
  end

  test "a press on a number field right after an answer does nothing" do
    visit root_path
    put_on_page "<input type='number' value='5' style='width: 100px; height: 40px'>"
    find("#control").hover # the arrows show under the pointer
    answer_by_script
    x, y = place_in_page("#control")
    mouse "mouseMoved", x + 42, y - 8
    press_at x + 42, y - 8
    assert_presses_work
    assert_equal "5", find("#control").value
    press_at x + 42, y - 8
    assert_equal "6", find("#control").value, "the press was on the arrow"
  end

  test "a cell of the grid takes text right after an answer, and none after a press elsewhere that was ignored" do
    jobs = open_jobs last: { "Note" => "text" }
    note = jobs.table.fields.find_by!(name: "Note")
    first = -> { visit page_path(jobs.table); find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='#{column "Note"}']").click }
    first.call
    ask_to_clear
    sent
    press_at(*place_of("Cancel"))
    send_keys "R o"
    assert_equal "R o", find(".grid-editor input").value
    send_keys :escape
    assert_presses_work

    first.call
    ask_to_clear
    press_at(*place_of("Cancel"))
    press_at 5, 5
    send_keys "x"
    assert_presses_work
    send_keys "yz"
    assert_no_selector ".grid-editor", wait: 0
    assert_nil jobs.roof.reload.values[note.key]
    assert_empty sent
  end

  test "Space pressed again right after an answer in the grid does nothing" do
    jobs = open_jobs last: { "Note" => "text" }
    find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='#{column "Note"}']").click
    ask_to_clear
    2.times { send_space }
    assert_presses_work
    assert_no_selector ".grid-editor", wait: 0
    assert_nil jobs.roof.reload.values[jobs.table.fields.find_by!(name: "Note").key]
  end

  test "a double click right after an answer in the grid does nothing" do
    jobs = open_jobs last: { "Note" => "text" }
    find("[role=row][data-row='#{jobs.roof.id}'] [aria-colindex='#{column "Note"}']").click
    ask_to_clear
    cell = place_in_page(".grid-cell--active")
    press_at(*place_of("Cancel"))
    2.times { |n| press_at(*cell, count: n + 1) }
    assert_presses_work
    assert_no_selector ".grid-editor", wait: 0
  end

  test "pressing on and on does not lock the page: it works again after a pause" do
    answer_in_time("seven clicks", 7) { press_again times: 6, after: 0.2 }
    assert_presses_work
    assert_equal 0, page.evaluate_script("window.pressed")
    press_at(*@place)
    assert_equal 1, page.evaluate_script("window.pressed")
  end

  test "Escape answers without a quiet time" do
    ask
    send_keys :escape
    assert_no_selector "dialog.dialog--confirm", visible: :all
    assert_no_selector "html[data-answered]", wait: 0
  end

  private
    def ask
      visit page_sharing_path(pages(:handbook)) unless page.current_path == page_sharing_path(pages(:handbook)) && has_button?("Remove its own list", wait: 0)
      click_on "Remove its own list"
      assert_selector "dialog.dialog--confirm[open]"
    end

    # A table long enough that clearing its last column asks.
    def open_jobs(last:)
      create_jobs_table.tap do |jobs|
        last.each { |name, type| add_field(jobs.table, name, type) }
        Rows::Write.new(members(:owner)).create_rows(jobs.table, Array.new(1_001) { { jobs.name.key => "Job #{it}" } })
        visit page_path(jobs.table)
        assert_selector "[data-live=connected]"
      end
    end

    def column(name) = find(:grid_header, name)["aria-colindex"]

    def ask_to_clear
      send_keys [ :control, :shift, :end ]
      assert_selector "[role=row][data-filled=true] .grid-cell--active[aria-colindex]" # the last row is read
      send_keys :delete
      assert_selector "dialog.dialog--confirm[open]", text: "Clear"
    end

    def sent = [].tap { |all| all << @sent.pop until @sent.empty? }

    def place_of(name)
      page.evaluate_script(<<~JS)
        (() => { const button = [...document.querySelectorAll("dialog.dialog--confirm button")].find(b => b.textContent === #{name.to_json})
          const box = button.getBoundingClientRect(); return [ box.x + box.width / 2, box.y + box.height / 2 ] })()
      JS
    end

    # A control in the corner of the page, above everything, as #control.
    def put_on_page(html)
      page.execute_script(<<~JS, html)
        document.getElementById("place")?.remove()
        const place = Object.assign(document.createElement("div"), { id: "place", innerHTML: arguments[0] })
        place.style.cssText = "position: fixed; z-index: 1000; top: 0; left: 0"
        document.body.append(place)
        if (!document.getElementById("control")) place.firstElementChild.id = "control"
      JS
    end

    # What the page hears of the presses from now on.
    def hear_presses
      page.execute_script(<<~JS)
        window.heard = []
        window.hearing ||= [ "pointerdown", "mousedown", "pointerup", "mouseup", "click" ].forEach(type => document.addEventListener(type, () => window.heard.push(type), true)) || true
      JS
    end

    def heard = page.evaluate_script("window.heard")

    # Moves the question so that its Cancel is over a part of the page.
    def put_question_over(part)
      from, to = place_of("Cancel"), place_in_page(part)
      page.execute_script("document.querySelector('dialog.dialog--confirm').style.transform = `translate(${arguments[0]}px, ${arguments[1]}px)`", to[0] - from[0], to[1] - from[1])
      assert_equal to.map(&:round), place_of("Cancel").map(&:round)
    end

    # Asks with nothing behind it, and answers Cancel with the pointer.
    def answer_by_script
      page.execute_script("import('confirm').then(module => module.confirm('Go on?'))")
      assert_selector "dialog.dialog--confirm[open]"
      press_at(*place_of("Cancel"))
    end

    # Whether the first part takes a press, and a Space, right after an answer.
    def press_and_space_after_answer(part, space: true)
      page.execute_script(<<~JS, part)
        window.took = { pointerdown: false, keydown: false }
        for (const type in took) document.querySelector(arguments[0]).addEventListener(type, () => took[type] = true)
      JS
      answer_by_script
      press_at(*place_in_page(part))
      if space
        page.execute_script("document.querySelector(arguments[0]).focus()", part)
        send_space
      end
      assert_presses_work
      page.evaluate_script("[ took.pointerdown, took.keydown ]")
    end

    def place_in_page(part)
      page.evaluate_script("(box => [ box.x + box.width / 2, box.y + box.height / 2 ])(document.querySelector(#{part.to_json}).getBoundingClientRect())")
    end

    def send_space
      space = { key: " ", code: "Space", windowsVirtualKeyCode: 32 }
      cdp("Input.dispatchKeyEvent", type: "keyDown", text: " ", **space)
      cdp("Input.dispatchKeyEvent", type: "keyUp", **space)
    end

    # A button of the page exactly behind the question's, that counts its
    # presses. It is outside the body, so it stays when Turbo changes the page.
    def put_button_behind(name)
      x, y = place_of(name)
      page.execute_script(<<~JS, x, y)
        document.getElementById("behind")?.remove()
        window.pressed = 0
        window.pressedAt = []
        window.timing ||= addEventListener("pointerdown", () => window.pressedAt.push(performance.now()), true) || true
        const behind = Object.assign(document.createElement("button"), { id: "behind", textContent: "Behind" })
        behind.style.cssText = `position: fixed; z-index: 1000; width: 80px; height: 40px; left: ${arguments[0] - 40}px; top: ${arguments[1] - 20}px`
        behind.addEventListener("click", () => window.pressed++)
        document.documentElement.append(behind)
      JS
      @place = [ x, y ]
    end

    # Asks, and answers with the first of count presses. A slow machine can make
    # one later than the quiet time, and that try says nothing: it asks again.
    # The block is told which try it is, to press sooner: a Mac adds 0.1 s.
    def answer_in_time(name, count)
      5.times do |try|
        ask
        put_button_behind "Cancel"
        yield try
        assert_equal count, page.evaluate_script("window.pressedAt.length"), "#{name}: the page heard every press"
        return if longest_pause < QUIET * 1_000
        assert_presses_work
        visit root_path
      end
      flunk "#{name}: no try made each press within #{QUIET} s of the one before it; the case was not tested"
    end

    # The longest time between two presses, one after the other, in ms.
    def longest_pause = page.evaluate_script("window.pressedAt").each_cons(2).map { |one, other| other - one }.max

    # The first press answers, and then more, the browser counting them as one
    # double click or not. after: the seconds from the start of one to the next.
    def press_again(times: 1, after: 0.05, counted: true)
      start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      press_at(*@place)
      times.times do |n|
        sleep [ start + after * (n + 1) - Process.clock_gettime(Process::CLOCK_MONOTONIC), 0 ].max
        press_at(*@place, count: counted ? n + 2 : 1)
      end
    end

    def count_questions
      page.execute_script("window.asked = 0; const show = HTMLDialogElement.prototype.showModal; HTMLDialogElement.prototype.showModal = function () { window.asked++; return show.call(this) }")
    end

    def press_at(x, y, count: 1)
      mouse "mousePressed", x, y, count
      mouse "mouseReleased", x, y, count
    end

    def mouse(type, x, y, count = 1) = cdp("Input.dispatchMouseEvent", type: type, x: x, y: y, button: "left", clickCount: count)

    # A mouse, a pen or a finger, pressed or let go.
    def device(kind, way, at)
      if kind == "touch"
        cdp("Input.dispatchTouchEvent", type: way == :down ? "touchStart" : "touchEnd", touchPoints: way == :down ? [ { x: at[0], y: at[1] } ] : [])
      else
        cdp("Input.dispatchMouseEvent", type: way == :down ? "mousePressed" : "mouseReleased", x: at[0], y: at[1], button: "left", clickCount: 1, pointerType: kind)
      end
    end

    def tap_twice
      cdp("Emulation.setTouchEmulationEnabled", enabled: true)
      x, y = @place
      2.times do
        cdp("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ { x: x, y: y } ])
        cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
      end
    ensure
      cdp("Emulation.setTouchEmulationEnabled", enabled: false)
    end

    # Enter goes down, repeats as a keyboard does, and comes up.
    def hold_enter
      enter = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }
      20.times { |n| cdp("Input.dispatchKeyEvent", type: "keyDown", text: "\r", autoRepeat: n.positive?, **enter) }
      assert_page_stays_quiet
      cdp("Input.dispatchKeyEvent", type: "keyUp", **enter)
    end

    def assert_page_stays_quiet = assert_selector("html[data-answered]") && assert_not(has_no_selector?("html[data-answered]", wait: QUIET * 2), "the quiet time ended with the press still down")

    def slow_down(ms) = cdp("Network.emulateNetworkConditions", offline: false, latency: ms, downloadThroughput: -1, uploadThroughput: -1)

    def cdp(command, **options) = page.driver.browser.execute_cdp(command, **options)
end
