require "test_helper"

# The whole workspace as files, for owners: every live page and table, no
# secrets, and a download link that works once.
class WorkspaceExportTest < ActionDispatch::IntegrationTest
  setup do
    @shop = create_shop
    page = pages(:handbook)
    page.update_body(%(<h1>Rules</h1><p>Wear <strong>boots</strong> and <a href="https://example.com">read this</a>.</p><ul><li>One</li><li>Two</li></ul>), version: page.body_version)
    Sharing.new(members(:owner), pages(:plans)).restrict
    @reset = PasswordReset.create!(member: members(:editor), created_by: members(:owner))
  end

  test "an owner exports every page and table, without secrets, and downloads it once" do
    sign_in_as members(:owner)
    post exports_path
    link = flash[:link]
    assert_match %r{/exports/download\?token=}, link
    path = link.delete_prefix("http://www.example.com")

    get path
    assert_response :success
    assert_includes response.body, "Your export is being made", "not ready yet, and the link is not used up"

    perform_enqueued_jobs(only: WorkspaceExportJob)
    get path
    assert_response :success
    assert_equal "application/zip", response.headers["Content-Type"]
    files = unzip(response.body)

    manifest = JSON.parse(files.fetch("manifest.json"))
    assert_equal Datum::VERSION, manifest["datum_version"]
    assert_includes manifest["note"], "a way out, not a backup"
    titles = flatten(manifest["tree"]).map { it["title"] }
    assert_equal [ "Customers", "Drawings", "Handbook", "Jobs", "Plans", "Projects" ], titles.sort, "every live page and table, the restricted ones too; nothing in the trash"
    assert_equal members.map(&:name).sort, manifest["members"].map { it["name"] }.sort
    assert_equal %w[active kind name role], manifest["members"].first.keys.sort

    everything = files.values.join
    Member.all.each do |member|
      assert_not_includes everything, member.email
      assert_not_includes everything, member.password_digest
    end
    assert_not_includes everything, @reset.token_digest
    assert_not_includes everything, path.split("token=").last

    handbook = files.keys.find { it.start_with?("pages/") && it.include?("Handbook") && it.end_with?("page.md") }
    assert_equal "# Handbook\n\n# Rules\n\nWear **boots** and [read this](https://example.com).\n\n- One\n- Two\n", files.fetch(handbook)
    assert files.key?(handbook.sub(".md", ".html"))

    jobs = files.keys.find { it.start_with?("tables/") && it.end_with?("Jobs/rows.csv") }
    csv = CSV.parse(files.fetch(jobs).delete_prefix("\uFEFF"))
    assert_equal [ "Row id", "Name", "Price", "Qty", "Customer", "Customer phone", "Amount" ], csv.first
    assert_equal [ @shop.deck.id.to_s, "Deck", "12.50", "4", "Acme Builders", "555 0100", "50.00" ], csv.second
    definition = JSON.parse(files.fetch(jobs.sub("rows.csv", "table.json")))
    assert_equal({ @shop.deck.id.to_s => [ @shop.acme.id ], @shop.fence.id.to_s => [ @shop.acme.id ] }, definition["links"][@shop.key("Customer")])
    amount = definition["fields"].find { it["name"] == "Amount" }
    assert_equal({ "canonical" => @shop.fields["Amount"].options["formula"], "display" => "{Price} * {Qty}" }, amount["formula"])
    assert_equal [ "All rows" ], definition["views"].map { it["name"] }

    get path
    assert_response :gone, "the link works once"
  end

  test "a page's files go in a folder beside it, and a row's attachments and body beside its table" do
    image = ActiveStorage::Blob.create_and_upload!(io: Rails.root.join("public/icon.png").open, filename: "plan.png", content_type: "image/png")
    pages(:drawings).update!(body: ActionText::Content.new("<p>The plans</p>").append_attachables([ image ]))
    photos = add_field(@shop.jobs, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("site photo"), "text/plain", original_filename: "site.txt")
    Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { photos.key => [ upload ] })
    Page.find(@shop.deck.id).update!(body: "<p>Deck notes</p>")
    export = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    sign_in_as members(:owner)
    get export_download_path(token: export.token)
    files = unzip(response.body)

    folder = files.keys.find { it.end_with?("Drawings/page.html") }.delete_suffix("page.html")
    assert_equal File.binread(Rails.root.join("public/icon.png")).bytesize, files.fetch("#{folder}files/plan.png").bytesize
    assert_includes files.fetch("#{folder}page.html"), %(<img src="files/plan.png" alt="plan.png">)
    assert_includes files.fetch("#{folder}page.md"), "![plan.png](files/plan.png)"
    jobs = files.keys.find { it.end_with?("Jobs/rows.csv") }.delete_suffix("rows.csv")
    assert_equal "site photo", files.fetch("#{jobs}files/#{@shop.deck.id}/site.txt")
    assert_equal "# Deck\n\nDeck notes\n", files.fetch("#{jobs}rows/#{@shop.deck.id}/row.md")
  end

  test "an expired link and a stranger's request get nothing" do
    export = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    sign_in_as members(:editor)
    get export_download_path(token: export.token)
    assert_response :not_found
    post exports_path
    assert_response :not_found
    get exports_path
    assert_response :not_found
    sign_out

    sign_in_as members(:owner)
    travel WorkspaceExport::LIFETIME + 1.minute do
      get export_download_path(token: export.token)
      assert_response :gone
    end
    get export_download_path(token: "not-a-token")
    assert_response :gone
  end

  private
    def unzip(data)
      files = {}
      Zip::File.open_buffer(StringIO.new(data)) { |zip| zip.each { files[it.name] = it.get_input_stream.read.force_encoding("UTF-8") } }
      files
    end

    def flatten(nodes) = nodes.flat_map { [ it, *flatten(it["children"]) ] }
end
