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

  test "two files whose names differ only by capitals, or only by Unicode form, come out as two names (#137)" do
    photos = add_field(@shop.jobs, "Photos", "attachment")
    composed, decomposed = "caf\u00e9.png", "cafe\u0301.png"
    uploads = [ composed, decomposed, "Photo.png", "photo.png" ].map do |name|
      Rack::Test::UploadedFile.new(StringIO.new(name), "image/png", original_filename: name)
    end
    Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { photos.key => uploads })
    export = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    sign_in_as members(:owner)
    get export_download_path(token: export.token)

    folder = "/files/#{@shop.deck.id}/"
    names = unzip(response.body).keys.select { it.include?(folder) }.map { it.dup.force_encoding("UTF-8").split(folder).last.unicode_normalize(:nfc) }
    assert_equal [ "Photo.png", "café 2.png", "café.png", "photo 2.png" ], names.sort
  end

  test "names with accents and emoji are marked UTF-8, and a file named .. gets a safe name" do
    pages(:handbook).update!(title: "Café 🙂")
    photos = add_field(@shop.jobs, "Photos", "attachment")
    upload = Rack::Test::UploadedFile.new(StringIO.new("dots"), "text/plain", original_filename: "x")
    Rows::Write.new(members(:owner)).update(Page.find(@shop.deck.id), { photos.key => [ upload ] })
    Page.find(@shop.deck.id).files.sole.blob.update!(filename: "..")
    export = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    sign_in_as members(:owner)
    get export_download_path(token: export.token)

    entries = {}
    Zip::File.open_buffer(StringIO.new(response.body)) { |zip| zip.entries.each { entries[it.name.dup.force_encoding("UTF-8")] = it.gp_flags } }
    cafe = entries.keys.find { it.include?("Café 🙂") }
    assert cafe, entries.keys.inspect
    assert_equal 0x800, entries[cafe] & 0x800, "the UTF-8 flag is set"
    assert_includes entries.keys, entries.keys.find { it.end_with?("/files/#{@shop.deck.id}/file") }
    assert entries.keys.none? { it.split("/").include?("..") }
  end

  test "an archive is removed once sent, even if the download is cut off, and the clean up removes expired ones and ends lost exports" do
    sent = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    sent.reload.download!
    assert_raises(IOError) { sent.stream { raise IOError, "the browser went away" } }
    assert_not sent.reload.archive.attached?, "a cut off download leaves nothing"

    expired = WorkspaceExport.start(members(:owner))
    perform_enqueued_jobs(only: WorkspaceExportJob)
    expired.update_column(:expires_at, 1.minute.ago)
    lost = WorkspaceExport.create!(member: members(:owner), state: "running")
    lost.update_column(:updated_at, (WorkspaceExport::STALE + 1.minute).ago)
    FileUtils.mkdir_p(WorkspaceExport::TMP)
    leftover = WorkspaceExport::TMP.join("export-#{lost.id}-#{Process.pid}-left.zip")
    File.write(leftover, "half a zip")
    File.utime(Time.now, Time.now - 2 * 3600, leftover)
    RemoveOldExportsJob.perform_now
    assert_not expired.reload.archive.attached?, "an expired link's file is removed"
    assert_equal [ "failed", "The export stopped before it finished. Make a new one." ], [ lost.reload.state, lost.message ]
    assert_not File.exist?(leftover), "what a lost export left half written is removed"
  end

  test "the clean up empties the desktop app's earlier folder, and leaves the folder in use" do
    Dir.mktmpdir do |dir|
      now, before = %w[now before].map { Pathname(dir).join(it).tap(&:mkdir) }
      [ now, before ].each { it.join("backup-1.tar").write("a backup") }
      stub_const(WorkspaceExport, :TMP, now) do
        stub_const(WorkspaceExport, :OLD_TMP, now) { WorkspaceExport.remove_old }
        assert before.join("backup-1.tar").exist?
        stub_const(WorkspaceExport, :OLD_TMP, before) { WorkspaceExport.remove_old }
      end
      assert_not before.exist?
      assert now.join("backup-1.tar").exist?
    end
  end

  test "the clean up leaves the folder in use when the earlier one is the same place, or one is inside the other" do
    { "the same through a link" => %w[ app/tmp/exports link/exports ],
      "the earlier one is a link to it" => %w[ app/tmp/exports old ],
      "in use inside the earlier one" => %w[ app/tmp/exports app/tmp ],
      "in use inside the earlier one, through a link" => %w[ link/exports app/tmp ],
      "the earlier one inside it" => %w[ app/tmp link/exports ] }.each do |how, (in_use, earlier)|
      Dir.mktmpdir do |dir|
        folder = Pathname(dir)
        folder.join("app/tmp/exports").mkpath
        folder.join("link").make_symlink(folder.join("app/tmp"))
        folder.join("old").make_symlink(folder.join("app/tmp/exports"))
        kept = folder.join("app/tmp/exports/backup-1.tar").tap { it.write("a backup") }
        clean_up_with(folder.join(in_use), folder.join(earlier))
        assert kept.exist?, how
        assert folder.join(earlier).exist?, how
      end
    end
  end

  test "the clean up leaves the earlier folder when it cannot tell where the one in use is" do
    { "a link that leads nowhere" => ->(folder) { folder.join("now").make_symlink(folder.join("earlier/exports/later")); folder.join("now") },
      "inside a link that leads nowhere" => ->(folder) { folder.join("now").make_symlink(folder.join("earlier/later")); folder.join("now/exports") },
      "links in a circle" => ->(folder) { folder.join("now").make_symlink(folder.join("now")); folder.join("now/exports") },
      "a folder datum may not open" => ->(folder) { folder.join("now").tap(&:mkdir).chmod(0); folder.join("now/tmp/exports") } }.each do |how, make|
      Dir.mktmpdir do |dir|
        earlier = Pathname(dir).join("earlier/exports").tap(&:mkpath)
        clean_up_with(make.(Pathname(dir)), earlier)
        assert earlier.exist?, how
      ensure
        now = Pathname(dir).join("now")
        now.chmod(0o700) unless now.symlink?
      end
    end
  end

  test "the clean up leaves the earlier folder when the one in use is to be made inside it, and removes one beside it" do
    Dir.mktmpdir do |dir|
      earlier = Pathname(dir).join("app/exports").tap(&:mkpath)
      clean_up_with(earlier.join("tmp/exports"), earlier)
      assert earlier.exist?
      clean_up_with(Pathname(dir).join("app/exports-now"), earlier)
      assert_not earlier.exist?
    end
  end

  test "the clean up passes over a file that goes away while it runs, and removes the others (#265)" do
    mtime = File.method(:mtime)
    { "before its age is read" => ->(path) { File.unlink(path) && mtime.(path) },
      "before it is removed" => ->(path) { mtime.(path).tap { File.unlink(path) } } }.each do |moment, vanish|
      in_a_folder_of_its_own do |folder|
        gone, left = %w[ a.zip b.part ].map { |name| make_old(folder.join(name).tap { it.write("half a zip") }) }
        File.define_singleton_method(:mtime) { |path| path.to_s == gone.to_s ? vanish.(path) : mtime.(path) }
        WorkspaceExport.remove_old
        assert_equal [], folder.children, "gone #{moment}; #{left.basename} is removed all the same"
      ensure
        File.define_singleton_method(:mtime, mtime)
      end
    end
  end

  test "the clean up still fails for something it cannot remove" do
    in_a_folder_of_its_own do |folder|
      make_old(folder.join("a.zip").tap(&:mkdir))
      assert_raises(Errno::EPERM, Errno::EISDIR) { WorkspaceExport.remove_old }
    end
  end

  test "an export that fails says so and leaves no file behind" do
    export = WorkspaceExport.start(members(:owner))
    Export::Workspace.define_method(:write_with_failure) { |*| raise "disk full" }
    Export::Workspace.alias_method :write_without_failure, :write
    Export::Workspace.alias_method :write, :write_with_failure
    perform_enqueued_jobs(only: WorkspaceExportJob)
    assert_equal [ "failed", "The export could not be made. Try again." ], [ export.reload.state, export.message ]
    assert_empty Dir.glob(WorkspaceExport::TMP.join("export-#{export.id}-#{Process.pid}-*.zip"))
  ensure
    Export::Workspace.alias_method :write, :write_without_failure
  end

  test "an owner downloads a backup of the whole install, the tar bin/datum backup - writes, once (#54)" do
    sign_in_as members(:owner)
    get exports_path
    assert_select "button", "Download a backup"
    assert_match "bin/datum restore", response.body
    post exports_path, params: { kind: "backup" }
    assert_match "download link for this backup", flash[:link_label]
    path = flash[:link].delete_prefix("http://www.example.com")
    get path
    assert_includes response.body, "Your backup is being made"

    perform_enqueued_jobs(only: WorkspaceExportJob)
    export = WorkspaceExport.last
    assert export.backup?
    assert export.ready?
    get path
    assert_response :success
    assert_equal "application/x-tar", response.headers["Content-Type"]
    assert_match(/datum backup .*\.tar/, response.headers["Content-Disposition"])
    assert_equal response.body.bytesize.to_s, response.headers["Content-Length"]
    entries = {}
    Gem::Package::TarReader.new(StringIO.new(response.body)).each { entries[it.full_name] = it.file? ? it.read : nil }
    manifest = JSON.parse(entries.fetch("manifest.json"))
    assert_equal Datum::VERSION, manifest["datum"]
    databases = Datum.data_path.glob("*.sqlite3").map { it.basename.to_s }.sort
    assert_equal databases, entries.keys.grep(/\.sqlite3\z/).sort, "every database, as bin/datum backup copies them"
    assert_equal manifest["files"].map { it["path"] }.sort, (entries.keys - [ "manifest.json" ]).select { entries[it] }.sort
    manifest["files"].each { |file| assert_equal file["sha256"], Digest::SHA256.hexdigest(entries.fetch(file["path"])), file["path"] }
    assert_not export.reload.ready?, "removed once sent"

    get path
    assert_response :gone, "the link works once"
    get exports_path
    assert_match "Backup, ", response.body
  end

  test "editors and viewers get not found for a backup; an expired one is removed" do
    backup = WorkspaceExport.start(members(:owner), kind: "backup")
    perform_enqueued_jobs(only: WorkspaceExportJob)
    %i[editor viewer].each do |role|
      sign_in_as members(role)
      post exports_path, params: { kind: "backup" }
      assert_response :not_found
      get export_download_path(token: backup.token)
      assert_response :not_found
      sign_out
    end
    assert_equal 1, WorkspaceExport.count
    assert_raises(Access::Denied) { WorkspaceExport.start(create_agent(members(:owner), role: "owner").first, kind: "backup") }
    assert backup.reload.ready?
    backup.update_columns(expires_at: 1.minute.ago) # not travel: the clean up's sweep of half-written files would reach other test processes
    WorkspaceExport.remove_old
    assert_not backup.reload.ready?, "the clean up removes a backup that can no longer be downloaded"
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

  test "an export download stays intact if the clean up runs after the link is used and before the file is opened (#298)" do
    in_a_folder_of_its_own do
      export = WorkspaceExport.start(members(:owner))
      perform_enqueued_jobs(only: WorkspaceExportJob)
      sign_in_as members(:owner)

      clean_up_after_mark_used { get export_download_path(token: export.token) }

      assert_response :success
      assert_equal "application/zip", response.headers["Content-Type"]
      files = unzip(response.body)
      assert_equal Datum::VERSION, JSON.parse(files.fetch("manifest.json"))["datum_version"]
      assert_not export.reload.archive.attached?, "the download removes the file once sent"

      get export_download_path(token: export.token)
      assert_response :gone, "the link cannot be reused"
    end
  end

  test "a backup download stays intact if the clean up runs after the link is used and before the file is opened (#298)" do
    in_a_folder_of_its_own do
      backup = WorkspaceExport.start(members(:owner), kind: "backup")
      perform_enqueued_jobs(only: WorkspaceExportJob)
      sign_in_as members(:owner)

      clean_up_after_mark_used { get export_download_path(token: backup.token) }

      assert_response :success
      assert_equal "application/x-tar", response.headers["Content-Type"]
      assert_equal response.body.bytesize.to_s, response.headers["Content-Length"]
      entries = {}
      Gem::Package::TarReader.new(StringIO.new(response.body)).each { entries[it.full_name] = it.file? ? it.read : nil }
      assert_equal Datum::VERSION, JSON.parse(entries.fetch("manifest.json"))["datum"]
      assert_not backup.reload.ready?, "the download removes the file once sent"

      get export_download_path(token: backup.token)
      assert_response :gone, "the link cannot be reused"
    end
  end

  test "the clean up removes a used export and a used backup once the download grace period has passed (#298)" do
    in_a_folder_of_its_own do
      export = WorkspaceExport.start(members(:owner))
      backup = WorkspaceExport.start(members(:owner), kind: "backup")
      perform_enqueued_jobs(only: WorkspaceExportJob)

      export.reload.download!
      backup.reload.download!

      WorkspaceExport.remove_old
      assert export.reload.archive.attached?, "an export used moments ago is kept during the grace period"
      assert backup.reload.ready?, "a backup used moments ago is kept during the grace period"

      travel WorkspaceExport::DOWNLOAD_GRACE + 1.minute do
        WorkspaceExport.remove_old
      end
      assert_not export.reload.archive.attached?, "a used export left behind is removed after the grace period"
      assert_not backup.reload.ready?, "a used backup left behind is removed after the grace period"
    end
  end

  test "a table's rows come in the table's order, past a block of them" do
    table = Page.add_table(created_by: members(:owner), title: "Long list")
    write = Rows::Write.new(members(:owner))
    name = table.fields.first.key
    rows = write.create_rows(table, Array.new(Export::View::BLOCK + 2) { { name => "Row #{it}" } }).map(&:row)
    write.move(rows.last, before: rows.first)
    write.move(Page.find(rows.first.id))

    path = Rails.root.join("tmp", "rows-order-#{Process.pid}.zip")
    Export::Workspace.new(members(:owner)).write(path)
    csv = CSV.parse(unzip(File.binread(path)).find { |file, _| file.end_with?("Long list/rows.csv") }.last.delete_prefix("\uFEFF"))
    assert_equal rows.last.title, csv.second.last
    assert_equal rows.first.title, csv.last.last
    assert_equal table.live_rows.order(:position, :id).pluck(:title), csv.drop(1).map(&:last)
  ensure
    FileUtils.rm_f(path) if path
  end

  test "the zip is only this user's to read while it is made, in a folder only they may open" do
    seen = nil
    write = Export::Workspace.instance_method(:write)
    Export::Workspace.define_method(:write) do |path, **options|
      write.bind_call(self, path, **options)
      seen = [ path, path.dirname ].map { format("%o", it.stat.mode & 0o777) }
    end
    WorkspaceExport.start(members(:owner)).build
    assert_equal %w[600 700], seen
  ensure
    Export::Workspace.define_method(:write, write)
  end

  private
    # Only the earlier folder's part of the clean up: on Linux the part before it
    # stops with an error when the folder in use is behind links in a circle.
    def clean_up_with(in_use, earlier)
      stub_const(WorkspaceExport, :TMP, in_use) { stub_const(WorkspaceExport, :OLD_TMP, earlier) { WorkspaceExport.send(:remove_earlier_folder) } }
    end

    # The clean up on a folder no other test process writes in. It is the
    # earlier folder too, or the clean up would remove the one they share.
    def in_a_folder_of_its_own
      Dir.mktmpdir do |dir|
        folder = Pathname(dir)
        stub_const(WorkspaceExport, :TMP, folder) { stub_const(WorkspaceExport, :OLD_TMP, folder) { yield folder } }
      end
    end

    def clean_up_after_mark_used
      download = WorkspaceExport.instance_method(:download!)
      WorkspaceExport.define_method(:download!) do
        download.bind_call(self).tap { WorkspaceExport.remove_old }
      end
      yield
    ensure
      WorkspaceExport.define_method(:download!, download)
    end

    def make_old(path) = path.tap { it.utime(Time.now, Time.now - 2 * 3600) }

    def unzip(data)
      files = {}
      Zip::File.open_buffer(StringIO.new(data)) { |zip| zip.each { files[it.name] = it.get_input_stream.read.force_encoding("UTF-8") } }
      files
    end

    def flatten(nodes) = nodes.flat_map { [ it, *flatten(it["children"]) ] }
end
