require "test_helper"

# Capybara 3.40 (the latest) resets a Chrome session with
# Storage.clearDataForOrigin(origin: "*"), which Chrome 158 and later reject as
# "not a valid URL", failing every system test. Clear the test server's origin
# instead, which is the only origin system tests visit. Drop this once a
# Capybara release fixes it.
module ClearStorageForTestServer
  def execute_cdp(cmd, params = {})
    if cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"
      server = Capybara.current_session.server
      return unless server

      params = params.merge(origin: "http://#{server.host}:#{server.port}")
    end
    super
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageForTestServer)

# Chrome can answer a mid-navigation element query with CDP error -32000
# ("Node with given id does not belong to the document") wrapped as
# UnknownError instead of StaleElementReferenceError. Convert only that exact
# message to StaleElementReferenceError so Capybara retries across synchronize,
# selector filters, and element lookups. Drop once Chrome/Selenium reports it
# as StaleElementReferenceError directly.
module StaleChromeInspectorError
  MESSAGE = "Node with given id does not belong to the document"

  def error
    ex = super
    if ex.is_a?(Selenium::WebDriver::Error::UnknownError) && ex.message.include?(MESSAGE)
      stale = Selenium::WebDriver::Error::StaleElementReferenceError.allocate
      StandardError.instance_method(:initialize).bind_call(stale, ex.message)
      begin
        raise stale, cause: ex.cause
      rescue Selenium::WebDriver::Error::StaleElementReferenceError
        stale.set_backtrace(ex.backtrace)
        stale
      end
    else
      ex
    end
  end
end
raise "Selenium::WebDriver::Remote::Response#error is missing" unless Selenium::WebDriver::Remote::Response.method_defined?(:error)
Selenium::WebDriver::Remote::Response.prepend(StaleChromeInspectorError)

# After a test, Capybara sends its browser to an empty page. A page with
# unsaved text asks before it is left (leaving.js), and on macOS that sometimes
# failed a test that had passed: "aborted by navigation" (#237). Every failure
# was in a test that ended on such a page; how the question does it is not
# known. The test is over by then, so the page can no longer ask. It still sends
# what is left to save, as it always does when it is left.
module LeaveWithoutAsking
  def reset!
    stop_asking if @browser
    super
  end

  # leaving.js asks with preventDefault only. If it ever sets returnValue as
  # well, which also makes Chrome ask, reset_test.rb fails.
  def stop_asking
    window_handles.reverse_each do |handle| # ends in the first, as Capybara's reset does
      switch_to_window(handle)
      execute_script("BeforeUnloadEvent.prototype.preventDefault = () => {}")
    rescue Selenium::WebDriver::Error::WebDriverError
      # Such as a question already open: Capybara answers it itself.
    end
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend(LeaveWithoutAsking)

# Icon buttons are named by aria-label; let click_on and assert_button find them.
Capybara.enable_aria_label = true

# Match the field name in the browser. Reading each header's text, or asking
# whether each is visible, can catch a header that the grid has just replaced.
Capybara.add_selector(:grid_header) do
  visible :all
  xpath { |name| XPath.descendant(:div)[XPath.attr(:role) == "columnheader"][XPath.child(:span) == name] }
  expression_filter(:column) { |path, index| path[XPath.attr(:"aria-colindex") == index.to_s] }
  expression_filter(:sort) { |path, direction| path[XPath.attr(:"aria-sort") == direction] }
end

# Saves, uploads and live updates wait on the server; a busy machine (several
# worktrees testing at once) can take longer than Capybara's 2 seconds.
Capybara.default_max_wait_time = 10

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # System tests run in one process. Past 50 tests Rails would fork a worker
  # per processor, each driving its own Chrome against its own server, and on
  # a busy machine a worker hung and the run never ended (PR #34; why it hung
  # is not known, so M15 tried two workers and went back to one). They are
  # browser bound, not CPU bound, so one process costs little; scripts/accept.sh
  # runs them beside the unit tests and the live checks, under a time limit.
  parallelize(workers: 1)

  # The sign-in rate limits count in the cache; start every test from zero.
  setup { Rails.cache.clear }

  # Lexxy creates the editable element a frame before Lexical attaches to it.
  def rich_text_editor(form, **options)
    find("#{form} lexxy-editor [contenteditable][data-lexical-editor]", **options)
  end

  # Match in the browser so Selenium never reads the outgoing page's heading.
  # After a click that opens a page, look for this or assert_message before any
  # assert_text: Chrome can answer a look at the page it has just replaced with
  # an error that Capybara does not retry (teamcapybara/capybara#2850).
  def assert_heading(tag, text)
    assert_selector :xpath, XPath.descendant(tag)[XPath.string.n == text]
  end

  # What the page just opened says it did, matched the same way.
  def assert_message(text)
    assert_selector :xpath, XPath.descendant[XPath.attr(:role).one_of("status", "alert")][XPath.string.n.contains(text)]
  end

  # The grid's first columns, in order.
  def assert_columns(names)
    names.each.with_index(1) { |name, column| assert_selector :grid_header, name, column: column }
  end

  # Leaves the table's page, for a test that changes the table while nobody
  # has it open: an open page takes the change up at once, and what it says
  # about it is not said again on the next visit.
  def leave_table
    visit page_path(pages(:handbook))
    assert_no_selector "[data-controller~=grid], [data-controller~=board], [data-controller~=calendar]"
  end

  # The window is shared by every system test, so one that changed the
  # screen's size puts it back whatever happened in it: a phone-sized window
  # left behind fails whichever tests run next.
  teardown { viewport(*DESKTOP) if @sized }
  teardown { reported_platform(nil) if @platform }

  # Headless Chrome. CHROME_BIN and CHROMEDRIVER_PATH (set by scripts/accept.sh
  # when a system Chromium exists) stop Selenium from downloading a driver.
  if ENV["CHROMEDRIVER_PATH"].present?
    Selenium::WebDriver::Chrome::Service.driver_path = ENV["CHROMEDRIVER_PATH"]
  end

  DESKTOP = [ 1280, 800 ].freeze

  driven_by :selenium, using: :headless_chrome, screen_size: DESKTOP do |options|
    options.binary = ENV["CHROME_BIN"] if ENV["CHROME_BIN"].present?
    options.add_argument("--no-sandbox") if ENV["CI"]
    options.add_argument("--disable-dev-shm-usage")
    # Chrome's password manager warns about test passwords and takes the
    # keyboard when it does. The tests do not need it.
    options.add_preference("credentials_enable_service", false)
    options.add_preference("profile.password_manager_enabled", false)
    options.add_preference("profile.password_manager_leak_detection", false)
  end
end

# Select All in a text box: Command-A on macOS, where Control-A moves to the
# start of the line (M15: the macOS run typed into the middle of the text).
# Undo goes by the same key.
SELECT_ALL = RUBY_PLATFORM.include?("darwin") ? :command : :control

# Signing in through the real form.
module SystemSignIn
  def sign_in_as(member, password: SessionTestHelper::PASSWORD)
    visit new_session_path
    fill_in "Email", with: member.email
    fill_in "Password", with: password
    click_on "Sign in"
    # The first request of a run also warms the server up (assets, the editor), so allow it longer.
    assert_selector "summary[aria-label='Account menu']", wait: 30
  end

  def open_account_menu
    find("summary[aria-label='Account menu']").click unless has_selector?(".header-menu[open]", wait: 0)
  end

  def sign_out
    open_account_menu
    click_on "Sign out"
    # The previous page can still have an h1 while the new document loads.
    assert_button "Sign in"
  end

  # The one way a system test changes the screen's size, so the page is laid
  # out at exactly width x height on every platform: Chrome is told the
  # viewport's size (macOS will not make a window narrower than about 500px,
  # even headless, so a resize alone gave a phone's 360 as something wider:
  # M15, the macOS run), and the test waits until the page has that width
  # before going on. Back at the desktop size the override is cleared, so the
  # session is as every other test expects it.
  #
  # Anything but the desktop size is a phone or a tablet, so it is touched,
  # not pointed at (the phone layout asks: phone.js); touch: false is a
  # desktop window that size.
  def viewport(width, height, touch: [ width, height ] != ApplicationSystemTestCase::DESKTOP)
    @sized = [ width, height ] != ApplicationSystemTestCase::DESKTOP
    page.current_window.resize_to(width, height)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: touch)
    if [ width, height ] == ApplicationSystemTestCase::DESKTOP
      page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    else
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      settled { page.evaluate_script("window.innerWidth") == width }
      assert_equal width, page.evaluate_script("window.innerWidth"), "the viewport did not take the width #{width}"
    end
  end

  # The browser reports itself as running on a Mac (:mac) or on Linux
  # (:linux), whatever the test runs on, in navigator.platform and
  # navigator.userAgentData, through CDP as viewport does. Set it before
  # visiting the page: scripts read the platform as they load. nil puts the
  # browser's own back.
  PLATFORMS = {
    mac: { platform: "MacIntel", ua_platform: "macOS", ua: "Macintosh; Intel Mac OS X 10_15_7" },
    linux: { platform: "Linux x86_64", ua_platform: "Linux", ua: "X11; Linux x86_64" }
  }.freeze

  def reported_platform(name)
    @platform = name
    browser = page.driver.browser
    # An empty user agent clears the override (Chrome's Emulation domain).
    return browser.execute_cdp("Emulation.setUserAgentOverride", userAgent: "") unless name

    system = PLATFORMS.fetch(name)
    agent = browser.execute_script("return navigator.userAgent").sub(/\(([^)]*)\)/, "(#{system[:ua]})")
    browser.execute_cdp("Emulation.setUserAgentOverride", userAgent: agent, platform: system[:platform],
      userAgentMetadata: { platform: system[:ua_platform], platformVersion: "", architecture: "", model: "", mobile: false })
  end

  # True when the page's scripts take the browser for a Mac's, as
  # help_controller.js and grid/keys.js decide.
  def mac_page?
    page.evaluate_script("/Mac|iPhone|iPad/.test(navigator.platform)")
  end

  # Answers the question asked in datum's own dialog (confirm.js) once the
  # block has asked it, with the button that says action.
  def answer_confirm(text = nil, with:)
    yield
    assert_presses_work # when one question was answered to ask this one
    within("dialog.dialog--confirm[open]") do
      assert_text text if text
      click_on with
    end
    assert_no_selector "dialog.dialog--confirm", visible: :all # gone, not only hidden
    assert_presses_work
  end

  # For half a second after a question is answered, the page ignores presses
  # (confirm.js). A test that presses something next waits here first.
  def assert_presses_work = assert_no_selector("html[data-answered]")

  # Sets the clock the page reads from its events: a press after this is no
  # second press of a double click (double_press.js), however soon the test
  # makes it. Lasts until the page is loaded anew.
  def a_moment_later
    page.execute_script(<<~JS)
      window.eventTime ||= Object.getOwnPropertyDescriptor(Event.prototype, "timeStamp").get
      window.eventsAhead = (window.eventsAhead || 0) + 1000
      Object.defineProperty(Event.prototype, "timeStamp", {
        configurable: true, get() { return window.eventTime.call(this) + window.eventsAhead }
      })
    JS
  end

  # A page opened within half a second of a press takes none at first
  # (layouts/shared/_press_script).
  def visit(...)
    super
    assert_presses_work
  end

  # Waits, up to Capybara's wait, until the block is true (layout after a
  # resize, which Chrome finishes on its own time).
  def settled(seconds = Capybara.default_max_wait_time)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
    sleep 0.05 until yield || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
  end

  # The page does not scroll sideways, once its layout has settled after a
  # resize (M15: on macOS it was measured mid-layout).
  def assert_no_sideways_scroll
    overflow = "document.documentElement.scrollWidth - document.documentElement.clientWidth"
    settled { page.evaluate_script(overflow).zero? }
    assert_equal 0, page.evaluate_script(overflow)
  end
end
ApplicationSystemTestCase.include(SystemSignIn)
