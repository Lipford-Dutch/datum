require "test_helper"

# Every deliberate resume queues a stopped task again before its job runs,
# since a job never takes a stopped one (#120).
class TaskResumptionTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    sign_in_as members(:editor)
  end

  test "Copy the rest and the grid's resume each put the task back to queued, and its job then does the rest" do
    copy = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Copy", include_rows: true).table
    clear = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: [ @jobs.roof.id ], total: 1, options: { "keys" => [ @jobs.price.key ] })
    { copy.bulk_tasks.sole => -> { patch page_duplicate_path(copy) },
      clear => -> { post "/pages/#{@jobs.table.id}/tasks/#{clear.id}/resumption" } }.each do |task, resume|
      task.stop
      perform_enqueued_jobs(only: BulkTaskJob)
      assert_equal [ "stopped", 0 ], task.reload.values_at(:state, :done)
      resume.call
      assert_equal "queued", task.reload.state
      perform_enqueued_jobs(only: BulkTaskJob)
      assert_equal "done", task.reload.state
    end
  end
end
