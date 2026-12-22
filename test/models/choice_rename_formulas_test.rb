require "test_helper"

# B11: renaming a select choice rewrites the formulas of its table that read
# the field and quote the old name, so what they work out stays the same.
class ChoiceRenameFormulasTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @owner = members(:owner)
    travel_to Time.utc(2026, 11, 30, 15)
    Demo.new(@owner).build
    @deals = Page.find_by(title: "Deals", kind: "table")
    @stage = field(@deals, "Stage")
  end

  test "renaming Won keeps the sample's Won value and Open, and names the formulas it updated" do
    before = won_value_total
    assert_equal 29_300, before

    result = rename("Won", "Closed won")

    assert result.ok?, result.problems.inspect
    assert_equal before, won_value_total
    assert_equal [ "Won value", "Open" ], result.formulas
    assert_equal "Renamed Won to Closed won, and updated 2 formulas that named it: Won value, Open.", result.notice
    assert_equal %(IF({Stage} = "Closed won", {Value}, 0)), field(@deals, "Won value").value_type.display
    won = @stage.reload.value_type.choices.find { it["name"] == "Closed won" }["id"]
    @deals.live_rows.each do |deal|
      values = deal.reload.values
      assert_equal values[@stage.key] == won ? values[field(@deals, "Value").key] : 0, values[field(@deals, "Won value").key]
    end
    assert Change.where(page: @deals, field_key: field(@deals, "Won value").key).where.not(old_value: nil).exists?, "the formula's change is logged"
  end

  test "a text in a formula that does not read the field is left alone" do
    other = Fields::Shape.new(@owner, @deals).add(name: "Says won", type: "formula", options: { "formula" => %(IF({Name} = "Won", 1, 0)) })
    assert other.ok?, other.problems.inspect

    result = rename("Won", "Closed won")

    assert_not_includes result.formulas, "Says won"
    assert_equal %(IF({Name} = "Won", 1, 0)), field(@deals, "Says won").value_type.display
  end

  test "a rename that changes only capitals, or no rename, updates nothing and says nothing" do
    assert_equal [], rename("Won", "WON").formulas
    assert_nil Fields::Shape.new(@owner, @deals).update_choices(@stage.reload, @stage.value_type.choices).notice
  end

  test "the API answer lists the formulas it updated" do
    choices = @stage.value_type.choices.map { it["name"] == "Lost" ? it.merge("name" => "Dead") : it }
    answer = Api::Tables.new(@owner).change_field(@stage.id, { "choices" => choices })
    assert_equal [ "Open" ], answer["updated_formulas"]
    assert_nil Api::Tables.new(@owner).change_field(@stage.id, { "name" => "Stage" })["updated_formulas"]
  end

  test "a formula on another table that reads the choice through a lookup is rewritten, named with its table, logged there and worked out again" do
    tasks = Page.find_by(title: "Tasks", kind: "table")
    won = deal_won_formula(tasks)
    before = values_of(tasks, won)
    assert_includes before.values, 1, "some tasks belong to won deals"

    result = rename("Won", "Closed won")

    assert_equal [ "Won value", "Open", "Deal won in Tasks" ], result.formulas
    assert_equal "Renamed Won to Closed won, and updated 3 formulas that named it: Won value, Open, Deal won in Tasks.", result.notice
    assert_equal %(IF({Deal stage} = "Closed won", 1, 0)), field(tasks, "Deal won").value_type.display
    assert_equal before, values_of(tasks, won)
    Rows::Write.new(@owner).recalculate_table(tasks, :all)
    assert_equal before, values_of(tasks, won), "worked out from scratch with the new name, every task gives the same"
    assert Change.where(page: tasks, field_key: won.key).where.not(old_value: nil).exists?, "logged on Tasks"
  end

  test "the notice counts, and never names, a formula in a table the member cannot see" do
    tasks = Page.find_by(title: "Tasks", kind: "table")
    won = deal_won_formula(tasks)
    Sharing.new(@owner, tasks).restrict

    choices = @stage.reload.value_type.choices.map { it["name"] == "Won" ? it.merge("name" => "Closed won") : it }
    result = Fields::Shape.new(members(:editor), @deals).update_choices(@stage, choices)

    assert result.ok?, result.problems.inspect
    assert_equal [ "Won value", "Open" ], result.formulas
    assert_equal 1, result.hidden_formulas
    assert_equal "Renamed Won to Closed won, and updated 3 formulas that named it: Won value, Open, and 1 formula in a table you cannot see.", result.notice
    assert_equal %(IF({Deal stage} = "Closed won", 1, 0)), field(tasks, "Deal won").value_type.display, "kept right all the same"
    answer = Api::Tables.new(members(:editor)).change_field(@stage.id, { "choices" => @stage.reload.value_type.choices.map { it["name"] == "Closed won" ? it.merge("name" => "Won") : it } })
    assert_equal [ "Won value", "Open" ], answer["updated_formulas"]
    assert_equal 1, answer["updated_formulas_hidden"]
    assert_no_match(/Tasks|Deal won/, answer.to_json)
  end

  test "a text compared with part of the name is left as written, and the formula is named as one to check, in the notice and the API (#126)" do
    has = add_field(@deals, "Has", "formula", { "formula" => %(IF(MID({Stage}, 1, 3) = "Won", 1, 0)) })
    either = add_field(@deals, "Says", "formula", { "formula" => %(IF({Stage} = "Won", "Won", "no")) })
    won = @deals.live_rows.find { it.values[@stage.key] == choice_id("Won") }
    assert_equal [ 1, "Won" ], won.reload.values.values_at(has.key, either.key)

    result = rename("Won", "Closed won")

    assert_equal [ "Won value", "Open", "Says" ], result.formulas
    assert_equal [ "Has", "Says" ], result.to_check
    assert_equal "Renamed Won to Closed won, updated 3 formulas that named it: Won value, Open, Says, " \
      "and left 2 formulas that read Stage another way: Has, Says. Check them.", result.notice
    assert_equal %(IF(MID({Stage}, 1, 3) = "Won", 1, 0)), has.reload.value_type.display, "left as written"
    assert_equal %(IF({Stage} = "Closed won", "Won", "no")), either.reload.value_type.display, "the result is not a comparison"
    assert_equal [ 0, "Won" ], won.reload.values.values_at(has.key, either.key), "a part of the new name differs: why the notice says to check it"

    answer = Api::Tables.new(@owner).change_field(@stage.id, { "choices" => @stage.reload.value_type.choices.map { it["name"] == "Lost" ? it.merge("name" => "Dead") : it } })
    assert_equal [ "Open" ], answer["updated_formulas"]
    assert_equal [ "Has" ], answer["formulas_to_check"], "Says keeps no name renamed this time"
  end

  test "a rename no formula compares directly says only what it left (#126)" do
    add_field(@deals, "Short", "formula", { "formula" => %(LEFT({Stage}, 2)) })
    result = rename("Lead", "Prospect")
    assert_includes result.to_check, "Short"
    assert_match(/\ARenamed Lead to Prospect, (and updated|updated|and left)/, result.notice)
    assert_includes result.notice, "Short. Check"
  end

  test "a lookup of a lookup is refused, so one link away is as far as a choice is read" do
    tasks = Page.find_by(title: "Tasks", kind: "table")
    deal_won_formula(tasks)
    customers = Page.find_by(title: "Customers", kind: "table")
    deals_link = customers.fields.find { it.name == "Deals" }
    stage_lookup = add_field(@deals, "Stage again", "lookup", { "link" => field(@deals, "Customer").key, "field" => field(customers, "Industry").key })
    refused = Fields::Shape.new(@owner, customers).add(name: "Deal stages", type: "lookup", options: { "link" => deals_link.key, "field" => stage_lookup.key })
    assert_not refused.ok?
  end

  private
    # Tasks: the stage of each task's deal (a lookup through the link), and a
    # formula comparing it with the choice's name.
    def deal_won_formula(tasks)
      add_field(tasks, "Deal stage", "lookup", { "link" => field(tasks, "Deal").key, "field" => @stage.key })
      add_field(tasks, "Deal won", "formula", { "formula" => %(IF({Deal stage} = "Won", 1, 0)) })
    end

    def values_of(table, formula) = table.live_rows.order(:id).to_h { [ it.id, it.reload.values[formula.key] ] }

    def choice_id(name) = @stage.reload.value_type.choices.find { it["name"] == name }["id"]

    def field(table, name) = table.fields.reload.find { it.name == name }

    def rename(from, to)
      choices = @stage.reload.value_type.choices.map { it["name"] == from ? it.merge("name" => to) : it }
      Fields::Shape.new(@owner, @deals).update_choices(@stage, choices)
    end

    def won_value_total
      customers = Page.find_by(title: "Customers", kind: "table")
      key = field(customers, "Won value").key
      customers.live_rows.sum { it.reload.values[key].to_d }
    end
end
