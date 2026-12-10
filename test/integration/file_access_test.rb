require "test_helper"

# Files in a page body are served only to members who may view the page.
class FileAccessTest < ActionDispatch::IntegrationTest
  setup do
    @image = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "plan.png", content_type: "image/png")
    @file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("quote"), filename: "quote.txt", content_type: "text/plain")
    pages(:plans).update!(body: ActionText::Content.new("<p>Plans</p>").append_attachables([ @image, @file ]))
  end

  test "a file URL does not work signed out" do
    file_urls.each do |url|
      get url
      assert_redirected_to new_session_url, url
    end
  end

  test "a member who may view the page gets its files" do
    sign_in_as members(:viewer)
    file_urls.each do |url|
      get url
      assert_private url
      while response.redirect?
        follow_redirect!
        assert_private url
      end
      assert_response :success, "#{url} → #{request.path}"
    end
    get rails_service_blob_proxy_path(@file.signed_id, @file.filename), headers: { "Range" => "bytes=0-1" }
    assert_response :partial_content
    assert_private "a part of a file"
    get rails_blob_path(@file)
    assert_equal "quote", response.body
  end

  test "a file in a page in the trash answers 404" do
    pages(:projects).trash
    sign_in_as members(:owner)
    file_urls.each do |url|
      get url
      assert_response :not_found, url
    end
  end

  test "a file in a row's attachment field is served to members who may view the row" do
    jobs = create_jobs_table
    photos = add_field(jobs.table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("site photo"), "text/plain", original_filename: "site.txt")
    Rows::Write.new(members(:owner)).update(jobs.roof, { photos.key => [ upload ] })
    blob = jobs.roof.reload.files.sole.blob

    sign_in_as members(:viewer)
    get rails_blob_path(blob, disposition: "attachment")
    follow_redirect! while response.redirect?
    assert_equal "site photo", response.body

    jobs.table.trash
    get rails_blob_path(blob, disposition: "attachment")
    assert_response :not_found
  end

  test "the page shows its image through the app" do
    sign_in_as members(:viewer)
    get page_path(pages(:plans))

    src = URI(css_select("main img").first["src"]).path
    assert_match %r{\A/rails/active_storage/representations/proxy/}, src
    get src
    assert_response :success
  end

  test "only a member who can add pages can upload" do
    upload = { blob: { filename: "a.txt", byte_size: 1, checksum: Digest::MD5.base64digest("a"), content_type: "text/plain" } }

    post rails_direct_uploads_path, params: upload, as: :json
    assert_redirected_to new_session_url

    sign_in_as members(:viewer)
    post rails_direct_uploads_path, params: upload, as: :json
    assert_response :not_found
    sign_out

    sign_in_as members(:editor)
    post rails_direct_uploads_path, params: upload, as: :json
    assert_response :success
  end

  test "a file just uploaded and not yet saved in a page is not served to a viewer" do
    loose = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("draft"), filename: "draft.txt", content_type: "text/plain")
    sign_in_as members(:viewer)
    get rails_blob_path(loose)
    assert_response :not_found
  end

  private
    # No browser or proxy keeps it: the member may lose the page it is on.
    def assert_private(what)
      assert_equal "private, no-store", response.headers["Cache-Control"], "#{what} → #{request.path}"
    end

    def file_urls
      [
        rails_blob_path(@file), rails_blob_path(@image),
        rails_service_blob_proxy_path(@file.signed_id, @file.filename),
        rails_blob_representation_proxy_path(@image.signed_id, @image.variant(resize_to_limit: [ 100, 100 ]).variation.key, @image.filename),
        rails_service_blob_path(@file.signed_id, @file.filename),
        rails_representation_path(@image.variant(resize_to_limit: [ 100, 100 ])),
        rails_blob_representation_path(@image.signed_id, @image.variant(resize_to_limit: [ 100, 100 ]).variation.key, @image.filename),
        rails_disk_service_path(*disk_url_parts(@file))
      ]
    end

    # The bare disk URL a redirect would send the browser to.
    def disk_url_parts(blob)
      url = ActiveStorage::Current.set(url_options: { host: "www.example.com" }) { blob.url }
      path = URI(url).path.delete_prefix("/rails/active_storage/disk/")
      encoded_key, filename = path.split("/", 2)
      [ encoded_key, filename ]
    end
end
