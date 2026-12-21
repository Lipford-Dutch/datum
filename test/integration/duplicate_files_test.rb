require "test_helper"

# #96: a duplicated table's rows share their files with the source's rows.
# Each row keeps its file when it is saved again, through the row form and
# the API, and a member gets the file only through a row they may see.
class DuplicateFilesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @jobs = create_jobs_table
    @photos = add_field(@jobs.table, "Photos", "attachment")
    file = Rack::Test::UploadedFile.new(StringIO.new("plan"), "text/plain", original_filename: "plan.txt")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @photos.key => [ file ] })
    @blob = @jobs.roof.reload.files.sole.blob
    Sharing.new(members(:owner), @jobs.table).restrict
    Sharing.new(members(:owner), @jobs.table).add(members(:editor), "edit")
    @copy = Tables::Duplicate.new(members(:owner), @jobs.table).call(name: "Copy", include_rows: true).table
    perform_enqueued_jobs(only: BulkTaskJob)
    @copy_roof = @copy.live_rows.ordered.first
    @copy_photos = @copy.fields.find_by!(name: "Photos")
  end

  test "the row form saves a row naming its shared file, on the source and on the copy" do
    sign_in_as members(:editor)
    [ [ @jobs.roof, @photos ], [ @copy_roof, @copy_photos ] ].each do |row, field|
      patch page_values_path(row, format: :json), params: { values: { field.key => [ @blob.signed_id, "" ] } }, as: :json
      assert_response :success, response.body
      assert_equal [ @blob.id ], row.reload.files.map(&:blob_id)
    end
  end

  test "the API saves a row naming its shared file, on the source and on the copy" do
    agent, token = create_agent(members(:editor))
    [ @jobs.table, @copy ].each { Sharing.new(members(:owner), it).add(agent, "edit") }
    [ [ @jobs.roof, "Photos" ], [ @copy_roof, "Photos" ] ].each do |row, name|
      api(:patch, "/api/v1/rows/#{row.id}", token: token, params: { values: { name => [ @blob.signed_id ] } })
      assert_response :success, response.body
      assert_equal [ @blob.id ], row.reload.files.map(&:blob_id)
    end
  end

  test "a member gets the shared file through the row they may see, and not without one" do
    sees_copy = members(:viewer)
    Sharing.new(members(:owner), @copy).add(sees_copy, "view")
    sees_source = Member.create!(name: "Sam Source", email: "sam@example.com", password: SessionTestHelper::PASSWORD, role: "editor")
    Sharing.new(members(:owner), @jobs.table).add(sees_source, "view")
    sees_neither = Member.create!(name: "Nell Neither", email: "nell@example.com", password: SessionTestHelper::PASSWORD, role: "editor")

    assert Access.new(sees_copy).allow?(:view, @copy_roof) && !Access.new(sees_copy).allow?(:view, @jobs.roof)
    assert Access.new(sees_source).allow?(:view, @jobs.roof) && !Access.new(sees_source).allow?(:view, @copy_roof)
    { sees_copy => :success, sees_source => :success, sees_neither => :not_found }.each do |member, status|
      sign_in_as member
      get rails_blob_path(@blob, disposition: "attachment")
      follow_redirect! if response.redirect?
      assert_response status, member.name
      sign_out
    end
  end

  test "a public link on the copy serves the shared file through the copy's row, and one on neither does not" do
    other = Page.add(created_by: members(:owner), title: "Elsewhere")
    sign_in_as members(:owner)
    [ [ @copy, :success ], [ other, :not_found ] ].each do |page, status|
      post page_public_link_path(page)
      token = Rack::Utils.parse_query(URI(flash[:link]).query).fetch("token")
      get public_file_path(@blob.signed_id, token: token)
      assert_response status, page.title
    end
  end
end
