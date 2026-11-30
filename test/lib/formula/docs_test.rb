require "minitest/autorun"
require_relative "../../../lib/formula"

# docs/FORMULAS.md is the reference members read. These tests keep it in step
# with the library: every function documented, and every example's result true.
class FormulaDocsTest < Minitest::Test
  DOC = File.read(File.expand_path("../../../docs/FORMULAS.md", __dir__))

  # The example row the reference describes.
  FIELDS = [
    Formula::Field.new(id: "item", name: "Item", type: :text),
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "price", name: "Price", type: :currency),
    Formula::Field.new(id: "status", name: "Status", type: :single_select),
    Formula::Field.new(id: "due", name: "Due", type: :date),
    Formula::Field.new(id: "started", name: "Started", type: :date),
    Formula::Field.new(id: "created", name: "Created", type: :created_time),
    Formula::Field.new(id: "done", name: "Done", type: :checkbox),
    Formula::Field.new(id: "notes", name: "Notes", type: :long_text),
    Formula::Field.new(id: "tags", name: "Tags", type: :multi_select),
    Formula::Field.new(id: "costs", name: "Costs", type: :lookup)
  ].freeze

  ROW = {
    "item" => "Logo redesign", "qty" => 3, "price" => BigDecimal("2.50"), "status" => "Open",
    "due" => Date.new(2026, 12, 1), "started" => Date.new(2026, 11, 15), "created" => Time.utc(2026, 11, 2, 9, 30),
    "done" => false, "notes" => nil, "tags" => %w[red blue], "costs" => [ 10, BigDecimal("2.50") ]
  }.freeze

  NOW = Time.utc(2026, 11, 29, 14, 2)

  def test_every_function_is_documented_and_every_documented_function_exists
    documented = DOC.scan(/^### ([A-Z]+)$/).flatten
    assert_equal Formula.functions, documented.sort
    assert_equal documented.uniq, documented
  end

  def test_every_operator_is_documented
    operators = DOC.scan(/^\| `([^`]+)` \|/).flatten
    assert_equal %w[+ - * / & = != < <= > >=], operators
  end

  def test_every_example_gives_the_result_shown
    examples = DOC.scan(/`([^`]+)` → `([^`]+)`/)
    assert_operator examples.size, :>, 50
    examples.each do |formula, shown|
      result = Formula.compile(formula, fields: FIELDS).evaluate(ROW, now: NOW)
      assert_equal shown, render(result), formula
    end
  end

  def test_every_function_has_an_example
    sections = DOC.split(/^### /).drop(1)
    sections.each do |section|
      name = section[/\A[A-Z]+/]
      assert_match(/`#{name}\(.*\)` → `/, section, name)
    end
  end

  private
    def render(value)
      case value
      when nil then "blank"
      when String then "\"#{value}\""
      when Formula::Error then "Error: #{value.message}"
      when BigDecimal then value.to_s("F").delete_suffix(".0")
      when true then "TRUE"
      when false then "FALSE"
      when Date then value.iso8601
      when Time then value.strftime("%Y-%m-%d %H:%M")
      else value.inspect
      end
    end
end
