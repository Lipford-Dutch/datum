require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaDateFunctionsTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "due", name: "Due", type: :date),
    Formula::Field.new(id: "start", name: "Start", type: :date),
    Formula::Field.new(id: "at", name: "Created", type: :created_time),
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "dates", name: "Dates", type: :lookup),
    Formula::Field.new(id: "blank", name: "Empty")
  ].freeze

  NOW = Time.utc(2026, 11, 29, 14, 2, 30)
  ROW = { "due" => Date.new(2026, 1, 31), "start" => Date.new(2025, 11, 15), "at" => Time.utc(2026, 3, 31, 9, 30),
          "qty" => 3, "dates" => [ Date.new(2026, 1, 1), Date.new(2026, 2, 1) ] }.freeze
  LIST = "Dates has 2 values where one is needed. Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one."

  def check(table, values = ROW)
    table.each do |text, expected|
      actual = Formula.compile(text, fields: FIELDS).evaluate(values, now: NOW)
      expected.nil? ? assert_nil(actual, text) : assert_equal(expected, actual, text)
      assert_kind_of expected.class, actual, text unless expected.nil? || expected.is_a?(Formula::Error)
    end
  end

  def error(kind, message)
    Formula::Error.new(kind, message)
  end

  def refused(text)
    assert_raises(Formula::SyntaxError, text) { Formula.compile(text, fields: FIELDS) }.kind
  end

  def test_today_and_now_read_the_time_passed_in
    check [
      [ "TODAY()", Date.new(2026, 11, 29) ],
      [ "NOW()", NOW ],
      [ "TODAY() > {Due}", true ],
      [ "YEAR(TODAY())", BigDecimal("2026") ]
    ]
    local = Time.new(2026, 11, 29, 23, 30, 0, "-05:00")
    assert_equal Date.new(2026, 11, 29), Formula.compile("TODAY()", fields: []).evaluate({}, now: local)
    assert_kind_of Time, Formula.compile("NOW()", fields: []).evaluate({})
    assert_equal :arguments, refused("TODAY(1)")
    assert_equal :arguments, refused("NOW(1)")
  end

  def test_dateadd
    check [
      [ "DATEADD({Due}, 1, \"days\")", Date.new(2026, 2, 1) ],
      [ "DATEADD({Due}, -31, \"days\")", Date.new(2025, 12, 31) ],
      [ "DATEADD({Due}, 2, \"weeks\")", Date.new(2026, 2, 14) ],
      [ "DATEADD({Due}, 1, \"months\")", Date.new(2026, 2, 28) ],
      [ "DATEADD(DATEADD({Due}, 1, \"months\"), 1, \"months\")", Date.new(2026, 3, 28) ],
      [ "DATEADD({Due}, 3, \"months\")", Date.new(2026, 4, 30) ],
      [ "DATEADD({Due}, -2, \"months\")", Date.new(2025, 11, 30) ],
      [ "DATEADD({Due}, 25, \"months\")", Date.new(2028, 2, 29) ],
      [ "DATEADD(DATEADD({Due}, 25, \"months\"), 1, \"years\")", Date.new(2029, 2, 28) ],
      [ "DATEADD({Due}, 1, \"Years\")", Date.new(2027, 1, 31) ],
      [ "DATEADD({Due}, 1, \"day\")", Date.new(2026, 2, 1) ],
      [ "DATEADD({Created}, 1, \"days\")", Time.utc(2026, 4, 1, 9, 30) ],
      [ "DATEADD({Created}, 2, \"months\")", Time.utc(2026, 5, 31, 9, 30) ],
      [ "DATEADD({Created}, -1, \"months\")", Time.utc(2026, 2, 28, 9, 30) ],
      [ "DATEADD({Empty}, 1, \"days\")", nil ],
      [ "DATEADD({Due}, {Empty}, \"days\")", nil ],
      [ "DATEADD({Due}, 1, {Empty})", nil ],
      [ "DATEADD({Qty}, 1, \"days\")", error(:type, "Qty is a number, not a date.") ],
      [ "DATEADD({Due}, \"1\", \"days\")", error(:type, "The text \"1\" is text, not a number.") ],
      [ "DATEADD({Due}, 1.5, \"days\")", error(:argument, "DATEADD needs a whole number to add, not 1.5.") ],
      [ "DATEADD({Due}, 1, \"hours\")", error(:argument,
        "DATEADD needs a unit of \"days\", \"weeks\", \"months\" or \"years\", not \"hours\".") ],
      [ "DATEADD({Due}, 1, 1)", error(:type, "The number 1 is a number, not text.") ],
      [ "DATEADD({Due}, 8000, \"years\")", error(:range, "DATEADD would give a date outside the years 1 to 9999.") ],
      [ "DATEADD({Due}, -3000, \"years\")", error(:range, "DATEADD would give a date outside the years 1 to 9999.") ],
      [ "DATEADD({Due}, 99999999999999999999, \"days\")", error(:range,
        "DATEADD would give a date outside the years 1 to 9999.") ],
      [ "DATEADD({Dates}, 1, \"days\")", error(:list, LIST) ]
    ]
    local = Time.new(2026, 1, 31, 8, 15, 0, "+05:30")
    shifted = Formula.compile("DATEADD({Created}, 1, \"months\")", fields: FIELDS).evaluate({ "at" => local })
    assert_equal [ 2026, 2, 28, 8, 15, 19_800 ], [ shifted.year, shifted.month, shifted.day, shifted.hour, shifted.min, shifted.utc_offset ]
    assert_equal :arguments, refused("DATEADD({Due}, 1)")
  end

  def test_datedif
    check [
      [ "DATEDIF({Start}, {Due}, \"days\")", BigDecimal("77") ],
      [ "DATEDIF({Due}, {Start}, \"days\")", BigDecimal("-77") ],
      [ "DATEDIF({Start}, {Due}, \"weeks\")", BigDecimal("11") ],
      [ "DATEDIF({Due}, {Start}, \"weeks\")", BigDecimal("-11") ],
      [ "DATEDIF({Start}, {Due}, \"months\")", BigDecimal("2") ],
      [ "DATEDIF({Due}, {Start}, \"months\")", BigDecimal("-2") ],
      [ "DATEDIF({Due}, DATEADD({Due}, 1, \"months\"), \"months\")", BigDecimal("1") ],
      [ "DATEDIF({Start}, {Due}, \"years\")", BigDecimal("0") ],
      [ "DATEDIF({Start}, TODAY(), \"years\")", BigDecimal("1") ],
      [ "DATEDIF(TODAY(), {Start}, \"years\")", BigDecimal("-1") ],
      [ "DATEDIF({Created}, NOW(), \"days\")", BigDecimal("243") ],
      [ "DATEDIF({Created}, NOW(), \"months\")", BigDecimal("7") ],
      [ "DATEDIF({Due}, {Due}, \"days\")", BigDecimal("0") ],
      [ "DATEDIF({Empty}, {Due}, \"days\")", nil ],
      [ "DATEDIF({Due}, {Empty}, \"days\")", nil ],
      [ "DATEDIF({Due}, {Start}, {Empty})", nil ],
      [ "DATEDIF({Due}, {Created}, \"days\")", error(:type, "Created is a date and time, not a date.") ],
      [ "DATEDIF({Qty}, {Due}, \"days\")", error(:type, "Qty is a number, not a date.") ],
      [ "DATEDIF({Start}, {Due}, \"fortnights\")", error(:argument,
        "DATEDIF needs a unit of \"days\", \"weeks\", \"months\" or \"years\", not \"fortnights\".") ],
      [ "DATEDIF({Dates}, {Due}, \"days\")", error(:list, LIST) ]
    ]
    assert_equal :arguments, refused("DATEDIF({Due}, {Due})")
  end

  def test_year_month_day_and_weekday
    check [
      [ "YEAR({Due})", BigDecimal("2026") ],
      [ "MONTH({Due})", BigDecimal("1") ],
      [ "DAY({Due})", BigDecimal("31") ],
      [ "YEAR({Created})", BigDecimal("2026") ],
      [ "MONTH({Created})", BigDecimal("3") ],
      [ "DAY({Created})", BigDecimal("31") ],
      [ "WEEKDAY({Due})", BigDecimal("6") ],
      [ "WEEKDAY(DATEADD({Due}, 1, \"days\"))", BigDecimal("7") ],
      [ "WEEKDAY(DATEADD({Due}, 2, \"days\"))", BigDecimal("1") ],
      [ "WEEKDAY({Created})", BigDecimal("2") ],
      [ "YEAR({Empty})", nil ],
      [ "MONTH({Empty})", nil ],
      [ "DAY({Empty})", nil ],
      [ "WEEKDAY({Empty})", nil ],
      [ "YEAR({Qty})", error(:type, "Qty is a number, not a date.") ],
      [ "MONTH(\"2026-01-01\")", error(:type, "The text \"2026-01-01\" is text, not a date.") ],
      [ "DAY(TRUE)", error(:type, "TRUE is true or false, not a date.") ],
      [ "WEEKDAY({Qty})", error(:type, "Qty is a number, not a date.") ],
      [ "YEAR({Dates})", error(:list, LIST) ],
      [ "WEEKDAY({Dates})", error(:list, LIST) ]
    ]
    check [ [ "MONTH({Dates})", BigDecimal("2") ], [ "DAY({Dates})", BigDecimal("14") ] ], { "dates" => [ Date.new(2026, 2, 14) ] }
    %w[YEAR MONTH DAY WEEKDAY].each do |name|
      assert_equal :arguments, refused("#{name}()")
      assert_equal :arguments, refused("#{name}({Due}, {Due})")
    end
  end
end
