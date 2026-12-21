require "test_helper"

# #100: the keyboard shortcuts are listed once (config/shortcuts.yml); the
# Help sheet shows them and the guide's page repeats every one, so the two
# cannot drift.
class ShortcutsTest < ActiveSupport::TestCase
  GUIDE = Rails.root.join("docs/guide/shortcuts.md")

  test "every group and shortcut is in the guide's page, as the sheet shows it" do
    guide = GUIDE.read
    assert_operator Shortcuts.groups.size, :>=, 6
    Shortcuts.groups.each do |group|
      assert_includes guide, "## #{group.name}\n", "the guide has a heading for #{group.name}"
      group.shortcuts.each do |shortcut|
        assert_includes guide, shortcut.markdown, "the guide lists #{shortcut.does.inspect}"
      end
    end
  end

  test "keys read as on the keyboard: Mod is Cmd on a Mac and Ctrl elsewhere" do
    find = Shortcuts.groups.flat_map(&:shortcuts).find { it.does.start_with?("Find in this table") }
    assert_equal "| ++ctrl+f++ (on a Mac: ++cmd+f++) | #{find.does} |", find.markdown
    redo_y = Shortcuts.groups.flat_map(&:shortcuts).find { it.combos.any? { |combo| combo.keys == "Ctrl+Y" } }
    assert_not redo_y.combos.find { it.keys == "Ctrl+Y" }.mac?
    assert_equal "| ++ctrl+shift+z++ ++ctrl+y++ (on a Mac: ++cmd+shift+z++) | Redo |", redo_y.markdown
  end

  test "a key the guide's markdown cannot name is refused" do
    assert_raises(ArgumentError) { Shortcuts::Combo.new("Ctrl+Hyper").markdown }
  end
end
