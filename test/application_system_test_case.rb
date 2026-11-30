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

# Icon buttons are named by aria-label; let click_on and assert_button find them.
Capybara.enable_aria_label = true

# Saves, uploads and live updates wait on the server; a busy machine (several
# worktrees testing at once) can take longer than Capybara's 2 seconds.
Capybara.default_max_wait_time = 10

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # System tests run in two processes, each driving its own Chrome against its
  # own server and database. Rails' default, a worker per processor, would
  # start a Chrome per processor, and on a busy machine a worker hangs and
  # the run never ends. They wait on the browser, not the processor, so two
  # halve the run (M15: about 250 s to about 130 s) at little cost.
  parallelize(workers: 2)

  # The sign-in rate limits count in the cache; start every test from zero.
  setup { Rails.cache.clear }

  # Headless Chrome. CHROME_BIN and CHROMEDRIVER_PATH (set by scripts/accept.sh
  # when a system Chromium exists) stop Selenium from downloading a driver.
  if ENV["CHROMEDRIVER_PATH"].present?
    Selenium::WebDriver::Chrome::Service.driver_path = ENV["CHROMEDRIVER_PATH"]
  end

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 800 ] do |options|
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

# Signing in through the real form.
module SystemSignIn
  def sign_in_as(member, password: SessionTestHelper::PASSWORD)
    visit new_session_path
    fill_in "Email", with: member.email
    fill_in "Password", with: password
    click_on "Sign in"
    # The first request of a run also warms the server up (assets, the editor), so allow it longer.
    assert_link "Account", wait: 30
  end

  def assert_no_sideways_scroll
    assert_equal 0, page.evaluate_script("document.documentElement.scrollWidth - document.documentElement.clientWidth")
  end
end
ApplicationSystemTestCase.include(SystemSignIn)
