require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaSyntaxTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "price", name: "Price", type: :number),
    Formula::Field.new(id: "brace", name: "Size {cm}", type: :text),
    Formula::Field.new(id: "slash", name: "In\\Out", type: :text)
  ].freeze

  def evaluate(text, values = {})
    Formula.compile(text, fields: FIELDS).evaluate(values)
  end

  def refusal(text)
    Formula.compile(text, fields: FIELDS)
    flunk "expected #{text.inspect} to be refused"
  rescue Formula::SyntaxError => error
    error
  end

  def test_values_that_parse
    [
      [ "1", BigDecimal("1") ],
      [ "12.50", BigDecimal("12.5") ],
      [ ".5", BigDecimal("0.5") ],
      [ "  7  ", BigDecimal("7") ],
      [ "\"hello\"", "hello" ],
      [ "\"say \\\"hi\\\"\"", "say \"hi\"" ],
      [ "\"back\\\\slash\"", "back\\slash" ],
      [ "\"C:\\temp\"", "C:\\temp" ],
      [ "TRUE", true ],
      [ "false", false ],
      [ "True", true ],
      [ "{Qty}", BigDecimal("3") ],
      [ "{ Qty }", BigDecimal("3") ],
      [ "{Size \\{cm\\}}", "10 x 20" ],
      [ "{In\\\\Out}", "both" ],
      [ "(((1)))", BigDecimal("1") ],
      [ "sum(1, 2)", BigDecimal("3") ],
      [ "Sum(1,2)", BigDecimal("3") ]
    ].each do |text, expected|
      assert_equal expected, evaluate(text, "qty" => 3, "brace" => "10 x 20", "slash" => "both"), text
    end
  end

  def test_precedence
    [
      [ "1 + 2 * 3", BigDecimal("7") ],
      [ "(1 + 2) * 3", BigDecimal("9") ],
      [ "10 - 4 - 3", BigDecimal("3") ],
      [ "12 / 3 / 2", BigDecimal("2") ],
      [ "-2 * 3", BigDecimal("-6") ],
      [ "--2", BigDecimal("2") ],
      [ "2 - -2", BigDecimal("4") ],
      [ "1 + 2 & 3", "33" ],
      [ "1 + 1 = 2", true ],
      [ "\"a\" & \"b\" = \"ab\"", true ],
      [ "2 * 3 > 5", true ]
    ].each do |text, expected|
      assert_equal expected, evaluate(text), text
    end
  end

  def test_syntax_errors_name_the_position
    [
      [ "", 1, "The formula is empty. Write a formula, such as {Qty} * {Price}." ],
      [ "   ", 1, "The formula is empty. Write a formula, such as {Qty} * {Price}." ],
      [ "IF({Qty} > 1, ", 3, "There is a ( at position 3 with no matching )." ],
      [ "(1 + 2", 1, "There is a ( at position 1 with no matching )." ],
      [ "SUM(1, (2 + 3)", 4, "There is a ( at position 4 with no matching )." ],
      [ "1 + 2)", 6, "There is a ) at position 6 with no matching (." ],
      [ ")", 1, "There is a ) at position 1 with no matching (." ],
      [ "1 +", 4, "The formula ends too soon: something is missing after the + at position 3." ],
      [ "-", 2, "The formula ends too soon: something is missing after the - at position 1." ],
      [ "1 + * 2", 5, "There is a * at position 5 where a value should be." ],
      [ "+1", 1, "There is a + at position 1 where a value should be." ],
      [ "()", 2, "There is a ) at position 2 where a value should be." ],
      [ "SUM(1,)", 7, "There is a ) at position 7 where a value should be." ],
      [ "SUM(,1)", 5, "There is a , at position 5 where a value should be." ],
      [ "1, 2", 2, "There is a , at position 2 outside a function's brackets." ],
      [ "(1, 2)", 3, "There is a , at position 3 outside a function's brackets." ],
      [ "{Qty} {Price}", 7,
        "There is {Price} at position 7 right after another value. Put an operator such as + or & between them." ],
      [ "SUM(1 2)", 7, "There is 2 at position 7 right after another value. " \
        "Put an operator such as + or & between them, or a , between a function's values." ],
      [ "\"abc", 1, "The text that starts at position 1 has no closing \". Put a \" at the end of the text." ],
      [ "1 & \"abc\\\"", 5, "The text that starts at position 5 has no closing \". Put a \" at the end of the text." ],
      [ "{Qty * 2", 1, "The field name that starts at position 1 has no closing }. Put a } after the name." ],
      [ "{Qty * {Price}", 1, "The field name that starts at position 1 has no closing }. Put a } after the name." ],
      [ "1 + {}", 5, "There is an empty {} at position 5. Put a field name between the braces." ],
      [ "{  }", 1, "There is an empty {} at position 1. Put a field name between the braces." ],
      [ "1 # 2", 3, "There is a # at position 3 that a formula cannot use." ],
      [ "1.", 2, "There is a . at position 2 that a formula cannot use." ],
      [ "“hi”", 1, "There is a “ at position 1 that a formula cannot use. Use straight double quotes (\") around text." ],
      [ "'hi'", 1, "There is a ' at position 1 that a formula cannot use. Put text in double quotes (\")." ],
      [ "[Qty]", 1, "There is a [ at position 1 that a formula cannot use. Put field names in braces, like {Price}." ],
      [ "1 <> 2", 3, "There is a <> at position 3. Use != for \"not equal to\"." ],
      [ "1 == 1", 3, "There is a == at position 3. Use a single = to compare." ],
      [ "Qty * 2", 1, "Qty at position 1 is not a field or a value. " \
        "Put field names in braces, like {Qty}, and put brackets after a function, like QTY(...)." ],
      [ "1 + SUM", 5, "SUM at position 5 is not a field or a value. " \
        "Put field names in braces, like {SUM}, and put brackets after a function, like SUM(...)." ],
      [ "é + 1", 1, "There is a é at position 1 that a formula cannot use." ],
      [ "\"é\" + #", 7, "There is a # at position 7 that a formula cannot use." ]
    ].each do |text, position, message|
      error = refusal(text)
      assert_equal message, error.message, text
      assert_equal position, error.position, text
      assert_equal :syntax, error.kind, text
    end
  end

  def test_long_text_is_shortened_in_messages
    error = refusal("1 \"#{"x" * 50}\"")
    assert_equal "There is \"xxxxxxxxxxxxxxxxxxxxxxxxxx... at position 3 right after another value. " \
      "Put an operator such as + or & between them.", error.message
  end
end
