require "test_helper"

# Guessing a column's type is conservative: every value must fit.
class ImportGuessTest < ActiveSupport::TestCase
  test "each type is guessed when every value fits it" do
    {
      %w[12 1,200.50 -3 0] => "number",
      %w[$12.00 $1,200.50 -$3] => "currency",
      %w[50% 12.5% 0%] => "percent",
      %w[yes No TRUE false] => "checkbox",
      %w[sam@example.com jo@example.org] => "email",
      %w[https://example.com www.example.org/a] => "url",
      [ "One line", "Two\nlines" ] => "long_text",
      %w[Open Done Open Done Open] => "single_select",
      [ "Roof", "Fence", "Gate", "Deck" ] => "text",
      [ "", " " ] => "text"
    }.each do |values, type|
      assert_equal type, result(values)["type"], values.inspect
    end
    assert_equal({ "symbol" => "$", "decimals" => 2 }, result(%w[$1 $2])["options"])
  end

  test "codes with leading zeros, phone numbers and long digit strings stay text" do
    [ %w[02134 90210 10001], [ "+1 555 0100", "555-0199" ], %w[0044 12], %w[1234567890123456] ].each do |values|
      assert_equal "text", result(values)["type"], values.inspect
    end
  end

  test "a value that does not fit keeps the column text" do
    assert_equal "text", result(%w[12 13 lots])["type"]
    assert_equal "text", result(%w[$1 €2])["type"], "two currencies"
    assert_equal "text", result(%w[50% 60])["type"]
  end

  test "a date is guessed only when every value parses the same way, and an ambiguous one asks" do
    assert_equal [ "date", "ymd" ], guess(%w[2026-03-04 2026-12-31])
    assert_equal [ "date", "dmy" ], guess(%w[03/04/2026 25/12/2026]), "25 can only be a day"
    assert_equal [ "date", "mdy" ], guess(%w[03/04/2026 12/25/2026])
    assert_equal [ "date", nil ], guess(%w[03/04/2026 01/02/2026]), "either way: ask"
    assert_equal [ "text", nil ], guess(%w[2026-03-04 03/04/2026]), "two formats"
    assert_equal [ "text", nil ], guess(%w[2026-02-30]), "no such day"
    assert_equal({ "include_time" => true }, result([ "2026-03-04 14:02", "2026-03-05" ])["options"])
  end

  test "a date reads in the order chosen" do
    assert_equal "2026-04-03", Import::Guess.date("03/04/2026", "dmy")
    assert_equal "2026-03-04", Import::Guess.date("03/04/2026", "mdy")
    assert_equal "2026-03-04T14:02:00", Import::Guess.date("2026-03-04 14:02", "ymd")
    assert_nil Import::Guess.date("13/13/2026", "mdy")
  end

  private
    def result(values) = values.each_with_object(Import::Guess.new) { |value, guess| guess.add(value) }.result
    def guess(values) = result(values).values_at("type", "date_format")
end
