require "test_helper"

class IconsHelperTest < ActionView::TestCase
  test "inlines a vendored icon, hidden from screen readers" do
    svg = icon("menu")
    assert svg.html_safe?
    assert_match(/\A<svg class="icon" aria-hidden="true" focusable="false"/, svg)
    assert_includes svg, "stroke=\"currentColor\""
  end

  test "refuses a name that is not a vendored icon" do
    assert_raises(ArgumentError) { icon("no-such-icon") }
    assert_raises(ArgumentError) { icon("../fonts/OFL") }
  end
end
