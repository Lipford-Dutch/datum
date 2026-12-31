require "test_helper"
require "open3"
require "puma"
require "puma/configuration"

# #134: when a server starts it owns its data folder, so a task whose lease
# a stopped server still held goes on at once, not when the lease runs out.
# That happens in Puma's own boot (config/puma.rb), which every server
# runs, and never when the app loads for a console, a runner or a rake task.
class ResumeAtBootTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    rows = Rows::Write.new(members(:owner)).create_rows(@jobs.table, Array.new(3) { { @jobs.name.key => "Job #{it}", @jobs.price.key => "5" } })
    @task = BulkTask.create!(kind: "clear", table: @jobs.table, member: members(:owner), items: rows.map { it.row.id },
      total: rows.size, options: { "keys" => [ @jobs.price.key ] }, state: "running")
    @task.update_columns(lease_token: "another process", leased_at: 3.seconds.ago, updated_at: 3.seconds.ago)
  end

  test "a task with a live lease from a server that stopped goes on as soon as Puma has booted" do
    assert @task.leased?
    puma = Puma::Configuration.new({}, { config_files: [ Rails.root.join("config/puma.rb").to_s ] })
    puma.load
    perform_enqueued_jobs { puma.events.fire_after_booted! }
    assert @task.reload.finished?
    assert_nil @task.lease_token
  end

  test "files of exports no longer to be downloaded are removed as soon as Puma has booted" do
    export = WorkspaceExport.create!(member: members(:owner), state: "running")
    export.update_column(:updated_at, (WorkspaceExport::STALE + 1.minute).ago)
    puma = Puma::Configuration.new({}, { config_files: [ Rails.root.join("config/puma.rb").to_s ] })
    puma.load
    perform_enqueued_jobs { puma.events.fire_after_booted! }
    assert_equal "failed", export.reload.state
  end

  test "a runner, like a console or a rake task, loads the app and queues nothing" do
    script = %(puts ActiveJob::Base.queue_adapter.enqueued_jobs.map { it["job_class"] }.inspect)
    out, status = Open3.capture2e({ "RAILS_ENV" => "test" }, "bin/rails", "runner", script, chdir: Rails.root.to_s)
    assert status.success?, out
    assert_equal "[]", out.lines.map(&:strip).grep(/\A\[/).last
  end
end
