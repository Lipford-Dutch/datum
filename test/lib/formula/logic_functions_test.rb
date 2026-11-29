require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaLogicFunctionsTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "status", name: "Status", type: :single_select),
    Formula::Field.new(id: "done", name: "Done", type: :checkbox),
    Formula::Field.new(id: "tags", name: "Tags", type: :multi_select),
    Formula::Field.new(id: "one", name: "One", type: :lookup),
    Formula::Field.new(id: "blank", name: "Empty")
  ].freeze

  ROW = { "qty" => 3, "status" => "Open", "done" => true, "tags" => %w[a b], "one" => [ false ] }.freeze
  LIST = "Tags has 2 values where one is needed. Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one."

  def check(table, values = ROW)
    table.each do |text, expected|
      actual = Formula.compile(text, fields: FIELDS).evaluate(values)
      expected.nil? ? assert_nil(actual, text) : assert_equal(expected, actual, text)
    end
  end

  def error(kind, message)
    Formula::Error.new(kind, message)
  end

  def refused(text)
    assert_raises(Formula::SyntaxError, text) { Formula.compile(text, fields: FIELDS) }.kind
  end

  def test_if
    check [
      [ "IF({Done}, \"yes\", \"no\")", "yes" ],
      [ "IF(NOT({Done}), \"yes\", \"no\")", "no" ],
      [ "IF({Qty} > 5, \"big\")", nil ],
      [ "IF({Qty} > 1, \"big\")", "big" ],
      [ "IF({Empty}, \"yes\", \"no\")", "no" ],
      [ "IF({Qty} > {Empty}, \"yes\", \"no\")", "no" ],
      [ "IF({One}, \"yes\", \"no\")", "no" ],
      [ "IF({Done}, 1, 1 / 0)", BigDecimal("1") ],
      [ "IF({Done}, 1 / 0, 1)", error(:divide_by_zero, "Cannot divide by zero.") ],
      [ "IF({Qty}, 1, 2)", error(:type, "Qty is a number, not true or false.") ],
      [ "IF({Status}, 1, 2)", error(:type, "Status is text, not true or false.") ],
      [ "IF({Tags}, 1, 2)", error(:list, LIST) ],
      [ "IF({Done}, {Tags}, 2)", %w[a b] ]
    ]
    assert_equal :arguments, refused("IF(TRUE)")
    assert_equal :arguments, refused("IF(TRUE, 1, 2, 3)")
  end

  def test_and_or_not
    check [
      [ "AND(TRUE, TRUE)", true ],
      [ "AND(TRUE, FALSE)", false ],
      [ "AND({Done}, {Qty} > 2, {Status} = \"open\")", true ],
      [ "AND({Done}, {Empty})", false ],
      [ "AND({One})", false ],
      [ "AND(TRUE, 1)", error(:type, "The number 1 is a number, not true or false.") ],
      [ "AND({Tags})", error(:list, LIST) ],
      [ "OR(FALSE, FALSE)", false ],
      [ "OR(FALSE, {Done})", true ],
      [ "OR({Empty})", false ],
      [ "OR(TRUE, \"x\")", error(:type, "The text \"x\" is text, not true or false.") ],
      [ "OR({Tags}, TRUE)", error(:list, LIST) ],
      [ "NOT(TRUE)", false ],
      [ "NOT({Empty})", true ],
      [ "NOT({One})", true ],
      [ "NOT({Qty})", error(:type, "Qty is a number, not true or false.") ],
      [ "NOT({Tags})", error(:list, LIST) ]
    ]
    assert_equal :arguments, refused("AND()")
    assert_equal :arguments, refused("OR()")
    assert_equal :arguments, refused("NOT()")
    assert_equal :arguments, refused("NOT(TRUE, TRUE)")
  end

  def test_switch
    check [
      [ "SWITCH({Status}, \"Open\", 1, \"Closed\", 2)", BigDecimal("1") ],
      [ "SWITCH({Status}, \"closed\", 1, \"open\", 2)", BigDecimal("2") ],
      [ "SWITCH({Status}, \"Closed\", 1, \"Other\", 2)", nil ],
      [ "SWITCH({Status}, \"Closed\", 1, 0)", BigDecimal("0") ],
      [ "SWITCH({Empty}, \"Closed\", 1, \"none\")", "none" ],
      [ "SWITCH({Qty}, 1, \"one\", 3, \"three\")", "three" ],
      [ "SWITCH({Qty}, 3, \"three\", 1 / 0, \"never\")", "three" ],
      [ "SWITCH({Status}, \"Open\", \"first\", \"Open\", \"second\")", "first" ],
      [ "SWITCH({Qty}, \"3\", 1, 2)", error(:type, "Qty is a number and the text \"3\" is text, so they cannot be compared.") ],
      [ "SWITCH({Tags}, \"a\", 1)", error(:list, LIST) ],
      [ "SWITCH({One}, FALSE, \"no\", \"yes\")", "no" ]
    ]
    assert_equal :arguments, refused("SWITCH(1, 2)")
  end

  def test_iferror
    check [
      [ "IFERROR(1 / 0, 0)", BigDecimal("0") ],
      [ "IFERROR({Qty} / 2, 0)", BigDecimal("1.5") ],
      [ "IFERROR({Status} + 1, \"bad\")", "bad" ],
      [ "IFERROR({Tags} & \"\", \"many\")", "many" ],
      [ "IFERROR({Empty}, 1)", nil ],
      [ "IFERROR(1 / 0, 2 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ],
      [ "IFERROR({Tags}, 1)", %w[a b] ]
    ]
    check [ [ "IFERROR({Qty} * 2, -1)", BigDecimal("-1") ] ], { "qty" => Formula::Error.new(:type, "broken") }
    assert_equal :arguments, refused("IFERROR(1)")
    assert_equal :arguments, refused("IFERROR(1, 2, 3)")
  end

  def test_isblank
    check [
      [ "ISBLANK({Empty})", true ],
      [ "ISBLANK({Qty})", false ],
      [ "ISBLANK(\"\")", true ],
      [ "ISBLANK(\"a\")", false ],
      [ "ISBLANK({Tags})", false ],
      [ "ISBLANK({Qty} * {Empty})", true ],
      [ "ISBLANK(1 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ]
    ]
    check [ [ "ISBLANK({Tags})", true ], [ "ISBLANK({One})", true ] ], { "tags" => [], "one" => [ nil, "" ] }
    check [ [ "ISBLANK({Status})", true ] ], { "status" => "" }
    assert_equal :arguments, refused("ISBLANK()")
    assert_equal :arguments, refused("ISBLANK(1, 2)")
  end
end
