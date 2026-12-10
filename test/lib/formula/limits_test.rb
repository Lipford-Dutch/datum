require "minitest/autorun"
require_relative "../../../lib/formula"
require "timeout"

class FormulaLimitsTest < Minitest::Test
  FIELDS = [ Formula::Field.new(id: "qty", name: "Qty", type: :number) ].freeze

  def refusal(text)
    Timeout.timeout(5) { Formula.compile(text, fields: FIELDS) }
    flunk "expected the formula to be refused"
  rescue Formula::SyntaxError => error
    error
  end

  def test_a_formula_longer_than_the_limit_is_refused
    assert_equal 10_000, Formula::MAX_LENGTH
    text = "1+" * 5_000 + "1"
    error = refusal(text)
    assert_equal :too_long, error.kind
    assert_equal 10_001, error.position
    assert_equal "The formula is 10001 characters long. The most it can have is 10000.", error.message
    assert_kind_of Formula::Compiled, Formula.compile("1+" * 4_999 + "1", fields: FIELDS)
  end

  def test_a_formula_at_the_length_limit_compiles_and_evaluates_quickly
    text = "{Qty} + " * 1_249 + "1"
    assert_operator text.length, :<=, Formula::MAX_LENGTH
    result = Timeout.timeout(5) { Formula.compile(text, fields: FIELDS).evaluate({ "qty" => 1 }) }
    assert_equal BigDecimal("1250"), result
  end

  def test_deep_nesting_is_refused_instead_of_exhausting_the_stack
    assert_equal 100, Formula::MAX_DEPTH
    [
      "(" * 101 + "1" + ")" * 101,
      "(" * 4_900 + "1" + ")" * 4_900,
      "-" * 9_000 + "1",
      "ABS(" * 1_500 + "1" + ")" * 1_500,
      "(" * 9_999
    ].each do |text|
      error = refusal(text)
      assert_equal :too_deep, error.kind, text[0, 20]
      assert_equal 101, error.position, text[0, 20] unless text.start_with?("ABS")
    end
    error = refusal("ABS(" * 101 + "1" + ")" * 101)
    assert_equal "The formula has too many brackets, functions or minus signs inside each other at position 401. " \
      "The most it can have is 100 levels.", error.message
  end

  def test_nesting_up_to_the_limit_works
    assert_equal BigDecimal("1"), Formula.compile("(" * 100 + "1" + ")" * 100, fields: FIELDS).evaluate({})
    assert_equal BigDecimal("1"), Formula.compile("ABS(" * 100 + "1" + ")" * 100, fields: FIELDS).evaluate({})
    assert_equal BigDecimal("1"), Formula.compile("-" * 100 + "1", fields: FIELDS).evaluate({})
  end

  def test_long_flat_formulas_are_not_limited_by_depth
    text = Array.new(3_000, "1").join("+")
    assert_equal BigDecimal("3000"), Formula.compile(text, fields: FIELDS).evaluate({})
    text = "SUM(#{Array.new(4_000, "1").join(",")})"
    assert_equal BigDecimal("4000"), Formula.compile(text, fields: FIELDS).evaluate({})
  end

  def test_formula_text_cannot_reach_ruby
    [
      "system(\"ls\")", "SEND(1)", "EVAL(\"1\")", "__SEND__(1)", "INSTANCE_EVAL(1)", "OBJECT(1)",
      "KERNEL(1)", "EXIT()", "PUBLIC_SEND(\"x\")", "DEFINE(1)", "CALL(1)", "TABLE(1)", "FETCH(1)"
    ].each do |text|
      assert_equal :unknown_function, refusal(text).kind, text
    end
    [ "`ls`", "1; 2", "{Qty}.send(:x)", "$HOME", "#\{1}", "@x", "1 :: 2" ].each do |text|
      assert_equal :syntax, refusal(text).kind, text
    end
  end

  def test_text_that_cannot_be_read_is_refused
    error = refusal("1 + \"caf\xC3\"".b)
    assert_equal [ :syntax, 9 ], [ error.kind, error.position ]
    assert_equal "There is a character at position 9 that cannot be read. Type it again, or paste the formula as plain text.",
      error.message
    assert_equal :syntax, refusal("1 + \xFF").kind
    assert_equal "caf\u00e9", Formula.compile("\"caf\u00e9\"".b, fields: FIELDS).evaluate({})
    assert_equal BigDecimal("2"), Formula.compile("1 + 1".encode("UTF-16LE"), fields: FIELDS).evaluate({})
  end

  def test_text_that_looks_like_code_stays_text
    assert_equal "\#{`ls`}", Formula.compile("\"\#{`ls`}\"", fields: FIELDS).evaluate({})
    assert_equal "system(\"ls\")", Formula.compile("\"system(\\\"ls\\\")\"", fields: FIELDS).evaluate({})
  end

  NOTES = [ Formula::Field.new(id: "notes", name: "Notes", type: :text) ].freeze

  def noted(text, notes)
    Timeout.timeout(5) { Formula.compile(text, fields: NOTES).evaluate({ "notes" => notes }) }
  end

  def test_text_past_the_limit_is_refused_before_it_is_made
    long = "x" * Formula::MAX_TEXT
    [ ([ "{Notes}" ] * 1_000).join("&"), "CONCAT(#{([ "{Notes}" ] * 1_000).join(",")})", "LEN({Notes} & \"y\")" ].each do |text|
      GC.start
      before = GC.stat(:malloc_increase_bytes)
      error = noted(text, long)
      assert_equal [ :too_long, Formula::Values::TOO_LONG ], [ error.kind, error.message ], text[0, 30]
      assert_operator GC.stat(:malloc_increase_bytes) - before, :<, 5_000_000, text[0, 30]
    end
    assert_equal :too_long, noted("CONCAT({Notes})", [ long, "y" ]).kind, "a list's values together"
    assert_equal long, noted("{Notes} & \"\"", long), "as long as the limit is fine"
    assert_equal long, noted("CONCAT({Notes})", [ long ])
  end

  def test_a_chain_of_joins_reads_like_joins_two_at_a_time
    assert_equal "a1TRUE", noted("\"a\" & 1 & {Notes} & TRUE", nil)
    assert_nil noted("{Notes} & \"\"", nil)
    assert_equal :list, noted("\"a\" & {Notes}", %w[b c]).kind
    assert_equal true, noted("\"a\" & \"b\" = \"AB\"", nil)
  end

  def test_a_formula_doing_too_much_is_stopped_and_iferror_cannot_go_on
    long = "x" * Formula::MAX_TEXT
    heavy = ([ "LEN(LOWER({Notes}))" ] * 400).join("+")
    assert_equal :too_much, noted(heavy, long).kind
    assert_equal :too_much, noted("IFERROR(#{heavy}, 1)", long).kind
    assert_equal BigDecimal(10), noted(([ "LEN({Notes})" ] * 10).join("+"), "x")
  end
end
