require "test_helper"

# #136: where no image processor can load (no libvips), datum offers no
# thumbnail or preview anywhere: a file keeps its name and its download, and
# a preview's address asked for anyway answers 404, not 500.
class NoPreviewsTest < ActionDispatch::IntegrationTest
  setup do
    @jobs = create_jobs_table
    @photos = add_field(@jobs.table, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(Rails.root.join("public/icon.png"), "image/png", original_filename: "roof.png")
    Rows::Write.new(members(:owner)).update(@jobs.roof, { @photos.key => [ upload ] })
    @blob = @jobs.roof.reload.files.sole.blob
    @image = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "plan.png", content_type: "image/png")
    pages(:plans).update!(body: ActionText::Content.new("<p>Plans</p>").append_attachables([ @image ]))
    sign_in_as members(:owner)
  end

  test "with an image processor, the grid gets a thumbnail and the page a preview" do
    assert Datum.previews?, "this machine has libvips"
    assert thumbnail
    get page_path(pages(:plans))
    assert_select "main img[src*='/representations/']"
  end

  test "without one, no thumbnail, no preview, the name and download stay, and a preview's address is 404" do
    without_previews do
      assert_nil thumbnail
      file = grid_files.values.sole
      assert_equal [ "roof.png", rails_blob_path(@blob, only_path: true) ], file.values_at("name", "url")

      get page_path(pages(:plans))
      assert_select "main img", 0
      assert_select "a.attachment__name", text: "plan.png"
      get page_path(@jobs.roof)
      assert_response :success
      assert_select "a[aria-label=?]", "Download roof.png"
      assert_select "img[src*='/representations/']", 0

      [ rails_representation_path(@blob.variant(resize_to_limit: [ 64, 64 ])),
        rails_blob_representation_proxy_path(@image.signed_id, @image.variant(resize_to_limit: [ 100, 100 ]).variation.key, @image.filename) ].each do |url|
        get url
        assert_response :not_found, url
      end
      get rails_blob_path(@blob, disposition: "attachment")
      follow_redirect! while response.redirect?
      assert_response :success, "the file itself still downloads"
    end
  end

  private
    # As where ruby-vips cannot load its library: Datum.previews? answers false.
    def without_previews
      was = Datum.previews?
      Datum.instance_variable_set(:@previews, false)
      yield
    ensure
      Datum.instance_variable_set(:@previews, was)
    end

    def grid_files
      get page_rows_path(@jobs.table, format: :json)
      response.parsed_body["rows"].find { it["id"] == @jobs.roof.id }["files"]
    end

    def thumbnail = grid_files.values.sole["thumbnail"]
end
