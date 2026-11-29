require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaNumberFunctionsTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "costs", name: "Costs", type: :lookup),
    Formula::Field.new(id: "dates", name: "Dates", type: :lookup),
    Formula::Field.new(id: "tags", name: "Tags", type: :multi_select),
    Formula::Field.new(id: "name", name: "Name", type: :text),
    Formula::Field.new(id: "blank", name: "Empty")
  ].freeze

  ROW = {
    "qty" => 3, "costs" => [ 10, nil, BigDecimal("2.5"), "" ], "tags" => %w[a b], "name" => "Ada",
    "dates" => [ Date.new(2026, 3, 1), Date.new(2025, 12, 24) ]
  }.freeze

  def check(table, values = ROW)
    table.each do |text, expected|
      actual = Formula.compile(text, fields: FIELDS).evaluate(values)
      if expected.nil?
        assert_nil actual, text
      else
        assert_equal expected, actual, text
        assert_kind_of BigDecimal, actual, text if expected.is_a?(Numeric)
      end
    end
  end

  def error(kind, message)
    Formula::Error.new(kind, message)
  end

  def refused(text)
    assert_raises(Formula::SyntaxError, text) { Formula.compile(text, fields: FIELDS) }.kind
  end

  def d(text)
    BigDecimal(text)
  end

  def test_sum
    check [
      [ "SUM(1, 2, 3)", d("6") ],
      [ "SUM({Costs})", d("12.5") ],
      [ "SUM({Costs}, {Qty}, 0.5)", d("16") ],
      [ "SUM({Empty})", d("0") ],
      [ "SUM({Empty}, {Qty})", d("3") ],
      [ "SUM(0.1, 0.2)", d("0.3") ],
      [ "SUM({Tags})", error(:type, "Tags has a value that is text, not a number.") ],
      [ "SUM({Name}, 1)", error(:type, "Name is text, not a number.") ],
      [ "SUM(1, TRUE)", error(:type, "TRUE is true or false, not a number.") ],
      [ "SUM(1, 1 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ]
    ]
    assert_equal :arguments, refused("SUM()")
  end

  def test_average
    check [
      [ "AVERAGE(1, 2)", d("1.5") ],
      [ "AVERAGE({Costs})", d("6.25") ],
      [ "AVERAGE(1, 2, 2)", d("1.6666666666666666667") ],
      [ "AVERAGE({Empty}, 4)", d("4") ],
      [ "AVERAGE({Empty})", nil ],
      [ "AVERAGE({Tags})", error(:type, "Tags has a value that is text, not a number.") ],
      [ "AVERAGE(\"1\")", error(:type, "The text \"1\" is text, not a number.") ]
    ]
    assert_equal :arguments, refused("AVERAGE()")
  end

  def test_min_and_max
    check [
      [ "MIN(3, 1, 2)", d("1") ],
      [ "MAX(3, 1, 2)", d("3") ],
      [ "MIN({Costs}, {Qty})", d("2.5") ],
      [ "MAX({Costs}, {Qty})", d("10") ],
      [ "MIN({Dates})", Date.new(2025, 12, 24) ],
      [ "MAX({Dates})", Date.new(2026, 3, 1) ],
      [ "MIN({Empty})", nil ],
      [ "MAX({Empty}, -1)", d("-1") ],
      [ "MIN({Tags})", error(:type, "Tags has a value that is text, not a number or a date.") ],
      [ "MAX(1, {Name})", error(:type, "Name is text, not a number.") ],
      [ "MIN({Dates}, 1)", error(:type, "The number 1 is a number, not a date.") ],
      [ "MAX(TRUE)", error(:type, "TRUE is true or false, not a number or a date.") ]
    ]
    assert_equal :arguments, refused("MIN()")
    assert_equal :arguments, refused("MAX()")
  end

  def test_count
    check [
      [ "COUNT({Costs})", d("2") ],
      [ "COUNT({Tags}, {Name}, {Empty})", d("3") ],
      [ "COUNT({Empty})", d("0") ],
      [ "COUNT(1, \"a\", TRUE, TODAY())", d("4") ],
      [ "COUNT(1 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ]
    ]
    assert_equal :arguments, refused("COUNT()")
  end

  def test_round_rounds_half_away_from_zero
    check [
      [ "ROUND(2.5)", d("3") ],
      [ "ROUND(-2.5)", d("-3") ],
      [ "ROUND(2.4)", d("2") ],
      [ "ROUND(1.005, 2)", d("1.01") ],
      [ "ROUND(-1.005, 2)", d("-1.01") ],
      [ "ROUND(1234.5, -2)", d("1200") ],
      [ "ROUND(1250, -2)", d("1300") ],
      [ "ROUND(-0.4)", d("0") ],
      [ "ROUND({Qty} / 7, 3)", d("0.429") ],
      [ "ROUND({Empty}, 2)", nil ],
      [ "ROUND(1.5, {Empty})", nil ],
      [ "ROUND({Name})", error(:type, "Name is text, not a number.") ],
      [ "ROUND(1.5, 0.5)", error(:argument, "ROUND needs a whole number of places, not 0.5.") ],
      [ "ROUND(1.5, 101)", error(:argument, "ROUND can round to at most 100 places, not 101.") ],
      [ "ROUND({Tags})", error(:list, "Tags has 2 values where one is needed. " \
        "Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one.") ]
    ]
    check [ [ "ROUND({Costs}, 1)", d("2.5") ] ], { "costs" => [ BigDecimal("2.54") ] }
    assert_equal :arguments, refused("ROUND()")
    assert_equal :arguments, refused("ROUND(1, 2, 3)")
  end

  def test_roundup_goes_away_from_zero_and_rounddown_towards_it
    check [
      [ "ROUNDUP(2.1)", d("3") ],
      [ "ROUNDUP(-2.1)", d("-3") ],
      [ "ROUNDUP(1.231, 2)", d("1.24") ],
      [ "ROUNDUP(1231, -2)", d("1300") ],
      [ "ROUNDUP(2)", d("2") ],
      [ "ROUNDDOWN(2.9)", d("2") ],
      [ "ROUNDDOWN(-2.9)", d("-2") ],
      [ "ROUNDDOWN(1.239, 2)", d("1.23") ],
      [ "ROUNDDOWN(1299, -2)", d("1200") ],
      [ "ROUNDUP({Empty})", nil ],
      [ "ROUNDDOWN({Empty}, 1)", nil ],
      [ "ROUNDUP(\"2\")", error(:type, "The text \"2\" is text, not a number.") ],
      [ "ROUNDDOWN(1, 1.5)", error(:argument, "ROUNDDOWN needs a whole number of places, not 1.5.") ],
      [ "ROUNDUP({Tags})", error(:list, "Tags has 2 values where one is needed. " \
        "Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one.") ]
    ]
    assert_equal :arguments, refused("ROUNDUP()")
    assert_equal :arguments, refused("ROUNDDOWN(1, 2, 3)")
  end

  def test_abs
    check [
      [ "ABS(-2.5)", d("2.5") ],
      [ "ABS(4)", d("4") ],
      [ "ABS({Empty})", nil ],
      [ "ABS({Name})", error(:type, "Name is text, not a number.") ],
      [ "ABS({Tags})", error(:list, "Tags has 2 values where one is needed. " \
        "Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one.") ]
    ]
    check [ [ "ABS({Costs})", d("7") ] ], { "costs" => [ -7 ] }
    assert_equal :arguments, refused("ABS()")
    assert_equal :arguments, refused("ABS(1, 2)")
  end
end
