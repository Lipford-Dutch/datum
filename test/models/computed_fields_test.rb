require "test_helper"

# Lookups, rollups and formulas worked out by the write path: right after
# each kind of change, through several tables in one write, never logged,
# and heard by other grids.
class ComputedFieldsTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup { @shop = create_shop }

  test "a lookup shows the linked row's value, and follows a link added, a link removed and the value changed" do
    assert_equal [ "555 0100" ], @shop.value(@shop.deck, "Customer phone")

    write_values(@shop, @shop.deck, { "Customer" => [ @shop.birch.id ] })
    assert_equal [ "555 0199" ], @shop.value(@shop.deck, "Customer phone")

    write_values(@shop, @shop.birch, { "Phone" => "555 0123" })
    assert_equal [ "555 0123" ], @shop.value(@shop.deck, "Customer phone")

    write_values(@shop, @shop.deck, { "Customer" => [] })
    assert_nil @shop.value(@shop.deck, "Customer phone")
  end

  test "a lookup drops a linked row in the trash and shows it again when restored" do
    Rows::Write.new(members(:owner)).trash(Page.find(@shop.acme.id))
    assert_nil @shop.value(@shop.deck, "Customer phone")
    Rows::Write.new(members(:owner)).restore(Page.find(@shop.acme.id))
    assert_equal [ "555 0100" ], @shop.value(@shop.deck, "Customer phone")
  end

  test "a rollup follows links added and removed and the values it reads" do
    assert_equal 150, @shop.value(@shop.acme, "Total")
    write_values(@shop, @shop.fence, { "Customer" => [ @shop.birch.id ] })
    assert_equal 50, @shop.value(@shop.acme, "Total")
    assert_equal 100, @shop.value(@shop.birch, "Total")
    write_values(@shop, @shop.deck, { "Qty" => "5" })
    assert_equal 62.5, @shop.value(@shop.acme, "Total")
  end

  test "each rollup function" do
    expected = { "sum" => 150, "average" => 75, "min" => 50, "max" => 100, "count" => 2, "count_filled" => 1 }
    write_values(@shop, @shop.fence, { "Price" => nil })
    expected.merge!("sum" => 50, "average" => 50, "min" => 50, "max" => 50)
    expected.each do |function, value|
      field = add_field(@shop.customers, "Amount #{function}", "rollup",
        { "link" => @shop.key("Jobs"), "field" => @shop.key("Amount"), "function" => function })
      assert_equal value, Page.find(@shop.acme.id).values[field.key], function
    end
  end

  test "a formula reading a rollup of another table's formula works out all three in one write" do
    big = add_field(@shop.customers, "Size", "formula", { "formula" => %(IF({Total} > 160, "Big", "Small")) })
    assert_equal "Small", Page.find(@shop.acme.id).values[big.key]

    result = write_values(@shop, @shop.deck, { "Qty" => "6" })

    assert_equal 75, @shop.value(@shop.deck, "Amount")
    assert_equal 175, @shop.value(@shop.acme, "Total")
    assert_equal "Big", Page.find(@shop.acme.id).values[big.key]
    assert_equal 75, result.changed[@shop.key("Amount")], "the row's own change carries its formula"
  end

  test "worked-out values are not logged" do
    last = Change.maximum(:id)
    write_values(@shop, @shop.deck, { "Qty" => "6" })
    assert_equal [ [ @shop.deck.id, @shop.key("Qty") ] ], Change.where(id: (last + 1)..).pluck(:page_id, :field_key)
  end

  test "other grids hear the worked-out values: this row's in its signal, linked rows' in a recalculated signal" do
    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      capture_broadcasts(Rows::Write.stream(@shop.customers)) do
        write_values(@shop, @shop.deck, { "Qty" => "6" })
      end.then { @customers = it }
    end
    job = broadcasts.find { it["event"] == "changed" }
    assert_equal({ @shop.key("Qty") => 6, @shop.key("Amount") => 75 }, job["changed"])
    customer = @customers.find { it["event"] == "recalculated" }
    assert_equal [ @shop.acme.id ], customer["reread"], "a rollup comes from another table, so it is read again"
  end

  test "a formula of a new row is worked out when the row is added" do
    row = Rows::Write.new(members(:owner)).create(@shop.jobs, { @shop.key("Price") => "3", @shop.key("Qty") => "3" }).row
    assert_equal 9, row.values[@shop.key("Amount")]
  end

  test "a formula error is stored as an error with its sentence" do
    ratio = add_field(@shop.jobs, "Per unit", "formula", { "formula" => "{Price} / ({Qty} - 4)" })
    value = Page.find(@shop.deck.id).values[ratio.key]
    assert_equal "Error", ratio.value_type.format(value)
    assert_match "Cannot divide by zero", ratio.value_type.error_message(value)
  end

  test "renaming a field changes how a formula reads, not what is stored" do
    amount = @shop.fields["Amount"].reload
    stored = amount.options["formula"]
    Fields::Shape.new(members(:owner), @shop.jobs).rename(@shop.fields["Qty"], "Quantity")
    amount.reload
    assert_equal stored, amount.options["formula"]
    assert_equal "{Price} * {Quantity}", amount.value_type.display
  end

  test "deleting a field a formula reads warns first, then leaves an error naming it" do
    shape = Fields::Shape.new(members(:owner), @shop.jobs)
    assert_includes shape.readers(@shop.fields["Qty"]), "Amount"
    assert_includes shape.readers(@shop.fields["Amount"]), "Total (in Customers)"

    assert shape.delete(@shop.fields["Qty"]).ok?
    value = @shop.value(@shop.deck, "Amount")
    assert_equal "Qty was deleted, and this formula reads it. Change the formula to take it out.", value["error"]
    assert_equal "{Price} * {deleted field}", @shop.fields["Amount"].reload.value_type.display
  end

  test "a formula reading itself or two formulas reading each other are refused, naming the fields" do
    shape = Fields::Shape.new(members(:owner), @shop.jobs)
    result = shape.add(name: "Loop", type: "formula", options: { formula: "{Loop} + 1" })
    assert_equal [ "Loop reads itself. A formula cannot use its own field." ], result.problems

    double = add_field(@shop.jobs, "Double", "formula", { "formula" => "{Amount} * 2" })
    result = shape.update_options(@shop.fields["Amount"], { "formula" => "{Double} + {Price}" })
    assert_equal [ "These formulas read each other in a loop: Amount reads Double and Double reads Amount. Change one of them to break the loop." ],
      result.problems
    assert_equal "{Price} * {Qty}", @shop.fields["Amount"].reload.value_type.display
    assert_equal 100, Page.find(@shop.deck.id).values[double.key]
  end

  test "a loop through a lookup and a rollup across two tables is refused" do
    # Customers: Total sums Jobs' Amount. Jobs: Customer total looks up Total; Amount would read it.
    look = add_field(@shop.jobs, "Customer total", "lookup", { "link" => @shop.key("Customer"), "field" => @shop.key("Total") })
    result = Fields::Shape.new(members(:owner), @shop.jobs).update_options(@shop.fields["Amount"], { "formula" => "SUM({Customer total})" })
    assert_not result.ok?
    assert_match "in a loop", result.problems.first
    assert_match "Customer total", result.problems.first
    assert_match "Total (in Customers)", result.problems.first
    assert_equal [ 150 ], Page.find(@shop.deck.id).values[look.key]
  end

  test "a formula that does not compile is refused with the engine's sentence" do
    result = Fields::Shape.new(members(:owner), @shop.jobs).add(name: "Bad", type: "formula", options: { formula: "{Price} * {Nope}" })
    assert_equal [ "There is no field called {Nope} at position 11. Check the spelling." ], result.problems
  end

  test "computed fields cannot be typed into or retyped" do
    result = Rows::Write.new(members(:owner)).update(@shop.deck, { @shop.key("Amount") => "1" })
    assert_equal [ "Amount is worked out by datum and cannot be changed." ], result.problems
    result = Fields::Shape.new(members(:owner), @shop.jobs).retype(@shop.fields["Amount"], type: "number")
    assert_not result.ok?
  end

  test "changing a formula works the whole table out again" do
    Fields::Shape.new(members(:owner), @shop.jobs).update_options(@shop.fields["Amount"], { "formula" => "{Price} * {Qty} * 2" })
    assert_equal 100, @shop.value(@shop.deck, "Amount")
    assert_equal 300, @shop.value(@shop.acme, "Total")
  end

  test "the result type decides how a formula is filtered and sorted" do
    amount = @shop.fields["Amount"].reload
    assert_includes amount.value_type.operators, ">"
    assert amount.value_type.sortable?
    rows = Rows::Query.new(@shop.jobs, member: members(:owner), filters: [ { "field" => amount.key, "op" => ">", "value" => "60" } ],
      sorts: [ { "field" => amount.key, "direction" => "desc" } ]).result.rows
    assert_equal [ "Fence" ], rows.map(&:title)
    grouped = Rows::Query.new(@shop.jobs, member: members(:owner), group_by: { "field" => amount.key }).result
    assert_equal [ 50, 100 ], grouped.groups.map { it[:value] }
  end

  test "TODAY is worked out when a row is written, and by the daily job" do
    due = add_field(@shop.jobs, "Today", "formula", { "formula" => "TODAY()" })
    travel_to(2.days.from_now) do
      write_values(@shop, @shop.deck, { "Qty" => "4.5" })
      assert_equal Date.current.iso8601, Page.find(@shop.deck.id).values[due.key]
      assert_equal 2.days.ago.to_date.iso8601, Page.find(@shop.fence.id).values[due.key]
      RecalculateTodayJob.perform_now
      assert_equal Date.current.iso8601, Page.find(@shop.fence.id).values[due.key]
    end
  end

  # A lookup through a link to this same table shows one of this table's
  # own fields, which may itself come from another table.
  test "a formula of a lookup through this table's own link is read again, never sent, when what it shows comes from another table" do
    shout = add_field(@shop.jobs, "Shout", "formula", { "formula" => "UPPER({Customer phone})" })
    related = add_field(@shop.jobs, "Related", "link", { "table" => @shop.jobs.id, "many" => false })
    echo = add_field(@shop.jobs, "Related shout", "lookup", { "link" => related.key, "field" => shout.key })
    label = add_field(@shop.jobs, "Label", "formula", { "formula" => "CONCAT({Related shout}, {#{@shop.fields["Job name"].name}})" })
    assert Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { related.key => [ @shop.fence.id ] }).ok?
    assert_equal "555 0100Deck", Page.find(@shop.deck.id).values[label.key]
    assert Computed::Plan.new(@shop.jobs, @shop.jobs.fields.reload.to_a).foreign?(label.key)

    broadcasts = capture_broadcasts(Rows::Write.stream(@shop.jobs)) do
      write_values(@shop, @shop.deck, { "Job name" => "Decking" })
      Rows::Write.new(members(:owner)).update(Page.find(@shop.acme.id), { @shop.key("Phone") => "555 0111" })
    end
    assert_equal "555 0111Decking", Page.find(@shop.deck.id).values[label.key]
    assert_no_match(/555 01/, broadcasts.to_json, "#{echo.name} comes from Customers, so no listener is sent it")
  end

  test "a formula's text limit is a long text field's" do
    assert_equal Field::Types::LongText::MAXIMUM, Formula::MAX_TEXT
  end
end
