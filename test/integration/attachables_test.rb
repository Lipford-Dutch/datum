require "test_helper"

# The editor asks whether what is pasted could be saved here
# (Pages::AttachablesController): the answer is always what the save does.
class AttachablesTest < ActionDispatch::IntegrationTest
  include McpTestHelper

  setup do
    @page = pages(:handbook)
    @held = blob("held.png")
    @unseen = blob("unseen.png")
    @gone = blob("gone.png")
    pages(:projects).update!(body: tag(@held.attachable_sgid))
    @private = Page.create!(title: "Private", created_by: members(:owner), body: tag(@unseen.attachable_sgid))
    Sharing.new(members(:owner), @private).restrict
    @view = Page.add_table(created_by: members(:owner), title: "Jobs").views.first
    hidden = Page.add_table(created_by: members(:owner), title: "Pay")
    @hidden_view = hidden.views.first
    Sharing.new(members(:owner), hidden).restrict
    @deleted = @gone.attachable_sgid
    @gone.destroy!
    data, signature = members(:viewer).attachable_sgid.split("--")
    @forged = "#{data}--#{signature.reverse}"
    @yes = { "a file" => @held.attachable_sgid, "a mention" => members(:viewer).attachable_sgid, "a view" => @view.attachable_sgid }
    @no = { "a file they cannot see" => @unseen.attachable_sgid, "a deleted file" => @deleted, "a file from another session" => blob("other.png").attachable_sgid,
      "a view they cannot see" => @hidden_view.attachable_sgid, "something not signed here" => @forged, "nothing" => "" }
  end

  test "in a page, the answer is what the save does" do
    sign_in_as members(:editor)
    { true => @yes, false => @no }.each do |savable, each|
      each.each do |what, sgid|
        assert_equal savable, ask(@page, sgid), what
        save tag(sgid)
        assert_response (savable ? :success : :unprocessable_entity), what
      end
    end
  end

  test "every no is the same answer" do
    sign_in_as members(:editor)
    answers = @no.values.map do |sgid|
      get page_attachable_path(@page, sgid: sgid), as: :json
      [ response.status, response.media_type, response.body ]
    end
    assert_equal [ [ 200, "application/json", %({"savable":false}) ] ], answers.uniq
  end

  test "what a page cannot keep gets one sentence whatever the reason" do
    gone = View.create!(table: @view.table, name: "Gone", layout: "grid", position: 9).tap(&:destroy!)
    files = @no.slice("a file they cannot see", "a deleted file", "a file from another session").merge("a file that never was" => never_was)
    views = { "a view they cannot see" => @hidden_view.attachable_sgid, "a deleted view" => gone.attachable_sgid }
    sign_in_as members(:editor)
    [ @yes["a file"], @yes["a view"] ].each { ask(@page, it) } # what is read once per process
    [ files, views ].product([ {}, { comment: "new" } ]).each do |sgids, where|
      assert_equal 1, sgids.values.map { |sgid| queries { ask(@page, sgid, **where) } }.uniq.size
    end
    [ files, views ].each do |sgids|
      assert_equal 1, sgids.values.map { |sgid| queries { save(tag(sgid)) } }.uniq.size
    end

    @agent, @token = create_agent(members(:editor))
    ways = {
      "the app" => ->(html) { save(html); response.parsed_body["error"] },
      "the API" => ->(html) { api(:put, "/api/v1/pages/#{@page.id}/body", token: @token, params: { html: html, body_version: 0 }); response.body },
      "MCP" => ->(html) { mcp_call("update_page_body", { id: @page.id, html: html }).to_json },
      "a comment" => ->(html) { Comments::Write.new(members(:editor)).create(@page, "<p>Hi</p>#{html}").problems.to_sentence }
    }
    ways.each do |way, saying|
      said = [ *files.values, *views.values, @forged ].map { |sgid| saying.(tag(sgid)) }.uniq
      assert_equal 1, said.size, way
      assert_match(way == "a comment" ? "Comments cannot hold files" : "datum cannot keep here", said.first)
    end
  end

  test "the one query for a file says what the access check says" do
    row_file, trashed_file, loose = %w[row.png trashed.png loose.png].map { blob(it) }
    table = @hidden_view.table
    row = Rows::Write.new(members(:owner)).create_rows(table, [ {} ]).first.row
    row.files.attach(row_file)
    Page.create!(title: "Old", created_by: members(:owner), body: tag(trashed_file.attachable_sgid)).trash(by: members(:owner))
    [ :owner, :editor, :viewer ].each do |name|
      access = Access.new(members(name))
      [ @held, @unseen, row_file, trashed_file ].each { assert_equal access.allow_file?(it.reload), access.sees_file_held?(it.id), "#{it.filename} for the #{name}" }
      assert_not access.sees_file_held?(loose.id)
    end
    assert Access.new(members(:owner)).sees_file_held?(row_file.id)
    assert_not Access.new(members(:editor)).sees_file_held?(row_file.id)
    Sharing.new(members(:owner), table).add(members(:editor), "view")
    assert Access.new(members(:editor)).sees_file_held?(row_file.id)
  end

  test "the one query for a view says what the access check says" do
    trashed = Page.add_table(created_by: members(:owner), title: "Old").views.first
    trashed.table.trash(by: members(:owner))
    under = Page.add_table(created_by: members(:owner), title: "Under", parent: @private).views.first
    views = [ @view, @hidden_view, trashed, under ]
    agree = -> { %i[owner editor viewer].each { |name| access = Access.new(members(name)); views.each { assert_equal access.allow?(:view, it.reload.table), access.sees_view?(it.id), "#{it.table.title} for the #{name}" } } }
    agree.call
    assert Access.new(members(:owner)).sees_view?(under.id)
    assert_not Access.new(members(:editor)).sees_view?(under.id)
    Sharing.new(members(:owner), @private).add(members(:editor), "view")
    agree.call
    assert Access.new(members(:editor)).sees_view?(under.id)
  end

  test "a file or a view is looked up by index, whatever the number of pages" do
    top = Page.create!(title: "Top", created_by: members(:owner))
    Page.insert_all!(3000.times.map { { parent_id: top.id, title: "Page #{it}", kind: "page", position: it, created_by_id: members(:owner).id } })
    access = Access.new(members(:editor))
    [ -> { access.sees_file_held?(@held.id) }, -> { access.sees_view?(@view.id) } ].each do |look|
      assert look.call
      assert_no_table_scan(&look)
    end
  end

  test "a file deleted since stays savable on the page that holds it, and nowhere else" do
    @page.update!(body: tag(@deleted))
    sign_in_as members(:editor)
    assert ask(@page, @deleted)
    save "<p>More</p>#{tag(@deleted)}"
    assert_response :success
    assert_not ask(pages(:projects), @deleted)
  end

  test "someone who cannot see a page cannot be mentioned on it" do
    sign_in_as members(:owner)
    assert_not ask(@private, members(:viewer).attachable_sgid)
    assert_not ask(@private, members(:viewer).attachable_sgid, comment: "new")
    assert ask(@private, members(:owner).attachable_sgid)
  end

  test "in a comment, only a mention is savable, and the answer is what posting does" do
    sign_in_as members(:viewer)
    { true => [ members(:editor).attachable_sgid ], false => [ *@yes.values_at("a file", "a view"), *@no.values ] }.each do |savable, sgids|
      sgids.each do |sgid|
        assert_equal savable, ask(@page, sgid, comment: "new")
        assert_equal savable, Comments::Write.new(members(:viewer)).create(@page, "<p>Hi</p>#{tag(sgid)}").ok?
      end
    end
  end

  test "someone a comment mentions already may stay in it" do
    comment = Comments::Write.new(members(:owner)).create(@page, "<p>Hi</p>#{tag(members(:viewer).attachable_sgid)}").comment
    Sharing.new(members(:owner), @page).restrict
    sign_in_as members(:owner)
    assert ask(@page, members(:viewer).attachable_sgid, comment: comment.id)
    assert_not ask(@page, members(:viewer).attachable_sgid, comment: "new")
  end

  test "only someone who could save is answered" do
    get page_attachable_path(@page, sgid: @yes["a file"]), as: :json
    assert_response :unauthorized
    sign_in_as members(:viewer)
    get page_attachable_path(@page, sgid: @yes["a file"]), as: :json
    assert_response :not_found
    get page_attachable_path(@private, sgid: @yes["a file"], comment: "new"), as: :json
    assert_response :not_found
  end

  private
    def blob(name) = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: name, content_type: "image/png")

    def never_was = ActiveStorage::Blob.new(id: 999_999_999, filename: "never.png").attachable_sgid

    # What is asked of the database, from its cache too, without the ids asked about.
    def queries(&)
      asked = []
      ActiveSupport::Notifications.subscribed(->(event) { asked << event.payload[:sql] unless event.payload[:name] == "SCHEMA" }, "sql.active_record", &)
      asked.map { it.gsub(/\d+/, "N") }
    end

    def tag(sgid) = %(<action-text-attachment sgid="#{sgid}"></action-text-attachment>)

    def ask(page, sgid, **where)
      get page_attachable_path(page, sgid: sgid, **where), as: :json
      assert_response :success
      response.parsed_body.fetch("savable")
    end

    def save(html)
      patch page_body_path(@page), params: { page: { body: html, body_version: Page.find(@page.id).body_version } }, as: :json
    end
end
