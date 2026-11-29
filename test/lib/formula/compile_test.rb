require "minitest/autorun"
require_relative "../../../lib/formula"

class FormulaCompileTest < Minitest::Test
  FIELDS = [
    Formula::Field.new(id: "f1", name: "Qty", type: :number),
    Formula::Field.new(id: "f2", name: "Price", type: :currency),
    Formula::Field.new(id: "f3", name: "Status", type: :single_select),
    Formula::Field.new(id: "f4", name: "Due", type: :date),
    Formula::Field.new(id: "f5", name: "Created", type: :created_time),
    Formula::Field.new(id: "f6", name: "Done", type: :checkbox),
    Formula::Field.new(id: "f7", name: "Tags", type: :multi_select),
    Formula::Field.new(id: "f8", name: "Notes"),
    Formula::Field.new(id: "f9", name: "Size {cm}", type: :text)
  ].freeze

  def compile(text, fields = FIELDS)
    Formula.compile(text, fields:)
  end

  def refusal(text, fields = FIELDS)
    compile(text, fields)
    flunk "expected #{text.inspect} to be refused"
  rescue Formula::SyntaxError => error
    error
  end

  def test_dependencies_are_the_field_ids_read_in_first_appearance_order
    assert_equal %w[f2 f1], compile("{Price} * {Qty} + {Price}").dependencies
    assert_equal [], compile("1 + 2").dependencies
    assert_equal %w[f6 f3], compile("IF({Done}, {Status}, \"\")").dependencies
  end

  def test_canonical_keeps_the_text_with_ids_in_place_of_names
    assert_equal "{f1} * {f2}", compile("{Qty} * {Price}").canonical
    assert_equal "IF( {f6} ,\"{Qty}\" , {f1})", compile("IF( {Done} ,\"{Qty}\" , { qty })").canonical
    assert_equal "{f9} & \"\"", compile("{Size \\{cm\\}} & \"\"").canonical
  end

  def test_canonical_escapes_braces_in_ids
    fields = [ Formula::Field.new(id: "a}b", name: "Odd", type: :number) ]
    compiled = compile("{Odd} + 1", fields)
    assert_equal "{a\\}b} + 1", compiled.canonical
    assert_equal "{Odd} + 1", Formula.display(compiled.canonical, fields:)
  end

  def test_display_shows_current_names_after_a_rename
    canonical = compile("{Qty} * {Price}").canonical
    renamed = FIELDS.map { |field| field.id == "f1" ? field.with(name: "Quantity") : field }
    assert_equal "{Quantity} * {Price}", Formula.display(canonical, fields: renamed)
    assert_equal BigDecimal("6"), compile(Formula.display(canonical, fields: renamed), renamed).evaluate({ "f1" => 2, "f2" => 3 })
    assert_equal canonical, compile(Formula.display(canonical, fields: renamed), renamed).canonical
  end

  def test_display_escapes_braces_in_names
    canonical = compile("{Size \\{cm\\}} & \"x\"").canonical
    assert_equal "{Size \\{cm\\}} & \"x\"", Formula.display(canonical, fields: FIELDS)
  end

  def test_a_deleted_field_shows_as_deleted_and_is_refused
    canonical = compile("{Qty} * {Price}").canonical
    remaining = FIELDS.reject { |field| field.id == "f2" }
    shown = Formula.display(canonical, fields: remaining)
    assert_equal "{Qty} * {deleted field}", shown
    error = refusal(shown, remaining)
    assert_equal :deleted_field, error.kind
    assert_equal 9, error.position
    assert_equal "{deleted field} at position 9 is a field that was deleted. Use another field or take it out.", error.message
  end

  def test_field_names_match_exactly_then_without_regard_to_capitals
    fields = [
      Formula::Field.new(id: "a", name: "Total", type: :number),
      Formula::Field.new(id: "b", name: "total", type: :number),
      Formula::Field.new(id: "c", name: " Cost ", type: :number)
    ]
    assert_equal %w[a], compile("{Total}", fields).dependencies
    assert_equal %w[b], compile("{total}", fields).dependencies
    assert_equal %w[c], compile("{cost}", fields).dependencies
    assert_equal %w[c], compile("{  Cost}", fields).dependencies
    error = refusal("1 + {TOTAL}", fields)
    assert_equal :ambiguous_field, error.kind
    assert_equal "{TOTAL} at position 5 could mean Total or total. Write the name with the same capitals as the field.",
      error.message
  end

  def test_two_fields_with_the_same_name_are_refused
    fields = [ Formula::Field.new(id: "a", name: "Cost"), Formula::Field.new(id: "b", name: "Cost") ]
    error = refusal("{Cost}", fields)
    assert_equal :ambiguous_field, error.kind
    assert_equal "There are 2 fields called Cost, so {Cost} at position 1 could mean any of them. Rename one of them.",
      error.message
  end

  def test_unknown_fields_and_functions_are_refused
    [
      [ "{Qty} * {Prise}", :unknown_field, 9, "There is no field called {Prise} at position 9. Check the spelling." ],
      [ "SUMM(1)", :unknown_function, 1,
        "There is no function called SUMM at position 1. Check the spelling against the list of functions." ],
      [ "IF(TRUE, vlookup(1), 2)", :unknown_function, 10,
        "There is no function called VLOOKUP at position 10. Check the spelling against the list of functions." ]
    ].each do |text, kind, position, message|
      error = refusal(text)
      assert_equal [ kind, position, message ], [ error.kind, error.position, error.message ], text
    end
  end

  def test_wrong_numbers_of_values_are_refused
    [
      [ "ROUND(1, 2, 3)", "ROUND at position 1 needs 1 or 2 values, not 3." ],
      [ "IF(TRUE)", "IF at position 1 needs 2 or 3 values, not 1." ],
      [ "SUM()", "SUM at position 1 needs at least 1 value, not 0." ],
      [ "TODAY(1)", "TODAY at position 1 needs no values, not 1." ],
      [ "MID(\"a\", 1)", "MID at position 1 needs 3 values, not 2." ],
      [ "SWITCH(1, 2)", "SWITCH at position 1 needs at least 3 values, not 2." ],
      [ "NOT(TRUE, FALSE)", "NOT at position 1 needs 1 value, not 2." ],
      [ "1 + ABS()", "ABS at position 5 needs 1 value, not 0." ]
    ].each do |text, message|
      error = refusal(text)
      assert_equal [ :arguments, message ], [ error.kind, error.message ], text
    end
  end

  def test_result_type_is_inferred_as_far_as_it_can_be
    [
      [ "{Qty} * {Price}", :number ],
      [ "-{Qty}", :number ],
      [ "{Status}", :text ],
      [ "{Status} & {Qty}", :text ],
      [ "{Qty} > 1", :boolean ],
      [ "{Done}", :boolean ],
      [ "{Due}", :date ],
      [ "{Created}", :datetime ],
      [ "{Tags}", :list ],
      [ "{Notes}", :any ],
      [ "\"a\"", :text ],
      [ "TRUE", :boolean ],
      [ "IF({Done}, 1, 2)", :number ],
      [ "IF({Done}, 1, \"no\")", :any ],
      [ "IF({Done}, {Status})", :text ],
      [ "IFERROR({Qty} / 0, 0)", :number ],
      [ "IFERROR({Qty} / 0, \"none\")", :any ],
      [ "SWITCH({Status}, \"a\", 1, \"b\", 2)", :number ],
      [ "SWITCH({Status}, \"a\", 1, \"b\", 2, \"other\")", :any ],
      [ "SWITCH({Status}, \"a\", \"x\", \"y\")", :text ],
      [ "SUM({Tags})", :number ],
      [ "MIN({Due}, TODAY())", :date ],
      [ "MAX(1, 2)", :number ],
      [ "MAX({Tags})", :any ],
      [ "DATEADD({Due}, 1, \"days\")", :date ],
      [ "DATEADD({Created}, 1, \"days\")", :datetime ],
      [ "DATEADD({Notes}, 1, \"days\")", :any ],
      [ "TODAY()", :date ],
      [ "NOW()", :datetime ],
      [ "LEN({Status})", :number ],
      [ "AND({Done}, TRUE)", :boolean ],
      [ "CONCAT({Tags})", :text ]
    ].each do |text, type|
      assert_equal type, compile(text).result_type, text
    end
  end

  def test_fields_take_a_type_or_default_to_any
    assert_equal :any, Formula::Field.new(id: 1, name: "X").type
    assert_equal :any, compile("{X}", [ Formula::Field.new(id: 1, name: "X") ]).result_type
    assert_equal :number, compile("{X}", [ Formula::Field.new(id: 1, name: "X", type: "number") ]).result_type
    assert_equal [ 1 ], compile("{X}", [ Formula::Field.new(1, "X", :text) ]).dependencies
  end

  def test_functions_lists_every_function
    assert_includes Formula.functions, "IF"
    assert_equal Formula.functions.sort, Formula.functions
  end
end
