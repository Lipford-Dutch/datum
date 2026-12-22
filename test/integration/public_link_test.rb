require "test_helper"

# A public link, made through the share page and opened signed out: it shows
# its page and everything under it, read only, with no member names and no
# editing controls, and answers 404 once switched off.
class PublicLinkTest < ActionDispatch::IntegrationTest
  MEMBER_NAMES = [ "Olive Owner", "Eddie Editor", "Vera Viewer", "Fran Former" ].freeze

  setup do
    @log = Rails.root.join("log/test.log")
    @log_start = File.size?(@log).to_i
    @projects = pages(:projects)
    @image = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "plan.png", content_type: "image/png")
    pages(:plans).update!(body: ActionText::Content.new("<p>The plans</p>").append_attachables([ @image ]))
    @jobs = create_jobs_table(parent: pages(:plans))
    @lead = add_field(@jobs.table, "Lead", "person")
    @photos = add_field(@jobs.table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("site photo"), "text/plain", original_filename: "site.txt")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @lead.key => members(:editor).id, @photos.key => [ upload ] })
    @photo = @jobs.roof.reload.files.sole.blob

    sign_in_as members(:editor)
    post page_public_link_path(@projects)
    @url = flash[:link]
    @token = Rack::Utils.parse_query(URI(@url).query).fetch("token")
    sign_out
  end

  test "signed out, the link shows its page and everything under it" do
    get @url
    assert_response :success
    assert_select "h1", "Projects"
    assert_select "a[href=?]", public_page_path(pages(:plans), token: @token), text: "Plans"

    get public_page_path(pages(:plans), token: @token)
    assert_select "h1", "Plans"
    assert_select "a[href=?]", public_page_path(@jobs.table, token: @token), text: "Jobs"
    get public_page_path(pages(:drawings), token: @token)
    assert_response :success

    get public_page_path(@jobs.table, token: @token)
    assert_equal %w[Roof Fence], css_select("table.rows-table th[scope=row] a").map(&:text)
    assert_select "th[scope=col]", text: "Lead", count: 0

    get public_page_path(@jobs.roof, token: @token)
    assert_select "h1", "Roof"
    assert_select "a.file-link", "site.txt"
  end

  test "it shows no member names, no sidebar and no editing controls, and is never indexed" do
    [ @url, public_page_path(pages(:plans), token: @token), public_page_path(@jobs.table, token: @token),
      public_page_path(@jobs.roof, token: @token) ].each do |url|
      get url
      assert_response :success, url
      MEMBER_NAMES.each { assert_no_match it, response.body, "#{it} on #{url}" }
      assert_select "form, input, button, textarea, select, script", count: 0
      assert_select "#sidebar", count: 0
      assert_select "meta[name=robots][content*=noindex]"
      assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
      assert_equal "no-referrer", response.headers["Referrer-Policy"]
    end
  end

  test "files under the page are served through the link, and nothing else is" do
    get public_page_path(pages(:plans), token: @token)
    src = css_select(".page-body img").sole["src"]
    assert_equal public_file_path(@image.signed_id, token: @token), src
    get src
    assert_response :success
    assert_equal @image.download, response.body
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]

    get public_file_path(@photo.signed_id, token: @token, disposition: "attachment")
    assert_equal "site photo", response.body

    get rails_blob_path(@photo)
    assert_redirected_to new_session_url, "the bare file URL still needs a member"

    elsewhere = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("handbook"), filename: "h.txt", content_type: "text/plain")
    pages(:handbook).update!(body: ActionText::Content.new("<p>H</p>").append_attachables([ elsewhere ]))
    get public_file_path(elsewhere.signed_id, token: @token)
    assert_response :not_found
    get public_file_path(@photo.signed_id)
    assert_response :not_found
  end

  test "a page restricted below the linked page is not shown through the link" do
    Sharing.new(members(:owner), pages(:drawings)).restrict
    get public_page_path(pages(:plans), token: @token)
    assert_no_match "Drawings", response.body
    get public_page_path(pages(:drawings), token: @token)
    assert_response :not_found
  end

  test "a page outside the link, an unknown link and a switched-off link answer 404" do
    get public_page_path(pages(:handbook), token: @token)
    assert_response :not_found
    get public_link_page_path(token: "not-the-token")
    assert_response :not_found
    get public_link_page_path
    assert_response :not_found

    sign_in_as members(:editor)
    delete page_public_link_path(@projects)
    sign_out
    [ @url, public_page_path(pages(:plans), token: @token), public_file_path(@image.signed_id, token: @token) ].each do |url|
      get url
      assert_response :not_found, url
    end
  end

  test "a public page answers HTML only; any other format is 404" do
    %w[json xml txt].each do |format|
      get public_page_path(pages(:plans), format: format, token: @token)
      assert_response :not_found, format
      get public_link_page_path(format: format, token: @token)
      assert_response :not_found, format
    end
    get public_page_path(pages(:plans), token: @token), headers: { "Accept" => "application/json" }
    assert_response :not_found
    get public_page_path(pages(:plans), token: @token), headers: { "Accept" => "*/*" }
    assert_response :success, "a client that takes anything gets the page"
  end

  test "the raw token is in no log and no database table" do
    get @url
    get public_page_path(@jobs.roof, token: @token)
    get public_file_path(@photo.signed_id, token: @token)

    log = log_since_setup
    assert_includes log, "/public?token=[FILTERED]", "the log was read"
    assert_not_includes log, @token
    connection = ActiveRecord::Base.connection
    held = connection.tables.any? do |table|
      connection.select_rows("SELECT * FROM #{connection.quote_table_name(table)}").flatten.any? { it.to_s.include?(@token) }
    end
    assert_not held, "a table holds the token"
  end

  test "requests through a link are rate limited per address and per link" do
    Public::BaseController::BY_ADDRESS.times { get public_link_page_path(token: "guess") }
    get @url
    assert_response :too_many_requests

    Rails.cache.clear
    Public::BaseController::BY_LINK.times { |i| get @url, env: { "REMOTE_ADDR" => "10.0.#{i / 250}.#{i % 250}" } }
    get @url, env: { "REMOTE_ADDR" => "10.9.9.9" }
    assert_response :too_many_requests
  end

  test "an editor of the page can make and switch off its link; a viewer cannot" do
    sign_in_as members(:viewer)
    post page_public_link_path(@projects)
    assert_response :not_found
    delete page_public_link_path(@projects)
    assert_response :not_found
    get @url
    assert_response :success, "the link the editor made still works"
  end

  test "a field worked out from a person field, however far away, is shown nowhere through the link" do
    owner = members(:owner)
    table = @jobs.table
    lead_text = add_field(table, "Lead text", "formula", { "formula" => "\"by \" & {Lead}" })
    add_field(table, "Lead again", "formula", { "formula" => "UPPER({Lead text})" })
    visits = Page.add_table(created_by: owner, parent: pages(:plans), title: "Visits")
    link = add_field(visits, "Job", "link", { "table" => table.id })
    add_field(visits, "Job lead", "lookup", { "link" => link.key, "field" => @lead.key })
    add_field(visits, "Job lead text", "lookup", { "link" => link.key, "field" => lead_text.key })
    add_field(visits, "Leads", "rollup", { "link" => link.key, "field" => lead_text.key, "function" => "count_filled" })
    shout = add_field(visits, "Shout", "formula", { "formula" => "\"!\" & {Job lead text}" })
    add_field(visits, "Price twice", "formula", { "formula" => "{Job} & \"!\"" })
    visit = Rows::Write.new(owner).create(visits, visits.fields.first.key => "Monday", link.key => [ @jobs.roof.id ]).row
    assert_match "Eddie Editor", Page.find(visit.id).values[shout.key], "members see it"
    pages(:drawings).update!(body: ActionText::Content.new("").append_attachables([ table.views.first, visits.views.first ]))

    [ public_page_path(table, token: @token), public_page_path(@jobs.roof, token: @token), public_page_path(visits, token: @token),
      public_page_path(visit, token: @token), public_page_path(pages(:drawings), token: @token) ].each do |url|
      get url
      assert_response :success, url
      assert_no_match(/eddie|editor/i, response.body, url)
      [ "Lead text", "Lead again", "Job lead", "Leads", "Shout" ].each { assert_no_match it, response.body, "#{it} on #{url}" }
    end
    assert_select ".embed", 2
    get public_page_path(visits, token: @token)
    assert_match "Roof!", response.body, "a field worked out from no person is shown"
  end

  test "a table's batch past the end shows the last page that has rows, or page 1 when there are none (#128)" do
    get public_page_path(@jobs.table, token: @token, batch: 999999)
    assert_response :success
    assert_includes response.body, "Rows 1 to 2 of 2 rows"
    assert_select "a", text: "Previous rows", count: 0
    Rows::Write.new(members(:owner)).trash(@jobs.roof)
    Rows::Write.new(members(:owner)).trash(@jobs.fence)
    get public_page_path(@jobs.table, token: @token, batch: 5)
    assert_includes response.body, "This table has no rows yet."
    assert_select "a", text: "Previous rows", count: 0
  end

  test "any batch, however large or odd, is answered" do
    [ @jobs.table, pages(:plans) ].each do |page|
      [ "99999999999999999999999", "200002", "-1", "0", "x" ].each do |batch|
        get public_page_path(page, token: @token, batch: batch)
        assert_response :success, batch
      end
      get public_page_path(page), params: { token: @token, batch: { a: 1 } }
      assert_response :success
      get public_page_path(page), params: { token: @token, batch: [ "2" ] }
      assert_response :success
    end
  end

  private
    # What the log gained during the test. The log rotates at 100 MB (Rails'
    # default); when it did meanwhile, the new file holds all of it.
    def log_since_setup
      start = File.size(@log) < @log_start ? 0 : @log_start
      File.binread(@log, nil, start)
    end
end
