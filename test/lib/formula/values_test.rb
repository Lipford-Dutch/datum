require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaValuesTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "x", name: "Amount"),
    Formula::Field.new(id: "y", name: "Other")
  ].freeze

  def evaluate(text, values)
    Formula.compile(text, fields: FIELDS).evaluate(values)
  end

  def test_row_values_are_read_by_their_ruby_class
    [
      [ 3, BigDecimal("3") ],
      [ 2.5, BigDecimal("2.5") ],
      [ 0.1, BigDecimal("0.1") ],
      [ BigDecimal("1.25"), BigDecimal("1.25") ],
      [ BigDecimal("-0"), BigDecimal("0") ],
      [ "text", "text" ],
      [ "", nil ],
      [ nil, nil ],
      [ true, true ],
      [ false, false ],
      [ Date.new(2026, 1, 31), Date.new(2026, 1, 31) ],
      [ Time.utc(2026, 1, 31, 9, 30), Time.utc(2026, 1, 31, 9, 30) ],
      [ DateTime.new(2026, 1, 31, 9, 30), Time.utc(2026, 1, 31, 9, 30) ],
      [ [ 1, "", nil, "a" ], [ BigDecimal("1"), "a" ] ],
      [ [ [ 1, 2 ], [ 3 ] ], [ BigDecimal("1"), BigDecimal("2"), BigDecimal("3") ] ],
      [ [], [] ]
    ].each do |raw, expected|
      actual = evaluate("{Amount}", { "x" => raw })
      expected.nil? ? assert_nil(actual, raw.inspect) : assert_equal(expected, actual, raw.inspect)
    end
  end

  def test_floats_are_read_as_written_not_as_binary_fractions
    assert_equal BigDecimal("0.3"), evaluate("{Amount} + {Other}", { "x" => 0.1, "y" => 0.2 })
    assert_kind_of BigDecimal, evaluate("{Amount} * 1", { "x" => 0.1 })
  end

  def test_values_a_formula_cannot_read_are_errors_naming_the_field
    [
      [ Float::NAN, "Amount holds a number that a formula cannot read." ],
      [ Float::INFINITY, "Amount holds a number that a formula cannot read." ],
      [ BigDecimal("NaN"), "Amount holds a number that a formula cannot read." ],
      [ { "a" => 1 }, "Amount holds a value that a formula cannot read." ],
      [ :symbol, "Amount holds a value that a formula cannot read." ],
      [ Object.new, "Amount holds a value that a formula cannot read." ],
      [ [ 1, Object.new ], "Amount holds a value that a formula cannot read." ]
    ].each do |raw, message|
      assert_equal Formula::Error.new(:value, message), evaluate("{Amount} + 1", { "x" => raw }), raw.inspect
    end
  end

  def test_a_formula_that_reads_an_error_shows_where_it_came_from
    upstream = Formula::Error.new(:divide_by_zero, "Cannot divide by zero.")
    result = evaluate("{Amount} + 1", { "x" => upstream })
    assert_equal :divide_by_zero, result.kind
    assert_equal "Amount has an error: Cannot divide by zero.", result.message
    again = evaluate("{Other} * 2", { "y" => result })
    assert_equal "Other has an error: Cannot divide by zero.", again.message
    assert_equal result, evaluate("{Amount}", { "x" => [ 1, upstream ] })
  end

  def test_evaluate_never_raises_for_bad_data
    [ nil, {}, { "x" => Object.new }, { "x" => Float::NAN, "y" => [ :a ] } ].each do |values|
      result = evaluate("IF({Amount} > 1, {Other}, {Amount} & {Other})", values)
      assert(result.nil? || result.is_a?(Formula::Error), values.inspect)
    end
  end

  def test_missing_and_unknown_keys_are_blank
    assert_nil evaluate("{Amount} * 2", { "z" => 1 })
    assert_nil evaluate("{Amount} * 2", {})
    assert_nil evaluate("{Amount} * 2", nil)
  end

  def test_errors_are_values_that_compare_by_kind_and_message
    error = Formula::Error.new(:type, "Amount is text, not a number.")
    assert_equal error, Formula::Error.new(:type, "Amount is text, not a number.")
    refute_equal error, Formula::Error.new(:list, "Amount is text, not a number.")
    assert_equal "Error", error.to_s
    assert_equal error, evaluate("{Amount} * 2", { "x" => "five" })
  end

  def test_results_never_hold_empty_text_or_negative_zero
    assert_nil evaluate("\"\"", {})
    assert_nil evaluate("LEFT(\"abc\", 0)", {})
    assert_equal "0", evaluate("{Amount} * -1", { "x" => 0 }).to_s("F").delete_suffix(".0")
    assert_equal [ "a" ], evaluate("{Amount}", { "x" => [ "", "a", nil ] })
  end
end
