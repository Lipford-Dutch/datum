require "application_system_test_case"

# The logo in a browser: drawn in the tokens' colors, light and dark, so a
# dark theme shows the on-dark version; the header's mark is 22px.
class LogoSystemTest < ApplicationSystemTestCase
  teardown { page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: []) }

  test "the sign-in logo takes the theme's brand and ink; the header's mark is 22px in brand" do
    { light: "light", dark: "dark" }.each do |theme, scheme|
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-color-scheme", value: scheme } ])
      visit new_session_path
      assert_equal rgb(Tokens.color("brand", theme)), fill(".signed-out__wordmark .logo__mark"), "the mark in #{theme}"
      assert_equal rgb(Tokens.color("ink", theme)), fill(".signed-out__wordmark .logo__word"), "the word in #{theme}"
    end

    sign_in_as members(:editor)
    mark = find("header .wordmark .logo--mark", visible: :all)
    assert_equal [ 22, 22 ], page.evaluate_script("(r => [ Math.round(r.width), Math.round(r.height) ])(arguments[0].getBoundingClientRect())", mark)
    assert_equal rgb(Tokens.color("brand", :dark)), fill("header .wordmark .logo__mark")
  end

  private
    def fill(selector) = page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).fill")

    def rgb(hex) = "rgb(#{hex.delete("#").scan(/../).map { it.to_i(16) }.join(", ")})"
end
