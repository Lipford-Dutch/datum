require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaGraphTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "qty", name: "Qty", type: :number),
    Formula::Field.new(id: "price", name: "Price", type: :number),
    Formula::Field.new(id: "rate", name: "Tax rate", type: :percent),
    Formula::Field.new(id: "note", name: "Note", type: :text),
    Formula::Field.new(id: "sub", name: "Subtotal", type: :formula),
    Formula::Field.new(id: "tax", name: "Tax", type: :formula),
    Formula::Field.new(id: "total", name: "Total", type: :formula),
    Formula::Field.new(id: "label", name: "Label", type: :formula)
  ].freeze

  def formulas(definitions)
    definitions.transform_values { |text| Formula.compile(text, fields: FIELDS) }
  end

  def invoice
    formulas(
      "total" => "{Subtotal} + {Tax}",
      "label" => "{Note} & \": \" & {Total}",
      "tax" => "ROUND({Subtotal} * {Tax rate}, 2)",
      "sub" => "{Qty} * {Price}"
    )
  end

  def loop_error(definitions)
    assert_raises(Formula::LoopError) { Formula::Graph.new(formulas(definitions)) }
  end

  def test_order_puts_each_formula_after_the_formulas_it_reads
    order = Formula::Graph.new(invoice).order
    assert_equal %w[sub tax total label], order
    assert_equal [], Formula::Graph.new({}).order
  end

  def test_affected_by_follows_formulas_that_read_formulas
    graph = Formula::Graph.new(invoice)
    assert_equal %w[sub tax total label], graph.affected_by(%w[qty])
    assert_equal %w[tax total label], graph.affected_by(%w[rate])
    assert_equal %w[label], graph.affected_by(%w[note])
    assert_equal %w[sub tax total label], graph.affected_by(%w[note price])
    assert_equal %w[total label], graph.affected_by(%w[total])
    assert_equal [], graph.affected_by(%w[nothing])
    assert_equal [], graph.affected_by([])
    assert_equal %w[label], graph.affected_by("note")
  end

  def test_a_loop_is_refused_naming_the_fields_in_order
    error = loop_error("sub" => "{Total} * 2", "tax" => "{Subtotal} / 10", "total" => "{Tax} + 1")
    assert_equal %w[sub total tax], error.fields
    assert_equal "These formulas read each other in a loop: Subtotal reads Total, Total reads Tax and Tax reads Subtotal. " \
      "Change one of them to break the loop.", error.message
  end

  def test_a_loop_of_two_and_a_formula_that_reads_itself
    error = loop_error("tax" => "{Total}", "total" => "{Tax} + {Qty}")
    assert_equal %w[tax total], error.fields
    assert_equal "These formulas read each other in a loop: Tax reads Total and Total reads Tax. " \
      "Change one of them to break the loop.", error.message
    error = loop_error("total" => "{Total} + 1")
    assert_equal %w[total], error.fields
    assert_equal "Total reads itself. A formula cannot use its own field.", error.message
  end

  def test_a_loop_further_along_is_found_too
    error = loop_error("label" => "{Total} & \"\"", "total" => "{Tax}", "tax" => "{Subtotal}", "sub" => "{Tax}")
    assert_equal %w[tax sub], error.fields
  end

  def test_evaluate_row_works_out_every_formula_in_order
    row = { "qty" => 4, "price" => BigDecimal("2.50"), "rate" => BigDecimal("0.07"), "note" => "Job 7" }
    results = Formula.evaluate_row(row, invoice)
    assert_equal({ "sub" => BigDecimal("10"), "tax" => BigDecimal("0.7"), "total" => BigDecimal("10.7"),
                   "label" => "Job 7: 10.7" }, results)
    assert_equal %w[sub tax total label], results.keys
    refute row.key?("sub")
  end

  def test_evaluate_row_with_changed_works_out_only_what_is_affected
    row = { "qty" => 4, "price" => 2, "rate" => BigDecimal("0.5"), "note" => "Old",
            "sub" => BigDecimal("8"), "tax" => BigDecimal("4"), "total" => BigDecimal("12"), "label" => "stale" }
    assert_equal({ "label" => "New: 12" }, Formula.evaluate_row(row.merge("note" => "New"), invoice, changed: %w[note]))
    results = Formula.evaluate_row(row.merge("rate" => 1), invoice, changed: %w[rate])
    assert_equal({ "tax" => BigDecimal("8"), "total" => BigDecimal("16"), "label" => "Old: 16" }, results)
    assert_equal({}, Formula.evaluate_row(row, invoice, changed: []))
  end

  def test_an_error_flows_into_the_formulas_that_read_it
    defs = formulas("sub" => "{Qty} / {Price}", "total" => "{Subtotal} + 1", "label" => "IFERROR({Total}, \"check\")")
    results = Formula.evaluate_row({ "qty" => 1, "price" => 0 }, defs)
    assert_equal Formula::Error.new(:divide_by_zero, "Cannot divide by zero: Price is 0."), results["sub"]
    assert_equal Formula::Error.new(:divide_by_zero, "Subtotal has an error: Cannot divide by zero: Price is 0."),
      results["total"]
    assert_equal "check", results["label"]
  end

  def test_evaluate_row_refuses_a_loop
    assert_raises(Formula::LoopError) { Formula.evaluate_row({}, formulas("total" => "{Total}")) }
  end

  def test_evaluate_row_passes_now_to_every_formula
    fields = [ Formula::Field.new(id: "a", name: "A", type: :formula) ]
    defs = {
      "a" => Formula.compile("TODAY()", fields:),
      "b" => Formula.compile("DATEADD({A}, 1, \"days\")", fields:)
    }
    results = Formula.evaluate_row({}, defs, now: Time.utc(2026, 2, 28, 12))
    assert_equal({ "a" => Date.new(2026, 2, 28), "b" => Date.new(2026, 3, 1) }, results)
  end
end
