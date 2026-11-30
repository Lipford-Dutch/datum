require "test_helper"

# One write that reaches 2,000 other rows: the write itself returns at once
# with a few hundred done, the rest go to a background task in chunks, the
# grid marks those rows as recalculating meanwhile, and in the end every
# value is right.
class RecalcFanoutTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  JOBS = 2_000

  setup do
    owner = members(:owner)
    @customers = Page.add_table(created_by: owner, title: "Customers")
    @jobs = Page.add_table(created_by: owner, title: "Jobs")
    @name = @customers.fields.first
    @link = add_field(@jobs, "Customer", "link", { "table" => @customers.id, "many" => false })
    @lookup = add_field(@jobs, "Customer name", "lookup", { "link" => @link.key, "field" => @name.key })
    @shout = add_field(@jobs, "Shout", "formula", { "formula" => "UPPER(CONCAT({Customer name}))" })
    write = Rows::Write.new(owner)
    @acme = write.create(@customers, { @name.key => "Acme" }).row
    title = @jobs.fields.first.key
    write.create_rows(@jobs, Array.new(JOBS) { { title => "Job #{it}", @link.key => [ @acme.id ] } })
  end

  test "renaming a customer with 2,000 jobs returns quickly and ends with every value right" do
    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    result = Rows::Write.new(members(:owner)).update(Page.find(@acme.id), { @name.key => "Acme Builders" })
    elapsed = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    assert result.ok?
    assert_operator elapsed, :<, 2.0

    task = BulkTask.find_by!(kind: "recalculate", table: @jobs)
    assert_equal JOBS - Rows::Write::Recalc::FANOUT, task.total
    assert_equal JOBS - Rows::Write::Recalc::FANOUT, @jobs.live_rows.where("json_extract(vals, ?) = 'ACME'", "$.\"#{@shout.key}\"").count
    pending = @jobs.live_rows.find(task.items.first)
    assert Rows::Json.row(pending, @jobs.fields.to_a, access: Access.new(members(:owner)))[:recalculating]

    perform_enqueued_jobs
    assert task.reload.finished?
    assert_equal [ [ "Acme Builders" ] ], @jobs.live_rows.pluck(Arel.sql("json_extract(vals, '$.\"#{@lookup.key}\"')")).uniq.map { JSON.parse(it) }
    assert_equal [ "ACME BUILDERS" ], @jobs.live_rows.pluck(Arel.sql("json_extract(vals, '$.\"#{@shout.key}\"')")).uniq
    assert_nil Rows::Json.row(pending.reload, @jobs.fields.to_a, access: Access.new(members(:owner)))[:recalculating]
  end
end
