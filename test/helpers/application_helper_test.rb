require "test_helper"

class ApplicationHelperTest < ActionView::TestCase
  test "a button that asks first comes disabled, wherever its question is written" do
    [ { form: { data: { turbo_confirm: "Sure?" } } }, { data: { turbo_confirm: "Sure?" } } ].each do |asking|
      [ button_to("Delete", "/thing", asking), button_to("/thing", asking) { "Delete" } ].each do |html|
        assert_select fragment(html), "button[disabled][autocomplete=off][data-controller=asks]", text: "Delete"
        assert_select fragment(html), "[data-turbo-confirm='Sure?']", count: 1
      end
    end
  end

  test "a button with no question is left on" do
    [ {}, { form: { data: { turbo_confirm: nil } } } ].each do |plain|
      assert_select fragment(button_to("Save", "/thing", plain)), "button:not([disabled]):not([data-controller])"
      assert_select fragment(button_to("Save", "/thing", plain)), "[data-turbo-confirm]", count: 0
    end
  end

  # A link, a form's own submit button or plain HTML would act before the
  # script that asks is there; button_to waits for it.
  test "every question in the app is written on a button_to" do
    known = %w[app/helpers/application_helper.rb app/javascript/application.js app/javascript/confirm.js]
    files = Dir.glob("{app,lib}/**/*.{erb,rb,js}", base: Rails.root) - known
    elsewhere = files.select do |file|
      Rails.root.join(file).read
        .gsub(/<%=\s*button_to\b.*?%>/m) { |button| button.gsub(/\bturbo_confirm(_label)?: /, "") }
        .match?(/turbo[-_]?confirm/i)
    end
    assert_empty elsewhere, "ask with button_to and turbo_confirm:, as the other buttons do"
  end

  private
    def fragment(html) = Nokogiri::HTML5.fragment(html)
end
