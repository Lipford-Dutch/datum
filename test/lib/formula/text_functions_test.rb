require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaTextFunctionsTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "name", name: "Name", type: :text),
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "tags", name: "Tags", type: :multi_select),
    Formula::Field.new(id: "one", name: "One", type: :lookup),
    Formula::Field.new(id: "due", name: "Due", type: :date),
    Formula::Field.new(id: "blank", name: "Empty")
  ].freeze

  ROW = { "name" => "Ada Lovelace", "qty" => 3, "tags" => [ "red", nil, "blue" ], "one" => [ "Solo" ],
          "due" => Date.new(2026, 12, 1) }.freeze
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

  def test_concat
    check [
      [ "CONCAT(\"a\", \"b\", \"c\")", "abc" ],
      [ "CONCAT({Name}, \" x\", {Qty})", "Ada Lovelace x3" ],
      [ "CONCAT(\"Tags: \", {Tags})", "Tags: red, blue" ],
      [ "CONCAT({One}, \"!\")", "Solo!" ],
      [ "CONCAT({Empty}, \"a\")", "a" ],
      [ "CONCAT({Empty})", nil ],
      [ "CONCAT({Due}, \" \", TRUE)", "2026-12-01 TRUE" ],
      [ "CONCAT(\"a\", 1 / 0)", error(:divide_by_zero, "Cannot divide by zero.") ]
    ]
    assert_equal :arguments, refused("CONCAT()")
  end

  def test_len
    check [
      [ "LEN({Name})", BigDecimal("12") ],
      [ "LEN(\"héllo\")", BigDecimal("5") ],
      [ "LEN({Empty})", BigDecimal("0") ],
      [ "LEN({One})", BigDecimal("4") ],
      [ "LEN({Qty})", error(:type, "Qty is a number, not text.") ],
      [ "LEN({Tags})", error(:list, LIST) ]
    ]
    assert_equal :arguments, refused("LEN()")
    assert_equal :arguments, refused("LEN(\"a\", \"b\")")
  end

  def test_lower_upper_and_trim
    check [
      [ "LOWER({Name})", "ada lovelace" ],
      [ "UPPER({Name})", "ADA LOVELACE" ],
      [ "UPPER(\"straße\")", "STRASSE" ],
      [ "TRIM(\"  a   b  \")", "a b" ],
      [ "TRIM(\"   \")", nil ],
      [ "LOWER({Empty})", nil ],
      [ "UPPER({Empty})", nil ],
      [ "TRIM({Empty})", nil ],
      [ "UPPER({One})", "SOLO" ],
      [ "LOWER({Qty})", error(:type, "Qty is a number, not text.") ],
      [ "UPPER({Due})", error(:type, "Due is a date, not text.") ],
      [ "TRIM(TRUE)", error(:type, "TRUE is true or false, not text.") ],
      [ "LOWER({Tags})", error(:list, LIST) ],
      [ "UPPER({Tags})", error(:list, LIST) ],
      [ "TRIM({Tags})", error(:list, LIST) ]
    ]
    %w[LOWER UPPER TRIM].each do |name|
      assert_equal :arguments, refused("#{name}()")
      assert_equal :arguments, refused("#{name}(\"a\", \"b\")")
    end
  end

  def test_left_and_right
    check [
      [ "LEFT({Name}, 3)", "Ada" ],
      [ "LEFT({Name})", "A" ],
      [ "LEFT({Name}, 100)", "Ada Lovelace" ],
      [ "LEFT({Name}, 0)", nil ],
      [ "RIGHT({Name}, 8)", "Lovelace" ],
      [ "RIGHT({Name})", "e" ],
      [ "RIGHT({Name}, 100)", "Ada Lovelace" ],
      [ "RIGHT({Name}, 99999999999999999999999)", "Ada Lovelace" ],
      [ "LEFT({Empty}, 2)", nil ],
      [ "RIGHT({Name}, {Empty})", nil ],
      [ "LEFT({Qty}, 1)", error(:type, "Qty is a number, not text.") ],
      [ "RIGHT({Name}, \"2\")", error(:type, "The text \"2\" is text, not a number.") ],
      [ "LEFT({Name}, 1.5)", error(:argument, "LEFT needs a whole number of characters, not 1.5.") ],
      [ "RIGHT({Name}, -1)", error(:argument, "RIGHT needs 0 or more characters, not -1.") ],
      [ "LEFT({Tags}, 1)", error(:list, LIST) ],
      [ "RIGHT({Tags})", error(:list, LIST) ]
    ]
    %w[LEFT RIGHT].each do |name|
      assert_equal :arguments, refused("#{name}()")
      assert_equal :arguments, refused("#{name}(\"a\", 1, 2)")
    end
  end

  def test_mid
    check [
      [ "MID({Name}, 5, 4)", "Love" ],
      [ "MID({Name}, 1, 3)", "Ada" ],
      [ "MID({Name}, 11, 10)", "ce" ],
      [ "MID({Name}, 50, 2)", nil ],
      [ "MID({Name}, 2, 0)", nil ],
      [ "MID({Empty}, 1, 2)", nil ],
      [ "MID({Name}, {Empty}, 2)", nil ],
      [ "MID({Qty}, 1, 1)", error(:type, "Qty is a number, not text.") ],
      [ "MID({Name}, 0, 1)", error(:argument, "MID needs a start of 1 or more, not 0.") ],
      [ "MID({Name}, 1.5, 1)", error(:argument, "MID needs a whole number for where to start, not 1.5.") ],
      [ "MID({Name}, 1, -2)", error(:argument, "MID needs 0 or more characters, not -2.") ],
      [ "MID({Tags}, 1, 1)", error(:list, LIST) ]
    ]
    assert_equal :arguments, refused("MID(\"a\", 1)")
    assert_equal :arguments, refused("MID(\"a\", 1, 2, 3)")
  end
end
