require "test_helper"

class Rows::SummaryTest < ActiveSupport::TestCase
  setup do
    @jobs = create_jobs_table
    @owner = members(:owner)
    @done_box = add_field(@jobs.table, "Paid", "checkbox")
    @tags = add_field(@jobs.table, "Tags", "multi_select", { "choices" => %w[Urgent Exterior] })
    @twice = add_field(@jobs.table, "Twice", "formula", { "formula" => "{Price} * 2", "format" => "currency", "decimals" => 2 })

    writer = Rows::Write.new(@owner)
    writer.update(@jobs.roof, { @done_box.key => true, @tags.key => [ @tags.value_type.choices.first["id"] ] })
    @shed = writer.create(@jobs.table, { @jobs.name.key => "Shed", @jobs.price.key => nil, @jobs.status.key => @jobs.open }).row
  end

  test "defaults: primary is count, numeric/currency/formula are sum, others are none" do
    result = Rows::Query.new(@jobs.table, member: @owner, summaries: {}).result
    s = result.summaries

    assert_equal({ fn: "count", value: 3 }, s[@jobs.name.key])
    assert_equal({ fn: "sum", value: 1650.5 }, s[@jobs.price.key])
    assert_equal({ fn: "sum", value: 3301 }, s[@twice.key])
    assert_equal({ fn: "none", value: nil }, s[@jobs.status.key])
    assert_equal({ fn: "none", value: nil }, s[@done_box.key])
  end

  test "numeric aggregations: sum, avg, min, max, filled, empty, count, none" do
    %w[sum avg min max filled empty count none].each do |fn|
      summary = Rows::Query.new(@jobs.table, member: @owner, summaries: { @jobs.price.key => fn }).result.summaries[@jobs.price.key]
      assert_equal fn, summary[:fn]
      case fn
      when "sum" then assert_equal 1650.5, summary[:value]
      when "avg" then assert_equal 825.25, summary[:value]
      when "min" then assert_equal 450.5, summary[:value]
      when "max" then assert_equal 1200, summary[:value]
      when "filled" then assert_equal 2, summary[:value]
      when "empty" then assert_equal 1, summary[:value]
      when "count" then assert_equal 3, summary[:value]
      when "none" then assert_nil summary[:value]
      end
    end
  end

  test "checkbox aggregations: checked, unchecked, percent_checked" do
    %w[checked unchecked percent_checked].each do |fn|
      summary = Rows::Query.new(@jobs.table, member: @owner, summaries: { @done_box.key => fn }).result.summaries[@done_box.key]
      assert_equal fn, summary[:fn]
      case fn
      when "checked" then assert_equal 1, summary[:value]
      when "unchecked" then assert_equal 2, summary[:value]
      when "percent_checked" then assert_equal 33.3, summary[:value]
      end
    end
  end

  test "multi_select filled and empty treat empty/null arrays accurately" do
    filled = Rows::Query.new(@jobs.table, member: @owner, summaries: { @tags.key => "filled" }).result.summaries[@tags.key]
    empty = Rows::Query.new(@jobs.table, member: @owner, summaries: { @tags.key => "empty" }).result.summaries[@tags.key]
    assert_equal 1, filled[:value]
    assert_equal 2, empty[:value]
  end

  test "summaries reflect all matching filtered rows, not just the requested page" do
    result = Rows::Query.new(@jobs.table, member: @owner,
      filters: [ { "field" => @jobs.status.key, "op" => "is", "value" => @jobs.open } ],
      offset: 0, limit: 1, summaries: {}).result

    assert_equal 1, result.rows.size
    assert_equal 2, result.total
    assert_equal({ fn: "count", value: 2 }, result.summaries[@jobs.name.key])
    assert_equal({ fn: "sum", value: 1200 }, result.summaries[@jobs.price.key])
  end

  test "grouped query includes accurate per-group summaries" do
    result = Rows::Query.new(@jobs.table, member: @owner,
      group_by: { "field" => @jobs.status.key, "direction" => "asc" },
      summaries: { @jobs.price.key => "sum" }).result

    by_status = result.groups.index_by { it[:value] }
    assert_equal 2, by_status[@jobs.open][:count]
    assert_equal({ fn: "sum", value: 1200 }, by_status[@jobs.open][:summaries][@jobs.price.key])
    assert_equal 1, by_status[@jobs.done][:count]
    assert_equal({ fn: "sum", value: 450.5 }, by_status[@jobs.done][:summaries][@jobs.price.key])
  end

  test "view persists valid summaries, merges updates, and drops invalid ones" do
    view = @jobs.table.default_view
    edit = Views::Edit.new(@owner, @jobs.table)

    result = edit.update(view, { "summaries" => { @jobs.price.key => "avg", @done_box.key => "percent_checked", "bad_key" => "sum", @jobs.status.key => "sum" } })
    assert result.ok?, result.problems.join(" ")
    assert_equal({ @jobs.price.key => "avg", @done_box.key => "percent_checked" }, view.reload.summaries)

    # Merging another column keeps existing column summary.
    result = edit.update(view, { "summaries" => { @jobs.status.key => "filled" } })
    assert result.ok?
    assert_equal({ @jobs.price.key => "avg", @done_box.key => "percent_checked", @jobs.status.key => "filled" }, view.reload.summaries)
  end
end
