require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaRewriteTest < Minitest::Test
  def rewrite(text, renames, reading: "f3")
    Formula::Rewrite.texts(text, renames, reading:)
  end

  def test_a_text_the_formula_compares_with_the_field_becomes_the_new_name
    assert_equal 'IF({f3} = "Closed won", {f2}, 0)', rewrite('IF({f3} = "Won", {f2}, 0)', { "Won" => "Closed won" })
  end

  def test_capitals_do_not_matter_as_they_do_not_when_comparing
    assert_equal '{f3} != "Closed won"', rewrite('{f3} != "won"', { "Won" => "Closed won" })
  end

  def test_every_place_is_changed_and_everything_else_stays_as_written
    text = %(IF(OR({f3}="Won",  {f3} = "Lost"), "Won" & {f1},   "Wonder"))
    assert_equal %(IF(OR({f3}="Done",  {f3} = "Lost"), "Done" & {f1},   "Wonder")), rewrite(text, { "Won" => "Done" })
  end

  def test_a_formula_that_does_not_read_the_field_is_left_alone
    assert_nil rewrite('IF({f1} = "Won", 1, 0)', { "Won" => "Closed won" })
  end

  def test_nothing_to_change_gives_nil
    assert_nil rewrite('IF({f3} = "Lost", 1, 0)', { "Won" => "Closed won" })
    assert_nil rewrite('IF({f3} = "Won", 1, 0)', { "Won" => "WON" })
  end

  def test_two_names_swapped_at_once_swap
    assert_equal '{f3} = "B" & {f3} = "A"', rewrite('{f3} = "A" & {f3} = "B"', { "A" => "B", "B" => "A" })
  end

  def test_quotes_and_backslashes_in_the_new_name_are_escaped
    rewritten = rewrite('{f3} = "Won"', { "Won" => %(Say "yes" \\ no) })
    assert_equal %({f3} = "Say \\"yes\\" \\\\ no"), rewritten
    fields = [ Formula::Field.new(id: "f3", name: "Stage", type: :text) ]
    assert_equal true, Formula.compile(Formula.display(rewritten, fields:), fields:).evaluate({ "f3" => %(Say "yes" \\ no) })
  end

  def test_a_field_named_like_the_text_is_not_touched
    assert_equal '{Won} & {f3} = "Lost"', rewrite('{Won} & {f3} = "Won"', { "Won" => "Lost" })
  end

  def test_a_formula_that_cannot_be_read_raises
    assert_raises(Formula::SyntaxError) { rewrite('{f3} = "Won', { "Won" => "Lost" }) }
  end
end
