# The sample workspace's rows (Demo::Sample), added through Rows::Write as
# a paste or an import adds them, a table at a time, so the links' other
# sides and every lookup, rollup and formula are worked out as they go.
class Demo::Rows
  def initialize(owner, tables, fields, today:)
    @owner, @tables, @fields, @today = owner, tables, fields, today
  end

  def build
    customers = Demo::Sample.customers
    customer_ids = add("Customers", customers)
    jobs = Demo::Sample.jobs(@today, customers: customers)
    job_ids = add("Jobs", jobs.map { it.except("customer", "kind").merge("Customer" => [ customer_ids[it["customer"]] ]) })
    add("Materials", Demo::Sample.materials(jobs).map { it.except("job").merge("Job" => [ job_ids[it["job"]] ]) })
    add("Tasks", Demo::Sample.tasks(jobs).map { it.except("job").merge("Job" => [ job_ids[it["job"]] ]) })
  end

  private
    # Adds the rows, values named by field name, and answers their ids in order.
    def add(table, list)
      fields = @fields.fetch(table)
      results = Rows::Write.new(@owner).create_rows(@tables.fetch(table), list.map { |values| values.compact.to_h { |name, value| [ fields.fetch(name).key, value ] } })
      refused = results.find { !it.ok? }
      raise Demo::Refused, "#{table}: #{refused.problems.to_sentence}" if refused

      results.map { it.row.id }
    end
end
