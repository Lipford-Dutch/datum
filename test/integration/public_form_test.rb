require "test_helper"

# A form's public link: switched on by an editor, shown once, sent signed out.
# It shows only the form, adds rows as the form, holds its limits, and
# answers 404 once off, regenerated, unknown, or when its table is trashed
# or restricted.
class PublicFormTest < ActionDispatch::IntegrationTest
  MEMBER_NAMES = [ "Olive Owner", "Eddie Editor", "Vera Viewer", "Fran Former" ].freeze

  setup do
    @log = Rails.root.join("log/test.log")
    @log_start = File.size?(@log).to_i
    @jobs = create_jobs_table
    @lead = add_field(@jobs.table, "Lead", "person")
    @photos = add_field(@jobs.table, "Photos", "attachment")
    @form = Views::Edit.new(members(:owner), @jobs.table).create("layout" => "form", "name" => "Job requests").view

    sign_in_as members(:editor)
    post page_view_form_link_path(@jobs.table, @form)
    @url = flash[:link]
    @token = Rack::Utils.parse_query(URI(@url).query).fetch("token")
    follow_redirect!
    assert_select ".link-box input[value=?]", @url
    get page_view_path(@jobs.table, @form)
    assert_select ".link-box", 0, "the link is shown once"
    sign_out
  end

  test "signed out, the link shows the form and nothing else" do
    get @url
    assert_response :success
    assert_equal "noindex, nofollow", response.headers["X-Robots-Tag"]
    assert_select "meta[name=robots][content='noindex, nofollow']"
    assert_select "h1", "Job requests" # the form is the whole page (M14: headings in order)
    assert_select "input[name='values[#{@jobs.name.key}]']"
    assert_select "select[name='values[#{@jobs.status.key}]'] option", %w[Empty Open Done].size
    assert_select "[name='values[#{@lead.key}]']", 0, "no person field: it would list the members"
    assert_select "[name='values[#{@photos.key}]']", 0, "no files unless the form takes them"
    assert_select "input[name=authenticity_token]", 0
    assert_select "nav.sidebar, script", 0
    MEMBER_NAMES.each { assert_no_match it, response.body }
    assert_no_match "Roof", response.body, "no rows"
    assert_no_match ">Jobs<", response.body, "not the table's name either"
    assert_nil response.headers["Set-Cookie"], "no session or cookie is started"
  end

  test "sent signed out, the row is the form's, not a member's" do
    post @url, params: { values: { @jobs.name.key => "Leak", @jobs.price.key => "90", @lead.key => members(:owner).id } }
    assert_redirected_to public_form_path(token: @token, sent: 1)
    follow_redirect!
    assert_select ".form-card__sent", /Thank you/

    row = @jobs.table.live_rows.find_by!(title: "Leak")
    assert_equal({ @jobs.name.key => "Leak", @jobs.price.key => 90 }, row.values)
    assert_nil row.created_by
    assert_equal [ [ nil, @form.id ] ], row.change_log.map { [ it.member_id, it.form_id ] }.uniq

    sign_in_as members(:owner)
    get page_activity_path(row)
    assert_match "Public form: Job requests set Name to Leak", response.body
  end

  test "a bad value comes back as a sentence beside its field, with what was typed" do
    post @url, params: { values: { @jobs.name.key => "Leak", @jobs.price.key => "lots" } }
    assert_response :unprocessable_entity
    assert_select "#form_#{@form.id}_problem_#{@jobs.price.key}", "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50."
    assert_select "input[value=Leak]"
    assert_equal 2, @jobs.table.live_rows.count
  end

  test "the public form needs no CSRF token, and member endpoints still do" do
    ActionController::Base.allow_forgery_protection = true
    post @url, params: { values: { @jobs.name.key => "Leak" } }
    assert_redirected_to public_form_path(token: @token, sent: 1)

    ActionController::Base.allow_forgery_protection = false
    sign_in_as members(:editor)
    ActionController::Base.allow_forgery_protection = true
    post page_view_submission_path(@jobs.table, @form), params: { values: { @jobs.name.key => "Forged" } }
    assert_response :unprocessable_entity
    assert_not @jobs.table.live_rows.exists?(title: "Forged")
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  test "only rows added count against the form: junk, refused sends and the honeypot cannot lock it" do
    40.times do |i|
      address = { "REMOTE_ADDR" => "10.1.#{i / 200}.#{i % 200 + 1}" }
      post @url, params: { values: { @jobs.name.key => "x", @jobs.price.key => "lots" } }, env: address
      post @url, params: { values: { @jobs.name.key => "x" }, Forms::Submission::HONEYPOT => "spam" }, env: address
    end
    stub_rows_limit(3) do
      3.times { |i| post @url, params: { values: { @jobs.name.key => "real #{i}" } }, env: { "REMOTE_ADDR" => "10.2.0.#{i + 1}" } }
      assert_equal 3, @jobs.table.live_rows.where("title LIKE 'real %'").count, "40 junk attempts did not use the form up"
      post @url, params: { values: { @jobs.name.key => "fourth" } }, env: { "REMOTE_ADDR" => "10.3.0.1" }
      assert_response :too_many_requests
      assert_match "Too many forms sent", response.body
      assert_not @jobs.table.live_rows.exists?(title: "fourth")
    end
  end

  test "sending is limited per address and, separately, per form" do
    Public::FormsController::SENDS_BY_ADDRESS.times { post @url, params: { values: { @jobs.name.key => "x" } } }
    post @url, params: { values: { @jobs.name.key => "one too many" } }
    assert_response :too_many_requests
    assert_not @jobs.table.live_rows.exists?(title: "one too many")
    get @url
    assert_response :success, "reading the form is not sending it"

    Rails.cache.clear
    Public::FormsController::ROWS_BY_FORM.times { |i| post @url, params: { values: { @jobs.name.key => "y" } }, env: { "REMOTE_ADDR" => "10.0.0.#{i + 1}" } }
    post @url, params: { values: { @jobs.name.key => "from elsewhere" } }, env: { "REMOTE_ADDR" => "10.9.9.9" }
    assert_response :too_many_requests
    assert_not @jobs.table.live_rows.exists?(title: "from elsewhere")
  end

  test "the honeypot: a robot that fills it is thanked and nothing is written" do
    post @url, params: { values: { @jobs.name.key => "Cheap pills" }, Forms::Submission::HONEYPOT => "http://spam.example" }
    assert_redirected_to public_form_path(token: @token, sent: 1)
    assert_not @jobs.table.live_rows.exists?(title: "Cheap pills")
  end

  test "a request over the size limit is refused, with a sentence, before Rails reads it" do
    post @url, params: { values: { @jobs.name.key => "x" * (Forms::Submission::MAXIMUM_REQUEST_BYTES + 1) } }
    assert_response :content_too_large
    assert_match "This form is too large to send.", response.body
    # Sent already encoded: the test client's own encoding of 5 MB runs a
    # regexp over it that a busy machine can push past Regexp.timeout.
    post @url, params: "values%5B#{@jobs.name.key}%5D=#{"x" * 5.megabytes}", headers: { "CONTENT_TYPE" => "application/x-www-form-urlencoded" }
    assert_response :content_too_large, "urlencoded, not Rails' 400"
    post @url, params: { values: { @jobs.name.key => "y", @photos.key => [ Rack::Test::UploadedFile.new(StringIO.new("z" * 2.megabytes), "text/plain", original_filename: "big.txt") ] } }
    assert_response :content_too_large, "multipart, from a form that takes no files"
    assert_equal 2, @jobs.table.live_rows.count

    Views::Edit.new(members(:owner), @jobs.table).update(@form, "form" => { "public_files" => "true" })
    post @url, params: { values: { @jobs.name.key => "y", @photos.key => [ "", Rack::Test::UploadedFile.new(StringIO.new("z" * 2.megabytes), "text/plain", original_filename: "notes.txt") ] } }
    assert_redirected_to public_form_path(token: @token, sent: 1), "a form that takes files takes a bigger request"
  end

  test "files, when the form takes them, are limited, and never served back to the public" do
    edit = Views::Edit.new(members(:owner), @jobs.table)
    edit.update(@form, "form" => { "public_files" => "true" })
    get @url
    assert_select "input[type=file][name='values[#{@photos.key}][]']"

    big = Rack::Test::UploadedFile.new(StringIO.new("x" * 20), "text/plain", original_filename: "big.txt")
    post @url, params: { values: { @jobs.name.key => "Shed", @photos.key => [ "", fixture_png ] } }
    assert_redirected_to public_form_path(token: @token, sent: 1)
    blob = @jobs.table.live_rows.find_by!(title: "Shed").files.sole.blob

    get public_file_path(blob.signed_id, token: @token)
    assert_response :not_found, "a form's link opens no file"
    get rails_blob_path(blob)
    assert_redirected_to new_session_path
    get @url + "&sent=1"
    assert_no_match blob.filename.to_s, response.body

    post @url, params: { values: { @jobs.name.key => "Barn", @photos.key => [ "", fixture_png, fixture_png, fixture_png, big ] } }
    assert_response :unprocessable_entity
    assert_select "#form_#{@form.id}_problem_#{@photos.key}", "Photos takes at most 3 files."
  end

  test "a switched-off, regenerated or unknown link answers 404" do
    edit = Views::Edit.new(members(:owner), @jobs.table)
    newer = edit.switch_on_form_link(@form)
    [ :get, :post ].each do |verb|
      send(verb, @url)
      assert_response :not_found, "#{verb}: the old link stopped working when a new one was made"
    end
    get public_form_path(token: newer)
    assert_response :success

    edit.switch_off_form_link(@form)
    get public_form_path(token: newer)
    assert_response :not_found
    [ nil, "", "guess" ].each do |token|
      get public_form_path(token: token)
      assert_response :not_found
    end
  end

  test "a page's public link token opens no form, and a form's token opens no page" do
    page_link = Sharing.new(members(:owner), pages(:handbook)).create_link
    get public_form_path(token: page_link.token)
    assert_response :not_found
    get public_link_page_path(token: @token)
    assert_response :not_found
  end

  test "the table trashed or restricted switches the form off" do
    Sharing.new(members(:owner), @jobs.table).restrict
    get @url
    assert_response :not_found
    post @url, params: { values: { @jobs.name.key => "x" } }
    assert_response :not_found

    Sharing.new(members(:owner), @jobs.table).open
    get @url
    assert_response :success
    @jobs.table.trash
    get @url
    assert_response :not_found
  end

  test "the raw token is in no log and no database table" do
    get @url
    post @url, params: { values: { @jobs.name.key => "Leak" } }

    log = log_since_setup
    assert_includes log, "/public/form?token=[FILTERED]", "the log was read"
    assert_not_includes log, @token
    connection = ActiveRecord::Base.connection
    held = connection.tables.any? do |table|
      connection.select_rows("SELECT * FROM #{connection.quote_table_name(table)}").flatten.any? { it.to_s.include?(@token) }
    end
    assert_not held, "a table holds the token"
  end

  test "a viewer cannot switch the link on or off" do
    sign_in_as members(:viewer)
    post page_view_form_link_path(@jobs.table, @form)
    assert_response :not_found
    delete page_view_form_link_path(@jobs.table, @form)
    assert_response :not_found
    get @url
    assert_response :success
  end

  test "every public form route asks Access and answers 404 without the form's link" do
    page_link = Sharing.new(members(:owner), pages(:handbook)).create_link
    [ nil, "not-a-token", page_link.token ].each do |token|
      %i[get post].each do |verb|
        checks = 0
        ActiveSupport::Notifications.subscribed(->(*) { checks += 1 }, "check.access") do
          send(verb, public_form_path, params: { token: token }.compact)
        end
        assert_response :not_found, "#{verb} with #{token.inspect}"
        assert_operator checks, :>, 0
      end
    end
  end

  private
    def stub_rows_limit(value)
      old = Public::FormsController::ROWS_BY_FORM
      Public::FormsController.send(:remove_const, :ROWS_BY_FORM)
      Public::FormsController.const_set(:ROWS_BY_FORM, value)
      yield
    ensure
      Public::FormsController.send(:remove_const, :ROWS_BY_FORM)
      Public::FormsController.const_set(:ROWS_BY_FORM, old)
    end

    def fixture_png
      Rack::Test::UploadedFile.new(Rails.root.join("public/icon.png"), "image/png", true)
    end

    def log_since_setup
      start = File.size(@log) < @log_start ? 0 : @log_start
      File.binread(@log, nil, start)
    end
end
