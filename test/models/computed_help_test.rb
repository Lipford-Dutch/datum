require "test_helper"

# The formula editor's one-line help comes from docs/FORMULAS.md, the file
# the engine's docs test checks, so the two never say different things.
class ComputedHelpTest < ActiveSupport::TestCase
  DOC = File.read(Rails.root.join("docs/FORMULAS.md"))

  test "every function has help, and each is the first sentence of its section in the reference" do
    assert_equal Formula.functions, Computed::Help.functions.keys.sort
    Formula.functions.each do |name|
      section = DOC[/^### #{name}\n\n(.+?)(?:\n\n|\z)/m, 1].gsub(/\s*\n\s*/, " ").delete("`")
      help = Computed::Help.for(name)
      assert section.start_with?(help), "#{name}: #{help.inspect}"
      assert help.start_with?("#{name}("), name
      assert help.end_with?("."), name
    end
  end

  test "the help reads as the reference does" do
    assert_equal "IF(condition, value if true, value if false) gives the second value when the condition is TRUE and the third otherwise.",
      Computed::Help.for("if")
  end
end
