require "test_helper"

# Views embedded in a page body: stored as a reference, drawn live for
# whoever is looking through Access, a placeholder when it cannot be shown.
class EmbedsTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @grid = @jobs.table.views.first
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Job requests").view
    @page = pages(:handbook)
    sign_in_as members(:editor)
  end

  test "an embed is stored as its reference alone, a few bytes, and shown live" do
    save_body "<p>Our jobs</p>#{embed(@grid, content: "Jobs · All rows")}"
    assert_response :success

    stored = Page.find(@page.id).body.body.to_html
    assert_includes stored, @grid.attachable_sgid
    assert_not_includes stored, "Jobs", "no copy of the table's name or data"
    assert_operator stored.bytesize, :<, 400

    get page_path(@page)
    assert_select ".embed--grid [data-controller=grid][data-grid-table-value='#{@jobs.table.id}']"
    assert_select ".embed__head a[href=?]", page_view_path(@jobs.table, @grid), "All rows"
    assert_select ".row-panel", 0, "an embedded grid opens a row as its page"
    assert_no_match @grid.attachable_sgid, response.body, "the reference is not sent back when shown"
    assert_select "a", "Edit the body"

    get page_path(@page, edit: "body")
    assert_select "lexxy-editor[value*=?]", "Embedded view: \\u003cstrong\\u003eJobs"
  end

  test "several embeds on one page each work, a form among them" do
    other = Page.add_table(created_by: members(:owner), title: "Crews")
    save_body "#{embed(@grid)}<p>and</p>#{embed(@form)}#{embed(other.views.first)}"
    get page_path(@page)
    assert_select ".embed", 3
    assert_select ".embed--grid [data-grid-table-value='#{@jobs.table.id}']"
    assert_select ".embed--grid [data-grid-table-value='#{other.id}']"
    assert_select ".embed--form turbo-frame#form_#{@form.id} form[action=?]", page_view_submission_path(@jobs.table, @form)

    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "From the handbook" } }
    assert_redirected_to page_view_path(@jobs.table, @form, sent: 1)
    assert @jobs.table.live_rows.exists?(title: "From the handbook")
  end

  test "a table's own row can embed it" do
    roof = @jobs.roof
    patch page_body_path(roof), params: { page: { body: embed(@grid), body_version: 0 } }, as: :json
    assert_response :success
    get page_path(roof)
    assert_select ".embed--grid [data-grid-table-value='#{@jobs.table.id}']"
  end

  test "a reader who may not view the table sees a placeholder and no table name in the page source" do
    save_body embed(@grid)
    Sharing.new(members(:owner), @jobs.table).restrict

    [ page_path(@page), page_path(@page, edit: "body") ].each do |path|
      get path
      assert_response :success
      assert_match(/A table you cannot see|a table you cannot see/, response.body)
      assert_no_match "Jobs", response.body, path
      assert_no_match "All rows", response.body, path
    end
  end

  test "an embed of a table the member cannot see cannot be saved into a body" do
    Sharing.new(members(:owner), @jobs.table).restrict
    save_body embed(@grid)
    assert_response :unprocessable_entity
    assert_equal [ "This page would show a view of a table you cannot see. Remove it, and save." ], response.parsed_body["errors"] || [ response.parsed_body["error"] ]
  end

  test "an embed is decided by what its reference resolves to, not by the tag's content type" do
    Sharing.new(members(:owner), @jobs.table).restrict
    bare = %(<action-text-attachment sgid="#{@grid.attachable_sgid}"></action-text-attachment>)
    disguised = %(<action-text-attachment sgid="#{@grid.attachable_sgid}" content-type="image/png"></action-text-attachment>)
    [ bare, disguised ].each do |html|
      save_body html
      assert_response :unprocessable_entity
      assert_equal "This page would show a view of a table you cannot see. Remove it, and save.", response.parsed_body["error"]
    end

    sign_in_as members(:owner)
    save_body bare
    assert_response :success
    assert_includes Page.find(@page.id).body.body.to_html, %(content-type="#{Embeds::CONTENT_TYPE}"), "the stored tag is normalised"
  end

  test "a mention is decided by what it refers to too" do
    Sharing.new(members(:owner), @page).restrict
    sign_in_as members(:owner)
    save_body %(<p>For <action-text-attachment sgid="#{members(:viewer).attachable_sgid}"></action-text-attachment></p>)
    assert_response :unprocessable_entity
    assert_equal "Vera Viewer cannot see this page, so they cannot be mentioned here.", response.parsed_body["error"]
  end

  test "a body holds only stored files, mentions and views; anything else is refused with a sentence" do
    [ %(<action-text-attachment url="https://elsewhere.example/x.png" content-type="image/png"></action-text-attachment>),
      %(<action-text-attachment content-type="text/html" content="&lt;b&gt;hi&lt;/b&gt;"></action-text-attachment>),
      %(<action-text-attachment sgid="forged" content-type="#{Embeds::CONTENT_TYPE}"></action-text-attachment>),
      %(<action-text-attachment sgid="#{@jobs.roof.to_sgid(for: "attachable")}"></action-text-attachment>) ].each do |html|
      save_body "<p>Hi</p>#{html}"
      assert_response :unprocessable_entity, html
      assert_match "datum cannot keep here", response.parsed_body["error"]
    end
    assert_predicate Page.find(@page.id).body, :blank?
  end

  test "a page already holding tags without their content type opens, for its editors too" do
    mention = %(<action-text-attachment sgid="#{members(:viewer).attachable_sgid}"></action-text-attachment>)
    @page.update!(body: ActionText::Content.new("<p>Hi #{mention}</p>#{%(<action-text-attachment sgid="#{@grid.attachable_sgid}"></action-text-attachment>)}"))
    get page_path(@page)
    assert_response :success
    assert_select ".embed--grid [data-grid-table-value='#{@jobs.table.id}']"
    get page_path(@page, edit: "body")
    assert_response :success
    assert_select "lexxy-editor"

    save_body Page.find(@page.id).body.body.to_html
    assert_response :success, "saved again, the tags are normalised"
    assert_includes Page.find(@page.id).body.body.to_html, %(content-type="#{Mentions::CONTENT_TYPE}")
  end

  test "an embed of a view deleted since stays in the body, which can still be saved" do
    save_body embed(@form)
    Views::Edit.new(members(:owner), @jobs.table).delete(@form)
    save_body "<p>More</p>#{Page.find(@page.id).body.body.to_html}"
    assert_response :success
    get page_path(@page)
    assert_select "p.embed__placeholder", "This view is no longer available."
  end

  test "a deleted view, or a trashed table, shows a plain placeholder" do
    save_body "#{embed(@form)}#{embed(@grid)}"
    Views::Edit.new(members(:owner), @jobs.table).delete(@form)
    get page_path(@page)
    assert_select "p.embed__placeholder", "This view is no longer available."
    assert_select ".embed--grid", 1

    @jobs.table.trash
    get page_path(@page)
    assert_select "p.embed__placeholder", { text: "This view is no longer available.", count: 2 }
  end

  test "an embed of a restricted table in the trash stays hidden rather than revealing it was trashed" do
    secret = Page.add_table(created_by: members(:owner), title: "Payroll")
    view = secret.views.first
    Sharing.new(members(:owner), secret).restrict
    sign_in_as members(:owner)
    save_body embed(view)
    secret.trash

    sign_in_as members(:editor)
    assert_equal :hidden, Embeds.state(view, Access.new(members(:editor)))
    get page_path(@page)
    assert_select "p.embed__placeholder", "A table you cannot see"
  end

  test "the picker lists the tables the member may view, then a table's views" do
    secret = Page.add_table(created_by: members(:owner), title: "Payroll")
    Sharing.new(members(:owner), secret).restrict
    get page_embeds_path(@page)
    assert_select "turbo-frame#embed_picker a", "Jobs"
    assert_no_match "Payroll", response.body
    get page_embeds_path(@page, filter: "jo")
    assert_select "turbo-frame#embed_picker a", "Jobs"

    get page_embeds_path(@page, table: @jobs.table.id)
    assert_select "button[data-sgid=?]", @grid.attachable_sgid, /All rows/
    assert_select "button[data-sgid=?]", @form.attachable_sgid, /Job requests/
    get page_embeds_path(@page, table: secret.id)
    assert_response :not_found

    sign_in_as members(:viewer)
    get page_embeds_path(@page)
    assert_response :not_found, "only a member who may edit the page inserts anything"
  end

  test "through a public link, an embed shows only when its table is under the same link" do
    @jobs.table.update!(title: "Secret jobs")
    inside = create_jobs_table(parent: pages(:projects))
    @lead = add_field(inside.table, "Lead", "person")
    Rows::Write.new(members(:owner)).update(inside.roof, { @lead.key => members(:editor).id })
    pages(:projects).update!(body: ActionText::Content.new("<p>Work</p>#{embed(inside.table.views.first)}#{embed(@grid)}"))
    link = Sharing.new(members(:owner), pages(:projects)).create_link
    sign_out

    get public_link_page_path(token: link.token)
    assert_response :success
    assert_select ".embed .rows-table tbody tr", 2
    assert_select ".embed a[href=?]", public_page_path(inside.roof, token: link.token), "Roof"
    assert_select "p.embed__placeholder", "A table you cannot see"
    assert_no_match "Eddie Editor", response.body, "no person field"
    assert_select "[data-controller], script", 0
    assert_no_match "Secret jobs", response.body, "a table outside the link is not named"
  end

  test "five embeds of a 10,000 row table load quickly and fetch a bounded number of rows each" do
    big = Page.add_table(created_by: members(:owner), title: "Big")
    now = Time.current
    10_000.times.each_slice(2_000).with_index do |slice, s|
      Page.insert_all(slice.map { |i| { parent_id: big.id, kind: "row", title: "Row #{i}", position: i, vals: "{}", created_by_id: members(:owner).id, created_at: now, updated_at: now } })
    end
    views = [ big.views.first ] + 4.times.map { Views::Edit.new(members(:owner), big).create.view }
    save_body views.map { embed(it) }.join

    cold = seconds { get page_path(@page) } # the first request also compiles the templates
    elapsed = seconds { @rows = count_rows { get page_path(@page) } }
    puts "cold #{cold.round(3)} warm #{elapsed.round(3)}" if ENV["SHOW_TIMES"]
    assert_response :success
    assert_select ".embed--grid", 5
    assert_operator @rows, :<, 50, "the page draws the grids' frames (pages on the path, not rows); rows come as JSON"
    assert_operator elapsed, :<, 2.0

    elapsed = seconds { @rows = count_rows { views.each { get page_rows_path(big, format: :json), params: { view: it.id, offset: 0, limit: 200 } } } }
    assert_equal 200, response.parsed_body["rows"].size
    assert_operator @rows, :<=, 5 * (200 + 10), "one block of 200 per embed"
    assert_operator elapsed, :<, 5.0

    link = Sharing.new(members(:owner), @page).create_link
    big.move_to(parent: @page, sharing_confirmed: true, by: members(:owner))
    rows = count_rows { get public_link_page_path(token: link.token) }
    assert_select ".embed .rows-table tbody tr", 5 * EmbedsHelper::PUBLIC_ROWS
    assert_operator rows, :<=, 5 * (EmbedsHelper::PUBLIC_ROWS + 10)
  end

  private
    def embed(view, content: nil)
      %(<action-text-attachment sgid="#{view.attachable_sgid}" content-type="#{Embeds::CONTENT_TYPE}"#{%( content="#{ERB::Util.h(content.to_json)}") if content}></action-text-attachment>)
    end

    def save_body(html)
      version = Page.find(@page.id).body_version
      patch page_body_path(@page), params: { page: { body: html, body_version: version } }, as: :json
    end

    def seconds
      started = Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID)
      yield
      Process.clock_gettime(Process::CLOCK_PROCESS_CPUTIME_ID) - started
    end

    # How many rows were read from the database while the block ran.
    def count_rows
      rows = 0
      counter = ->(*, payload) { rows += payload[:record_count] if payload[:class_name] == "Page" }
      ActiveSupport::Notifications.subscribed(counter, "instantiation.active_record") { yield }
      rows
    end
end
