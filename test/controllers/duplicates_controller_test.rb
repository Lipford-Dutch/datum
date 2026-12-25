require "test_helper"

class DuplicatesControllerTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
  end

  test "an editor can duplicate a table structure-only and with rows" do
    sign_in_as members(:editor)
    assert_difference -> { Page.where(kind: "table").count }, 1 do
      post page_duplicate_path(@jobs.table), params: { name: "Jobs Copy", include_rows: "0" }
    end
    copy = Page.where(kind: "table").order(:id).last
    assert_redirected_to page_path(copy)
    assert_equal "Jobs Copy", copy.title
    assert_equal 0, copy.live_rows.count

    post page_duplicate_path(@jobs.table), as: :json, params: { name: "Jobs With Rows", include_rows: true }
    assert_response :created
    with_rows = Page.find(response.parsed_body.dig("table", "id"))
    assert_equal [ "duplicate", 2 ], response.parsed_body["task"].values_at("kind", "total")
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal 2, with_rows.live_rows.count
  end

  test "with rows the copy's page shows how far they have got, and a copy that stopped can copy the rest" do
    sign_in_as members(:editor)
    post page_duplicate_path(@jobs.table), params: { name: "Jobs Later", include_rows: "1" }
    copy = Page.where(kind: "table").order(:id).last
    assert_redirected_to page_path(copy)
    assert_equal "Jobs Later is created. Its rows are being copied.", flash[:notice]

    get page_path(copy)
    assert_select "turbo-frame#duplicate_progress [role=status]", text: /Copying rows… 0 of 2 done./
    task = copy.bulk_tasks.sole
    task.stop
    get page_duplicate_path(copy)
    assert_select "[role=status] p", text: "The copy stopped after 0 of 2 rows."
    assert_select "form[action='#{page_duplicate_path(copy)}'] button", text: "Copy the rest"

    patch page_duplicate_path(copy)
    assert_redirected_to page_path(copy)
    perform_enqueued_jobs(only: BulkTaskJob)
    assert_equal [ "done", 2 ], [ task.reload.state, copy.live_rows.count ]
    get page_duplicate_path(copy)
    assert_select "[data-poll-visit-value='#{page_path(copy)}']", text: "Copied 2 rows into Jobs Later."
    get page_path(copy)
    assert_select "turbo-frame#duplicate_progress", count: 0
  end

  test "the page of a lost copy, queued or running, shows how far it got and starts it again (#120)" do
    sign_in_as members(:editor)
    %w[queued running].each do |state|
      copy = Tables::Duplicate.new(members(:editor), @jobs.table).call(name: "Lost #{state}", include_rows: true).table
      clear_enqueued_jobs
      copy.bulk_tasks.sole.update_columns(state: state, done: 1, updated_at: 2.minutes.ago)
      assert_enqueued_jobs(1, only: BulkTaskJob) { get page_duplicate_path(copy) }
      assert_response :success
      assert_select "[data-controller=poll] [role=status]", text: /Copying rows… 1 of 2 done./
      assert_equal "queued", copy.bulk_tasks.sole.state
    end
  end

  test "a copy of a restricted table cannot be seen or read by members outside its list" do
    outsider = Member.create!(name: "Sam Second", email: "sam@example.com", password: SessionTestHelper::PASSWORD, role: "editor")
    Sharing.new(members(:owner), @jobs.table).restrict
    Sharing.new(members(:owner), @jobs.table).add(members(:editor), "edit")
    sign_in_as members(:editor)
    get page_path(@jobs.table)
    assert_select "p.hint", text: "The copy will be restricted to the same members as Jobs."
    post page_duplicate_path(@jobs.table), params: { name: "Secret copy", include_rows: "1" }
    perform_enqueued_jobs(only: BulkTaskJob)
    copy = Page.find_by!(title: "Secret copy")
    assert_equal 2, copy.live_rows.count

    [ members(:viewer), outsider ].each do |member|
      sign_out
      sign_in_as member
      get page_path(copy)
      assert_response :not_found
      get page_rows_path(copy, format: :json)
      assert_response :not_found
    end
  end

  test "the dialog names the tables that will gain a link field, and unticking leaves the links out" do
    clients = create_jobs_table(title: "Clients", names: %w[Acme Birch])
    add_field(@jobs.table, "Client", "link", { "table" => clients.table.id })
    sign_in_as members(:owner)
    get page_path(@jobs.table)
    assert_select "#duplicate_links_hint", text: "Clients will gain a link field to the copy."
    assert_select "input[type=checkbox][name=copy_links][checked]"

    assert_no_difference -> { clients.table.fields.count } do
      post page_duplicate_path(@jobs.table), params: { name: "No links", copy_links: "0" }
    end
    assert_equal "No links is created. Not copied: Client.", flash[:notice]
  end

  test "a viewer gets 404 when trying to duplicate a table" do
    sign_in_as members(:viewer)
    assert_no_difference -> { Page.where(kind: "table").count } do
      post page_duplicate_path(@jobs.table), params: { name: "Nope" }
    end
    assert_response :not_found
  end

  test "a copy that could not copy every value says so on its page, without reloading it away" do
    vals = @jobs.fence.values.merge(@jobs.price.key => "not a number")
    @jobs.fence.update_columns(vals: JSON.generate(vals))
    sign_in_as members(:editor)
    post page_duplicate_path(@jobs.table), params: { name: "Lossy", include_rows: "1" }
    copy = Page.find_by!(title: "Lossy")
    perform_enqueued_jobs(only: BulkTaskJob)

    get page_duplicate_path(copy)
    assert_select "[data-poll-visit-value]", count: 0
    assert_select "p.flash--alert[role=status]", text: "Copied 2 rows into Lossy. 1 value could not be copied: 1 in Price."
    get page_path(copy)
    assert_select "turbo-frame#duplicate_progress p", text: /1 value could not be copied: 1 in Price/
  end
end
