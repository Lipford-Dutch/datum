require "test_helper"
require "open3"

# The largest file the workspace takes, and the files nothing holds (#53).
class UploadLimitTest < ActionDispatch::IntegrationTest
  setup do
    ENV["DATUM_MAX_UPLOAD_MB"] = "1"
    @jobs = create_jobs_table
    @photos = add_field(@jobs.table, "Photos", "attachment")
    sign_in_as members(:editor)
  end

  teardown { ENV.delete("DATUM_MAX_UPLOAD_MB") }

  test "25 MB unless DATUM_MAX_UPLOAD_MB says otherwise, and the page tells the browser" do
    get root_path
    assert_select "meta[name='datum-max-upload-mb'][content='1']"
    ENV.delete("DATUM_MAX_UPLOAD_MB")
    assert_equal 25.megabytes, Datum.max_upload_bytes
    [ "0", "-3", "lots", "1.5" ].each do |text|
      ENV["DATUM_MAX_UPLOAD_MB"] = text
      assert_raises(ArgumentError, text) { Datum.max_upload_mb }
    end
  end

  test "a wrong DATUM_MAX_UPLOAD_MB stops the app at boot with a sentence" do
    env = { "DATUM_MAX_UPLOAD_MB" => "lots", "RAILS_ENV" => "test" }
    _out, err, status = Open3.capture3(env, RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", "puts :ok", chdir: Rails.root.to_s)
    assert_not status.success?
    assert_match(/datum cannot start: DATUM_MAX_UPLOAD_MB is "lots"/, err)
    assert_no_match(/\.rb:\d+:in /, err)
  end

  test "a direct upload over the limit, or of no stated size, is refused before it is sent; one at it is not" do
    assert_difference -> { ActiveStorage::Blob.count }, 1 do
      direct_upload 1.megabyte
      assert_response :success
    end
    assert_no_difference -> { ActiveStorage::Blob.count } do
      [ 1.megabyte + 1, "", "many", -1 ].each do |size|
        direct_upload size
        assert_response :unprocessable_entity, size.inspect
      end
    end
    direct_upload 5.megabytes
    assert_match(/larger than 1 MB/, response.parsed_body["error"])
  end

  test "a file over the limit in a form is refused with a sentence and nothing is written" do
    assert_no_difference -> { ActiveStorage::Blob.count } do
      patch page_values_path(@jobs.roof), params: { values: { @photos.key => [ file(1.megabyte + 1) ] } }, headers: { Accept: "application/json" }
      assert_response :content_too_large
      assert_match(/larger than 1 MB/, response.parsed_body["errors"].first)
      patch page_values_path(@jobs.roof), params: { values: { @photos.key => [ file(1.megabyte + 1) ] } }
      assert_response :content_too_large
    end
    patch page_values_path(@jobs.roof), params: { values: { @photos.key => [ file(1.megabyte) ] } }, headers: { Accept: "application/json" }
    assert_response :success
    assert_equal 1, @jobs.roof.reload.files.count
  end

  test "the limit holds in the write path too, whatever brought the file" do
    big = Rack::Test::UploadedFile.new(StringIO.new("x" * (1.megabyte + 1)), "text/plain", original_filename: "big.txt")
    result = Rows::Write.new(members(:editor)).update(@jobs.roof, { @photos.key => [ big ] })
    assert_not result.ok?
    assert_match(/at most 1 MB/, result.problems.to_sentence)
  end

  test "a file nothing holds is deleted after a day; a recent one and one in use stay" do
    blob = ->(name) { ActiveStorage::Blob.create_and_upload!(io: StringIO.new(name), filename: name) }
    orphan, recent, held = blob.("orphan.txt"), blob.("recent.txt"), blob.("held.txt")
    pages(:handbook).update!(body: ActionText::Content.new("<p>x</p>").append_attachables([ held ]))
    [ orphan, held ].each { it.update!(created_at: 25.hours.ago) }
    recent.update!(created_at: 23.hours.ago)

    PurgeOrphanedUploadsJob.perform_now
    assert_not ActiveStorage::Blob.exists?(orphan.id)
    assert_not orphan.service.exist?(orphan.key)
    assert ActiveStorage::Blob.exists?(recent.id)
    assert held.service.exist?(held.key)
    assert_match(/PurgeOrphanedUploadsJob/, Rails.root.join("config/recurring.yml").read)
  end

  private
    def direct_upload(size)
      post rails_direct_uploads_path, params: { blob: { filename: "a.txt", byte_size: size, checksum: "abc", content_type: "text/plain" } }, as: :json
    end

    def file(size) = Rack::Test::UploadedFile.new(StringIO.new("x" * size), "text/plain", original_filename: "photo.txt")
end
