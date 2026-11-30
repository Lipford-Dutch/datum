require "test_helper"

# M11 meets M13: an import's rows go through the write path, so a webhook on
# the table hears row.created for each, queued with the rows in each chunk's
# transaction; and each webhook's one drain job sends them, so a 10,000-row
# import queues one job per webhook, not one per row or per chunk. Agents
# reach M13 through the API's search only: the web's import, export and
# search read a session, never a token, and the workspace export is for
# people who are owners.
class ImportWebhooksTest < ActionDispatch::IntegrationTest
  BOUND = 60.0 # seconds of this process's processor time for 10,000 rows with a webhook (M15: not the wall clock)

  test "a 10,000-row import queues a delivery per row and one drain job per webhook, and stays quick" do
    listener = WebhookListener.new
    hooks = Array.new(2) { create_webhook(listener.url) }
    content = "Name,Qty\n" + (1..10_000).map { "Row #{it},#{it}\n" }.join
    import = upload_import(content)
    import.start!

    started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
    perform_enqueued_jobs(only: BulkTaskJob)
    took = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    puts "10,000 rows with two webhooks: #{took.round(1)} s" if ENV["SHOW_TIMES"]

    assert_equal "done", import.reload.state
    assert_equal 20_000, Delivery.where(event: "row.created").count, "a row.created per row per webhook"
    drains = enqueued_jobs.count { it["job_class"] == "DeliverWebhooksJob" }
    assert_equal hooks.size, drains, "one drain job per webhook"
    assert_operator took, :<, BOUND
  ensure
    listener&.close
  end

  test "the web's import, export and search take no token; the workspace export is for people" do
    agent, token = create_agent(members(:owner), role: "owner")
    headers = { "Authorization" => "Bearer #{token}" }
    jobs = create_jobs_table
    [ search_path(q: "roof"), new_import_path, exports_path, page_view_export_path(jobs.table, jobs.table.default_view),
      export_download_path(token: "x") ].each do |path|
      get path, headers: headers
      assert_redirected_to new_session_url, path
    end
    post imports_path, params: { file: uploaded("Name\nRoof\n") }, headers: headers
    assert_redirected_to new_session_url
    assert_raises(Access::Denied) { WorkspaceExport.start(agent) }
  end
end
