require "test_helper"

# A BulkTask's lease (#72): however many jobs a task has, one does its work.
class BulkTaskTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    rows = Rows::Write.new(members(:owner)).create_rows(@jobs.table, Array.new(BulkTask::CHUNK + 1) { { @jobs.name.key => "Job #{it}", @jobs.price.key => "5" } })
    @task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: rows.map { it.row.id },
      total: rows.size, options: { "keys" => [ @jobs.price.key ] })
  end

  test "a job for a task another job is working on does nothing, even once the task looks stale" do
    second = BulkTask.find(@task.id)
    chunks = []
    while_clearing(->(ids) do
      chunks << ids.size
      @task.update_column(:updated_at, 5.minutes.ago) # a slow chunk
      assert_not BulkTask.find(@task.id).stale?
      assert_no_enqueued_jobs(only: BulkTaskJob) { ResumeTasksJob.perform_now }
      second.run
    end) { @task.run }

    assert_equal [ BulkTask::CHUNK, 1 ], chunks
    assert_equal [ "done", BulkTask::CHUNK + 1, nil ], @task.reload.values_at(:state, :done, :lease_token)
    second.run
    assert_equal 2, chunks.size, "nor once it is done"
  end

  test "a task read before another job moved it on carries on from there" do
    late = BulkTask.find(@task.id)
    @task.update!(done: BulkTask::CHUNK)
    chunks = []
    while_clearing(->(ids) { chunks << ids.size }) { late.run }
    assert_equal [ 1 ], chunks
  end

  test "a lease whose job is gone ends by itself, and a job that lost its lease stops" do
    @task.update_columns(state: "running", lease_token: "gone", leased_at: 2.minutes.ago, updated_at: 2.minutes.ago)
    assert_not @task.stale?
    BulkTask.find(@task.id).run
    assert_equal 0, @task.reload.done

    @task.update_columns(leased_at: (BulkTask::LEASE + 1.second).ago)
    assert @task.stale?
    assert_includes BulkTask.lost, @task
    chunks = 0
    while_clearing(->(_) { chunks += 1; BulkTask.where(id: @task.id).update_all(lease_token: "another") }) { BulkTask.find(@task.id).run }
    assert_equal [ 1, 0, "another" ], [ chunks, *@task.reload.values_at(:done, :lease_token) ]
  end

  test "a job that fails gives its lease up, so its retry goes on at once; a restart ends every lease" do
    assert_raises(RuntimeError) { while_clearing(->(_) { raise "no" }) { @task.run } }
    assert_nil @task.reload.lease_token
    @task.run
    assert @task.finished?

    @task.update_columns(state: "running", lease_token: "gone", leased_at: Time.current)
    ResumeTasksJob.perform_now(all: true)
    assert_nil @task.reload.lease_token
  end

  test "a job told to stop between chunks gives its lease up and leaves the rest for the next server (#134)" do
    # datum's own hook among the worker's (Solid Queue registers one of its own too, in an order that depends on loading).
    hook = SolidQueue::Worker.lifecycle_hooks[:stop].find { it.source_location.first.end_with?("config/initializers/solid_queue_stop.rb") }
    chunks = []
    while_clearing(->(ids) { chunks << ids.size; hook.call(nil) }) { @task.run }
    assert BulkTask.stopping?
    assert_equal [ BulkTask::CHUNK ], chunks
    assert_equal [ "running", BulkTask::CHUNK, nil ], @task.reload.values_at(:state, :done, :lease_token)
  ensure
    BulkTask::STOPPING.make_false
  end

  test "stopped is final: a job left over from a read does nothing, and Copy the rest still goes on (#120)" do
    @task.update_columns(state: "running", updated_at: 2.minutes.ago) # its job waits to try again
    assert_enqueued_jobs(1, only: BulkTaskJob) { BulkTask.find(@task.id).picked_up }
    BulkTask.find(@task.id).stop # that job's last try failed
    chunks = []
    while_clearing(->(ids) { chunks << ids.size }) do
      perform_enqueued_jobs(only: BulkTaskJob)
      assert_equal [ [], "stopped", 0 ], [ chunks, *@task.reload.values_at(:state, :done) ]

      @task.enqueue # what every deliberate resume does
      assert_equal "queued", @task.reload.state
      perform_enqueued_jobs(only: BulkTaskJob)
    end
    assert_equal [ [ BulkTask::CHUNK, 1 ], "done" ], [ chunks, @task.reload.state ]
  end

  test "a job that has given up does not stop a task another job is working on, or one that is done (#120)" do
    failed = BulkTask.find(@task.id)
    while_clearing(->(_) { failed.stop }) { @task.run }
    assert_equal [ "done", BulkTask::CHUNK + 1, nil ], @task.reload.values_at(:state, :done, :message)
    failed.stop
    assert_equal "done", @task.reload.state
  end

  test "a read that began before a task stopped does not start it again (#120)" do
    @task.update_columns(state: "running", updated_at: 2.minutes.ago)
    read = BulkTask.progress.find(@task.id)
    BulkTask.find(@task.id).stop
    assert_no_enqueued_jobs(only: BulkTaskJob) { assert_equal "stopped", read.picked_up.state }
    assert_equal "stopped", @task.reload.state
  end

  private
    # Runs the block with each chunk's work calling seen first.
    def while_clearing(seen)
      call = Rows::Clear.instance_method(:call)
      Rows::Clear.define_method(:call) { |ids| seen.call(ids); call.bind_call(self, ids) }
      yield
    ensure
      Rows::Clear.define_method(:call, call)
    end
end
