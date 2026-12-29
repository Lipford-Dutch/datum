require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaRewriteTest < Minitest::Test
  def rewrite(text, renames, reading: "f3")
    Formula::Rewrite.choices(text, renames, reading:)&.text
  end

  def test_a_text_the_formula_compares_with_the_field_becomes_the_new_name
    assert_equal 'IF({f3} = "Closed won", {f2}, 0)', rewrite('IF({f3} = "Won", {f2}, 0)', { "Won" => "Closed won" })
  end

  def test_capitals_do_not_matter_as_they_do_not_when_comparing
    assert_equal '{f3} != "Closed won"', rewrite('{f3} != "won"', { "Won" => "Closed won" })
  end

  def test_every_comparison_with_the_field_is_changed_and_everything_else_stays_as_written
    text = %(IF(OR({f3}="Won",  "Won" = {f3}, {f3} = "Lost"), "Won" & {f1},   "Wonder"))
    assert_equal %(IF(OR({f3}="Done",  "Done" = {f3}, {f3} = "Lost"), "Won" & {f1},   "Wonder")), rewrite(text, { "Won" => "Done" })
  end

  # #126: a text compared with a part of the field, or with anything but
  # the field itself, is left as written, and the formula is one to check.
  def test_a_text_compared_with_a_function_of_the_field_is_left_as_written_and_to_check
    [ 'IF(MID({f3}, 1, 4) = "Open", 1, 0)', 'IF(LEFT({f3}, 4) = "Open", 1, 0)', 'IF({f1} = "Open", {f3}, 0)' ].each do |text|
      plan = Formula::Rewrite.choices(text, { "Open" => "Closed" }, reading: "f3")
      assert_nil plan.text, text
      assert plan.check, text
    end
  end

  def test_a_text_in_an_if_result_is_left_as_written_and_to_check
    plan = Formula::Rewrite.choices('IF({f3} = "Open", "Open", "Other")', { "Open" => "Closed" }, reading: "f3")
    assert_equal 'IF({f3} = "Closed", "Open", "Other")', plan.text
    assert plan.check, "rewritten, but not wholly"
  end

  def test_a_formula_wholly_rewritten_or_with_nothing_to_rewrite_is_not_to_check
    assert_equal [ 'IF({f3} != "Closed", 1, 0)', false ], Formula::Rewrite.choices('IF({f3} != "Open", 1, 0)', { "Open" => "Closed" }, reading: "f3").to_h.values_at(:text, :check)
    assert_equal [ nil, false ], Formula::Rewrite.choices('IF({f3} = "Lost", 1, 0)', { "Open" => "Closed" }, reading: "f3").to_h.values_at(:text, :check)
    assert_nil Formula::Rewrite.choices('IF({f1} = "Open", 1, 0)', { "Open" => "Closed" }, reading: "f3"), "it does not read the field"
  end

  def test_the_cases_of_a_switch_on_the_field_are_changed_and_its_results_are_not
    text = 'SWITCH({f3}, "Open", "Open now", "Won", 1, "Open")'
    plan = Formula::Rewrite.choices(text, { "Open" => "Closed" }, reading: "f3")
    assert_equal 'SWITCH({f3}, "Closed", "Open now", "Won", 1, "Open")', plan.text
    assert plan.check, "its last result is the old name, left as written"
    assert_equal [ 'SWITCH({f3}, "Closed", 1, 0)', false ], Formula::Rewrite.choices('SWITCH({f3}, "Open", 1, 0)', { "Open" => "Closed" }, reading: "f3").to_h.values_at(:text, :check)
  end

  def test_two_names_swapped_at_once_swap_on_both_sides_and_a_part_is_to_check
    plan = Formula::Rewrite.choices('IF(AND("A" = {f3}, {f3} != "B", LEFT({f3}, 1) = "A"), 1, 0)', { "A" => "B", "B" => "A" }, reading: "f3")
    assert_equal 'IF(AND("B" = {f3}, {f3} != "A", LEFT({f3}, 1) = "A"), 1, 0)', plan.text
    assert plan.check
  end

  def test_a_formula_that_does_not_read_the_field_is_left_alone
    assert_nil rewrite('IF({f1} = "Won", 1, 0)', { "Won" => "Closed won" })
  end

  def test_nothing_to_change_gives_nil
    assert_nil rewrite('IF({f3} = "Lost", 1, 0)', { "Won" => "Closed won" })
    assert_nil rewrite('IF({f3} = "Won", 1, 0)', { "Won" => "WON" })
  end

  def test_two_names_swapped_at_once_swap
    assert_equal 'OR({f3} = "B", {f3} = "A")', rewrite('OR({f3} = "A", {f3} = "B")', { "A" => "B", "B" => "A" })
  end

  def test_quotes_and_backslashes_in_the_new_name_are_escaped
    rewritten = rewrite('{f3} = "Won"', { "Won" => %(Say "yes" \\ no) })
    assert_equal %({f3} = "Say \\"yes\\" \\\\ no"), rewritten
    fields = [ Formula::Field.new(id: "f3", name: "Stage", type: :text) ]
    assert_equal true, Formula.compile(Formula.display(rewritten, fields:), fields:).evaluate({ "f3" => %(Say "yes" \\ no) })
  end

  def test_a_field_named_like_the_text_is_not_touched
    assert_equal 'AND({Won} = "Won", {f3} = "Lost")', rewrite('AND({Won} = "Won", {f3} = "Won")', { "Won" => "Lost" })
  end

  def test_a_formula_that_cannot_be_read_raises
    assert_raises(Formula::SyntaxError) { rewrite('{f3} = "Won', { "Won" => "Lost" }) }
  end
end
