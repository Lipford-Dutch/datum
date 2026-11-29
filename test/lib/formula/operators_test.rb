require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaOperatorsTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "price", name: "Price", type: :number),
    Formula::Field.new(id: "name", name: "Name", type: :text),
    Formula::Field.new(id: "due", name: "Due", type: :date),
    Formula::Field.new(id: "at", name: "Created", type: :created_time),
    Formula::Field.new(id: "done", name: "Done", type: :checkbox),
    Formula::Field.new(id: "tags", name: "Tags", type: :multi_select)
  ].freeze

  ROW = {
    "qty" => 3, "price" => BigDecimal("2.50"), "name" => "Ada", "due" => Date.new(2026, 12, 1),
    "at" => Time.utc(2026, 11, 29, 14, 2), "done" => true, "tags" => [ "red", "blue" ]
  }.freeze

  def evaluate(text, values = ROW)
    Formula.compile(text, fields: FIELDS).evaluate(values)
  end

  def check(table, values = ROW)
    table.each do |text, expected|
      actual = evaluate(text, values)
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

  def test_arithmetic_is_exact
    check [
      [ "{Qty} * {Price}", BigDecimal("7.5") ],
      [ "0.1 + 0.2", BigDecimal("0.3") ],
      [ "0.1 + 0.2 = 0.3", true ],
      [ "{Price} - 3", BigDecimal("-0.5") ],
      [ "10 / 4", BigDecimal("2.5") ],
      [ "-{Qty}", BigDecimal("-3") ],
      [ "0 * -1", BigDecimal("0") ],
      [ "1.10 * 3", BigDecimal("3.3") ],
      [ "123456789012345678901234567890 + 1", BigDecimal("123456789012345678901234567891") ]
    ]
    assert_equal "0", evaluate("0 * -1").to_s("F").delete_suffix(".0")
  end

  def test_division_keeps_twenty_significant_digits
    check [
      [ "1 / 3", BigDecimal("0.33333333333333333333") ],
      [ "2 / 3", BigDecimal("0.66666666666666666667") ],
      [ "100 / 3", BigDecimal("33.333333333333333333") ],
      [ "-2 / 3", BigDecimal("-0.66666666666666666667") ]
    ]
  end

  def test_blank_gives_blank
    blank = {}
    check [
      [ "{Qty} * {Price}", nil ],
      [ "{Qty} + 1", nil ],
      [ "1 - {Qty}", nil ],
      [ "{Qty} / 2", nil ],
      [ "2 / {Qty}", nil ],
      [ "-{Qty}", nil ],
      [ "{Qty} > 1", nil ],
      [ "{Name} = \"Ada\"", nil ],
      [ "{Due} < TODAY()", nil ],
      [ "{Done} = TRUE", nil ],
      [ "{Name} & \"!\"", "!" ],
      [ "{Name} & {Name}", nil ],
      [ "\"Qty: \" & {Qty}", "Qty: " ]
    ], blank
  end

  def test_join_turns_values_into_text
    check [
      [ "{Name} & \" has \" & {Qty}", "Ada has 3" ],
      [ "\"Price \" & {Price}", "Price 2.5" ],
      [ "1 & 2", "12" ],
      [ "\"\" & 0.10", "0.1" ],
      [ "\"Due \" & {Due}", "Due 2026-12-01" ],
      [ "\"At \" & {Created}", "At 2026-11-29 14:02" ],
      [ "{Done} & \"\"", "TRUE" ],
      [ "\"\" & \"\"", nil ]
    ]
  end

  def test_comparisons
    check [
      [ "{Qty} = 3", true ],
      [ "{Qty} != 3", false ],
      [ "{Qty} < 3", false ],
      [ "{Qty} <= 3", true ],
      [ "{Qty} > 2.99", true ],
      [ "{Qty} >= 4", false ],
      [ "{Name} = \"ada\"", true ],
      [ "{Name} != \"ADA\"", false ],
      [ "\"apple\" < \"Banana\"", true ],
      [ "{Due} > DATEADD(TODAY(), -1000, \"days\")", true ],
      [ "{Created} < NOW()", true ],
      [ "{Done} = TRUE", true ],
      [ "{Done} != FALSE", true ],
      [ "1 < 2 = TRUE", true ]
    ]
  end

  def test_no_silent_type_changes
    check [
      [ "{Name} + 1", error(:type, "Name is text, not a number.") ],
      [ "1 + {Name}", error(:type, "Name is text, not a number.") ],
      [ "\"5\" * 2", error(:type, "The text \"5\" is text, not a number.") ],
      [ "{Done} + 1", error(:type, "Done is true or false, not a number.") ],
      [ "-{Name}", error(:type, "Name is text, not a number.") ],
      [ "{Due} + 1", error(:type, "Due is a date, not a number. Use DATEADD or DATEDIF to work with dates.") ],
      [ "{Created} - 1", error(:type, "Created is a date and time, not a number. Use DATEADD or DATEDIF to work with dates.") ],
      [ "{Due} = 3", error(:type, "Due is a date and the number 3 is a number, so they cannot be compared.") ],
      [ "{Qty} = \"3\"", error(:type, "Qty is a number and the text \"3\" is text, so they cannot be compared.") ],
      [ "{Due} < {Created}", error(:type, "Due is a date and Created is a date and time, so they cannot be compared.") ],
      [ "{Done} > FALSE", error(:type, "TRUE and FALSE can only be compared with = or !=, not >.") ],
      [ "(1 + 2) * \"x\"", error(:type, "The text \"x\" is text, not a number.") ],
      [ "1 + 2 + \"x\"", error(:type, "The text \"x\" is text, not a number.") ],
      [ "(1 < 2) + 1", error(:type, "The result of the < at position 4 is true or false, not a number.") ],
      [ "1 < 2 < 3", error(:type, "The result of the < at position 3 is true or false and the number 3 is a number, " \
        "so they cannot be compared.") ],
      [ "LEN(\"ab\") & 1 + TRUE", error(:type, "TRUE is true or false, not a number.") ],
      [ "ABS(\"x\" & \"y\")", error(:type, "The result of the & at position 9 is text, not a number.") ],
      [ "ROUND(\"a\") + 1", error(:type, "The text \"a\" is text, not a number.") ],
      [ "-(\"a\" & \"b\") ", error(:type, "The result of the & at position 7 is text, not a number.") ],
      [ "-UPPER(\"a\")", error(:type, "The result of UPPER at position 2 is text, not a number.") ]
    ]
  end

  def test_divide_by_zero
    check [
      [ "{Qty} / 0", error(:divide_by_zero, "Cannot divide by zero.") ],
      [ "{Qty} / {Price}", error(:divide_by_zero, "Cannot divide by zero: Price is 0.") ],
      [ "1 / (2 - 2)", error(:divide_by_zero, "Cannot divide by zero.") ]
    ], ROW.merge("price" => 0)
  end

  def test_lists_of_one_value_stand_for_that_value
    check [
      [ "{Tags} & \"!\"", "red!" ],
      [ "{Tags} = \"RED\"", true ],
      [ "{Qty} * 2", BigDecimal("8") ]
    ], ROW.merge("tags" => [ "red" ], "qty" => [ 4 ])
    check [ [ "{Qty} + 1", nil ], [ "{Tags} & \"!\"", "!" ] ], "qty" => [], "tags" => [ nil, "" ]
  end

  def test_a_longer_list_where_one_value_is_needed_is_an_error
    message = "Tags has 2 values where one is needed. Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one."
    check [
      [ "{Tags} & \"!\"", error(:list, message) ],
      [ "{Tags} = \"red\"", error(:list, message) ],
      [ "{Tags} + 1", error(:list, message) ],
      [ "-{Tags}", error(:list, message) ]
    ]
  end

  def test_an_error_inside_a_value_comes_before_the_operator_checks_it
    check [
      [ "{Name} * (1 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ],
      [ "(1 / 0) * {Name}", error(:divide_by_zero, "Cannot divide by zero.") ],
      [ "{Name} * 2 + 1 / 0", error(:type, "Name is text, not a number.") ]
    ]
  end
end
