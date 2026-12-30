# How SQLite reads its tables for the queries a block asks.
module QueryPlanTestHelper
  # Each of its queries (those matching) reads its tables by an index, none from
  # end to end: "held" and "up" are the few rows such a query has found itself.
  def assert_no_table_scan(matching: //)
    asked = []
    count = ->(event) { asked << event.payload.values_at(:sql, :binds) unless event.payload[:name] == "SCHEMA" }
    ActiveRecord::Base.uncached { ActiveSupport::Notifications.subscribed(count, "sql.active_record") { yield } }
    asked = asked.select { |sql, _| sql.match?(matching) }
    assert_not_empty asked
    asked.each do |sql, binds|
      plan = ActiveRecord::Base.connection.exec_query("EXPLAIN QUERY PLAN #{sql}", "EXPLAIN", binds).pluck("detail")
      assert_empty plan.grep(/\ASCAN (?!held|up\b)/), sql
      assert_empty plan.grep(/\(record_type=\?\)\z/), sql
    end
  end
end

ActiveSupport.on_load(:active_support_test_case) { include QueryPlanTestHelper }
