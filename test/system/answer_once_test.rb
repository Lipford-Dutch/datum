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
    { "a double click" => -> { press_again }, "two clicks 0.45 s apart" => -> { press_again after: 0.45, counted: false },
      "three clicks" => -> { press_again times: 2, after: 0.3 }, "a double tap" => -> { tap_twice } }.each do |name, presses|
      5.times do
        ask
        put_button_behind "Cancel"
        presses.call
        break if page.evaluate_script("window.gap") < QUIET * 1_000 # a slow machine made them later than meant: again
        assert_presses_work
        visit root_path
      end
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
      assert_equal 0, page.evaluate_script("window.pressed")
      assert_equal [ "PATCH #{page_sharing_path(pages(:handbook))}" ], sent
      slow_down 0
    end
  end

  test "Space pressed again right after Cancel does not ask again" do
    ask
    count_questions
    space = { key: " ", code: "Space", windowsVirtualKeyCode: 32 }
    2.times do
      cdp("Input.dispatchKeyEvent", type: "keyDown", text: " ", **space)
      cdp("Input.dispatchKeyEvent", type: "keyUp", **space)
    end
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
    mouse "mousePressed", x, y
    assert_page_stays_quiet
    mouse "mouseReleased", x, y
    assert_presses_work
    assert_equal 0, page.evaluate_script("window.pressed")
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
    page.execute_script("const box = document.createElement('input'); box.id = 'typed'; box.style.cssText = 'position: fixed; z-index: 1000; top: 0; left: 0'; document.body.append(box)")
    press_at(*place_of("Cancel"))
    press_at 10, 10 # in the field: the cursor goes there
    send_keys "a b c ", :enter
    pause = Time.current
    send_keys " " while page.has_selector?("html[data-answered]", wait: 0) && pause > 5.seconds.ago
    assert_no_selector "html[data-answered]", wait: 0 # the spaces did not make it longer
    assert_equal "a b c", find("#typed").value.strip
    assert_empty sent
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

  test "pressing on and on does not lock the page: it works again after a pause" do
    ask
    put_button_behind "Cancel"
    press_again times: 6, after: 0.2
    assert_equal 0, page.evaluate_script("window.pressed") if page.evaluate_script("window.gap") < QUIET * 1_000
    assert_presses_work
    pressed = page.evaluate_script("window.pressed")
    press_at(*@place)
    assert_equal pressed + 1, page.evaluate_script("window.pressed")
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
      send_keys [ :control, :shift, :end ], :delete
      assert_selector "dialog.dialog--confirm[open]", text: "Clear"
    end

    def sent = [].tap { |all| all << @sent.pop until @sent.empty? }

    def place_of(name)
      page.evaluate_script(<<~JS)
        (() => { const button = [...document.querySelectorAll("dialog.dialog--confirm button")].find(b => b.textContent === #{name.to_json})
          const box = button.getBoundingClientRect(); return [ box.x + box.width / 2, box.y + box.height / 2 ] })()
      JS
    end

    # A button of the page exactly behind the question's, that counts its
    # presses. It is outside the body, so it stays when Turbo changes the page.
    def put_button_behind(name)
      x, y = place_of(name)
      page.execute_script(<<~JS, x, y)
        document.getElementById("behind")?.remove()
        window.pressed = window.gap = 0
        let last = null
        addEventListener("pointerdown", () => { const now = performance.now(); window.gap = Math.max(window.gap, now - (last ?? now)); last = now }, true)
        const behind = Object.assign(document.createElement("button"), { id: "behind", textContent: "Behind" })
        behind.style.cssText = `position: fixed; z-index: 1000; width: 80px; height: 40px; left: ${arguments[0] - 40}px; top: ${arguments[1] - 20}px`
        behind.addEventListener("click", () => window.pressed++)
        document.documentElement.append(behind)
      JS
      @place = [ x, y ]
    end

    # The first press answers, and then more, the browser counting them as one
    # double click or not. after: the seconds between them.
    def press_again(times: 1, after: 0.05, counted: true)
      press_at(*@place)
      times.times do |n|
        sleep after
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
