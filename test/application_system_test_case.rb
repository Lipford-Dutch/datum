require "test_helper"

# Icon buttons are named by aria-label; let click_on and assert_button find them.
Capybara.enable_aria_label = true

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  # Headless Chrome. CHROME_BIN and CHROMEDRIVER_PATH (set by scripts/accept.sh
  # when a system Chromium exists) stop Selenium from downloading a driver.
  if ENV["CHROMEDRIVER_PATH"].present?
    Selenium::WebDriver::Chrome::Service.driver_path = ENV["CHROMEDRIVER_PATH"]
  end

  driven_by :selenium, using: :headless_chrome, screen_size: [ 1280, 800 ] do |options|
    options.binary = ENV["CHROME_BIN"] if ENV["CHROME_BIN"].present?
    options.add_argument("--no-sandbox") if ENV["CI"]
  end
end
