require "test_helper"

# #100: Help in the account menu, for every member: the docs, the keyboard
# shortcuts sheet and datum's version.
class HelpMenuTest < ActionDispatch::IntegrationTest
  test "every member has the docs, the shortcuts sheet and the version" do
    %i[owner editor viewer].each do |role|
      sign_in_as members(role)
      get root_path
      assert_select ".header-menu a.menu__item[href=?][target=_blank][rel~=noopener]", Datum.docs_url, text: /Docs/
      assert_select ".header-menu button.menu__item[data-action~='help#open']", "Keyboard shortcuts"
      assert_select ".header-menu", text: /datum #{Regexp.escape(Datum::VERSION)}/
      assert_select "dialog#help-sheet[aria-labelledby=help-sheet-title]" do
        assert_select "h2#help-sheet-title", "Keyboard shortcuts"
        Shortcuts.groups.each { |group| assert_select "h3", group.name }
        assert_select "kbd[data-mac=Cmd]", minimum: 1
      end
      sign_out
    end
  end

  test "an install with docs of its own sends Help there" do
    with_env("DATUM_DOCS_URL" => "https://wiki.example.com/datum/") do
      sign_in_as members(:viewer)
      get root_path
      assert_select "a[href='https://wiki.example.com/datum/']", text: /Docs/
    end
  end

  private
    def with_env(values)
      saved = values.keys.to_h { [ it, ENV[it] ] }
      values.each { |name, value| ENV[name] = value }
      yield
    ensure
      saved.each { |name, value| ENV[name] = value }
    end
end
