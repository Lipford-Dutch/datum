require "test_helper"

# Every address a stored file has, for every kind of asker: who gets the
# file, who gets 404 and who is sent to sign in (Access#allow_file?). A file
# that cannot be shown gets one answer whatever the reason.
class FileAnswersTest < ActionDispatch::IntegrationTest
  setup do
    owner = members(:owner)
    @open, @private, @shared, @trashed, @under_link, @cut_off, @loose, @gone, @shown, @other_field, @left_out, @row_notes, @hidden_row = %w[
      open private shared trashed under_link cut_off loose gone shown other_field left_out row_notes hidden_row ].map { blob("#{it}.png") }
    page(@open)
    Sharing.new(owner, page(@private)).restrict
    shared = page(@shared)
    Sharing.new(owner, shared).then { it.restrict; it.add(members(:editor), "view") }
    page(@trashed).trash(by: owner)
    linked = Page.create!(title: "Linked", created_by: owner)
    page(@under_link, parent: linked)
    Sharing.new(owner, page(@cut_off, parent: linked)).restrict
    @page_token = Sharing.new(owner, linked).create_link.token
    table_with_a_shared_view
    @gone.destroy!
    _, @agent_token = create_agent(members(:editor))
  end

  test "who gets a file, at every address" do
    assert_each_gets_theirs
  end

  test "a file that cannot be shown gets one answer whatever the reason" do
    assert_one_answer_for_the_rest
  end

  test "both hold where the stored lists of files have something in them that is no file's id (#248)" do
    Page.rows.select { it.files.any? }.each do |row|
      lists = row.parent.fields.select { it.type == "attachment" }.to_h { [ it.key, [ 5, nil, { "a" => 1 }, "no id", *row.values[it.key] ] ] }
      row.update_columns(vals: row.values.merge(lists).to_json)
    end
    assert_each_gets_theirs
    reset!
    assert_one_answer_for_the_rest
  end

  test "a view's link gives that one answer too once its table is in the trash (#248)" do
    Page.find_by!(title: "Jobs").trash(by: members(:owner))
    assert_alike "a view's link", [ @shown, @open, @other_field, @left_out, @row_notes, @private, @trashed, @gone, never_was ].map { public_file_path(it.signed_id, token: @view_token) }
  end

  test "no file is allowed under a view's link once its table is in the trash (#248)" do
    allowed = -> { Access.new(nil, link: Share.find_link(@view_token)).allow_file?(@shown) }
    assert allowed.()
    Page.find_by!(title: "Jobs").trash(by: members(:owner))
    assert_equal false, allowed.()
  end

  test "something in a stored list of files that is no file's id is passed over, where the file opens and where it is listed (#248)" do
    row = Page.rows.find { |page| page.files.any? { it.blob_id == @shown.id } }
    key = row.parent.fields.find_by!(name: "Photos").key
    row.update_columns(vals: row.values.merge(key => [ 5, nil, { "a" => 1 }, "no id", *row.values[key] ]).to_json)
    assert_equal :file, ask(public_file_path(@shown.signed_id, token: @view_token))
    view = View.find_by!(name: "Kept")
    pages = [ public_view_path(view, token: @view_token), public_view_row_path(view, row, token: @view_token) ]
    sign_in_as members(:owner)
    [ *pages, page_path(row) ].each { |url| get(url) && assert_response(:success, url) }
  end

  test "a change to files beside something in the list that is no file is told in the row's activity (#281)" do
    row = Page.rows.find { |page| page.files.any? { it.blob_id == @shown.id } }
    key = row.parent.fields.find_by!(name: "Photos").key
    row.update_columns(vals: row.values.merge(key => [ 5, *row.values[key] ]).to_json)
    assert Rows::Write.new(members(:owner)).update(row.reload, { key => { "add" => [ blob("added.png").signed_id ], "remove" => [] } }).ok?
    sign_in_as members(:owner)
    get page_activity_path(row)
    assert_response :success
    assert_match "added.png", response.body
  end

  test "a file is looked up by index, whatever the number of pages" do
    top = Page.create!(title: "Top", created_by: members(:owner))
    Page.insert_all!(3000.times.map { { parent_id: top.id, title: "Page #{it}", kind: "page", position: it, created_by_id: members(:owner).id } })
    asking = { @open => Access.new(members(:viewer)), @under_link => Access.new(nil, link: Share.find_link(@page_token)), @shown => Access.new(nil, link: Share.find_link(@view_token)) }
    asking.each { |file, access| assert_no_table_scan(matching: /active_storage_attachments/) { assert access.allow_file?(file) } }
  end

  test "a file that many pages hold takes work for each page, and no more" do
    work = [ 50, 200 ].map do |count|
      file = blob("held.png")
      count.times { Sharing.new(members(:owner), page(file)).restrict }
      access = Access.new(members(:viewer))
      calls = 0
      counting = TracePoint.new(:call, :c_call, :b_call) { calls += 1 }
      ActiveRecord::Base.uncached { counting.enable(target_thread: Thread.current) { assert_not access.allow_file?(file) } }
      calls
    end
    assert_operator work.last, :<, work.first * 5, "50 pages, then 200: #{work}"
  end

  private
    def assert_each_gets_theirs
      everyone = [ @open, @under_link, @shown, @other_field, @left_out, @row_notes ]
      { owner: everyone + [ @loose, @private, @shared, @cut_off, @hidden_row ], editor: everyone + [ @loose, @shared ], viewer: everyone }.each do |name, theirs|
        sign_in_as members(name)
        files.each { |file| member_addresses(file).each { |way, url| assert_equal answer(theirs.include?(file)), ask(url), "#{file.filename}, #{way}, #{name}" } }
        reset!
      end
      files.each do |file|
        member_addresses(file).each do |way, url|
          assert_equal :sign_in, ask(url), "#{file.filename}, #{way}, signed out"
          assert_equal :sign_in, ask(url, "Authorization" => "Bearer #{@agent_token}"), "#{file.filename}, #{way}, an agent's token"
        end
        { @page_token => [ @under_link ], @view_token => [ @shown ], "not-a-link" => [] }.each do |token, theirs|
          assert_equal answer(theirs.include?(file)), ask(public_file_path(file.signed_id, token: token)), "#{file.filename}, a public link"
        end
      end
    end

    def assert_one_answer_for_the_rest
      sign_in_as members(:viewer)
      [ @private, @trashed, @cut_off, @hidden_row, @gone, never_was ].map { member_addresses(it) }.then do |all|
        all.first.each_key { |way| assert_alike way, all.map { it.fetch(way) } }
      end
      reset!
      { "a page's link" => [ @page_token, @open, @cut_off ], "a view's link" => [ @view_token, @open, @other_field, @left_out, @row_notes ] }.each do |way, (token, *not_theirs)|
        assert_alike way, [ *not_theirs, @private, @trashed, @gone, never_was ].map { public_file_path(it.signed_id, token: token) }
      end
    end

    def files = [ @open, @private, @shared, @trashed, @under_link, @cut_off, @loose, @gone, @shown, @other_field, @left_out, @row_notes, @hidden_row ]

    def blob(name) = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: name, content_type: "image/png")

    def never_was
      ActiveStorage::Blob.new(id: 999_999_999, key: "neverneverneverneverneverne", filename: "never.png", content_type: "image/png", byte_size: 1, service_name: @open.service_name).tap(&:readonly!).tap { it.instance_variable_set(:@new_record, false) }
    end

    def page(file, parent: nil)
      Page.create!(title: file.filename.to_s, created_by: members(:owner), parent: parent, body: body(file))
    end

    def body(file) = %(<action-text-attachment sgid="#{file.attachable_sgid}"></action-text-attachment>)

    # Jobs, with a view that leaves out one row and hides one field; and a
    # table only the owner sees.
    def table_with_a_shared_view
      jobs = create_jobs_table
      photos, plans = add_field(jobs.table, "Photos", "attachment"), add_field(jobs.table, "Plans", "attachment")
      attach jobs.roof, photos => @shown, plans => @other_field
      kept = jobs.roof.reload
      kept.update!(body: body(@row_notes))
      left_out = Rows::Write.new(members(:owner)).create_rows(jobs.table, [ { jobs.name.key => "Fence" } ]).first.row
      attach left_out, photos => @left_out
      view = Views::Edit.new(members(:owner), jobs.table).create("name" => "Kept", "hidden_fields" => [ plans.key ],
        "filters" => [ { "field" => jobs.name.key, "op" => "is", "value" => kept.title } ]).view
      @view_token = Sharing.new(members(:owner), jobs.table).create_view_link(view).then { it.respond_to?(:token) ? it.token : it.link.token }
      pay = Page.add_table(created_by: members(:owner), title: "Pay")
      slips = add_field(pay, "Slips", "attachment")
      row = Rows::Write.new(members(:owner)).create_rows(pay, [ {} ]).first.row
      attach row, slips => @hidden_row
      Sharing.new(members(:owner), pay).restrict
    end

    def attach(row, files)
      result = Rows::Write.new(members(:owner)).update(row, files.to_h { |field, file| [ field.key, [ file.signed_id ] ] })
      assert result.ok?, result.inspect
    end

    def member_addresses(file)
      id, name = file.signed_id, file.filename
      resized = ActiveStorage::Variation.encode(resize_to_limit: [ 20, 20 ])
      disk = ActiveStorage.verifier.generate({ key: file.key, disposition: "inline", content_type: "image/png", service_name: file.service_name }, purpose: :blob_key)
      short = ->(path) { path.sub("/redirect/", "/") }
      {
        "redirect" => rails_service_blob_path(id, name), "redirect, short" => short.(rails_service_blob_path(id, name)), "proxy" => rails_service_blob_proxy_path(id, name),
        "resized" => rails_blob_representation_path(id, resized, name), "resized, short" => short.(rails_blob_representation_path(id, resized, name)),
        "resized proxy" => rails_blob_representation_proxy_path(id, resized, name), "disk" => rails_disk_service_path(disk, name),
        "attached file" => attached_file_path(sgid: file.attachable_sgid)
      }
    end

    def answer(theirs) = theirs ? :file : :not_found

    def ask(url, headers = {})
      Rails.cache.clear # the public links' rate limit
      get url, headers: headers
      return :not_found if response.not_found?
      return :sign_in if response.redirect? && response.location == new_session_url

      assert response.successful? || response.redirect?, "#{url} answered #{response.status}"
      :file
    end

    def assert_alike(way, urls)
      ask urls.first # what is read once per process
      answers = urls.map do |url|
        asked = []
        ActiveSupport::Notifications.subscribed(->(event) { asked << event.payload[:sql].gsub(/\d+/, "N") unless event.payload[:name] == "SCHEMA" }, "sql.active_record") { assert_equal :not_found, ask(url), way }
        # Tests draw Rails' own error page, which repeats the address asked for.
        [ asked, response.headers.to_h.transform_keys(&:downcase).except("x-request-id", "x-runtime", "etag", "content-length") ]
      end
      assert_equal 1, answers.map(&:first).uniq.size, way
      assert_equal 1, answers.map(&:last).uniq.size, way
    end
end
