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

  private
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
