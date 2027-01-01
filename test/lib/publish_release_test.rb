require "test_helper"
require "yaml"
require Rails.root.join("scripts/publish-release")

# scripts/publish-release.rb and .github/workflows/release-desktop.yml:
# nothing incomplete is ever public, an already-published release is always
# refused, a file that is there is never replaced, and Latest never moves by itself.
class PublishReleaseTest < ActiveSupport::TestCase
  BUILT = "1" * 40
  TAG = "v1.2.3"
  NAMES = PublishRelease.names(TAG)
  NOTES = "Updating: see the [update guide](https://github.com/Lipford-Dutch/datum/blob/#{TAG}/docs/getting-started/updating.md). Update every copy.\n\nOne change (#1).\n\n- A list that goes on\n- **Bold** second"
  EVERY = Rails.root.join(".github/release-notes.md").read.strip
  CREATE = "api POST repos/o/r/releases #{JSON.generate(tag_name: TAG, name: "Datum #{TAG}", body: "#{NOTES}\n\n#{EVERY.gsub("THIS_TAG", TAG)}", draft: true)}"
  PUBLISH = "release edit #{TAG} --draft=false --latest=false"

  # Stands in for GitHub: it answers from what it holds, and does what it is told
  # so that reading back is real. on_change may spoil what a command did.
  class Hub
    attr_accessor :releases, :latest, :tag_names, :on_change, :on_api, :silent, :hide
    attr_reader :done

    def initialize
      @releases, @latest, @tag_names, @done = [ { "id" => 1, "tag_name" => "v1.2.2", "draft" => false, "assets" => [] } ], "v1.2.2", BUILT, []
    end

    def release = releases.find { |release| release["tag_name"] == TAG }

    def call(*command, stdin_data: nil)
      case command
      in [ "api", *, "repos/o/r/commits/refs/tags/#{TAG}" ]
        result = answer("sha" => tag_names)
        on_api&.call("tag", self)
        result
      in [ "api", "repos/o/r/releases/latest" ]
        result = answer("tag_name" => latest)
        on_api&.call("latest", self)
        result
      # Two pages.
      in [ "api", "--paginate", "--slurp", "repos/o/r/releases?per_page=100" ]
        hidden = hide.to_i.positive?
        self.hide = hide - 1 if hidden
        result = answer([ releases.first(1), hidden ? [] : releases.drop(1) ])
        on_api&.call("releases", self)
        result
      in [ "api", "--method", "POST", "repos/o/r/releases", "--input", "-" ]
        done << "api POST repos/o/r/releases #{stdin_data}"
        payload = JSON.parse(stdin_data)
        created = { "id" => 2, "tag_name" => payload["tag_name"], "draft" => payload["draft"], "assets" => [] }
        releases << created.dup
        response = answer(created)
        on_change&.call("create", self)
        response
      in [ "release", verb, TAG, *rest, "--repo", "o/r" ]
        done << [ "release", verb, TAG, *rest.map { |word| word.start_with?("/") ? File.basename(word) : word } ].join(" ")
        case verb
        when "upload" then rest.each { |path| release["assets"] << PublishReleaseTest.asset(path) }
        when "edit" then release["draft"] = false
        end
        on_change&.call(verb, self)
        ""
      end
    end

    def answer(value)
      raise PublishRelease::Refused, "gh api failed: HTTP 502" if silent
      JSON.generate(value)
    end
  end

  def self.asset(path)
    { "id" => 70 + NAMES.index(File.basename(path)), "name" => File.basename(path), "state" => "uploaded",
      "size" => File.size(path), "digest" => "sha256:#{Digest::SHA256.file(path).hexdigest}" }
  end

  setup do
    @dist = Dir.mktmpdir
    @versions = { "a file" => "1.2.3" }
    setup_again
    NAMES.each { |name| File.write(File.join(@dist, name), "the file #{name}") }
    changelog <<~TEXT
      Updating: see the [update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md). Update every
      copy.

      One change (#1).

      - A list that
        goes on
      - **Bold** second
    TEXT
  end

  teardown do
    FileUtils.remove_entry @dist
    @changelog&.close!
  end

  test "makes a draft, uploads, reads back and publishes, not as Latest" do
    said = publish

    assert_equal [ CREATE, upload(*NAMES), PUBLISH ], @hub.done
    assert_match "is public with its four files, and NOT marked Latest: that is still v1.2.2", said
    assert_match "only then: gh release edit #{TAG} --latest --repo o/r. No other edit", said
  end

  test "stops before any change when the tag is not the version inside" do
    PublishRelease.versions_inside.each_key do |file|
      @versions = PublishRelease.versions_inside.transform_values { "1.2.3" }.merge(file => "1.2.2")
      refused "the tag is v1.2.3, but #{file} says 1.2.2."
    end
  end

  test "the versions inside are all this version" do
    assert_equal [ Datum::VERSION ], PublishRelease.versions_inside.values.uniq
    assert_equal %w[lib/datum/version.rb desktop/src-tauri/tauri.conf.json desktop/src-tauri/Cargo.toml], PublishRelease.versions_inside.keys
  end

  test "each desktop version comes from its own file" do
    %w[scripts lib/datum desktop/src-tauri].each { |dir| FileUtils.mkdir_p(File.join(@dist, dir)) }
    %w[scripts/publish-release.rb lib/datum/version.rb].each { |file| FileUtils.cp(Rails.root.join(file), File.join(@dist, file)) }
    File.write(File.join(@dist, "desktop/src-tauri/tauri.conf.json"), JSON.generate(version: "1.2.3"))
    File.write(File.join(@dist, "desktop/src-tauri/Cargo.toml"), %([package]\nversion = "4.5.6"\n))

    output, status = Open3.capture2e(RbConfig.ruby, "-r./scripts/publish-release", "-e",
      "puts JSON.generate(PublishRelease.versions_inside)", chdir: @dist)
    assert status.success?, output
    assert_equal({ "lib/datum/version.rb" => Datum::VERSION, "desktop/src-tauri/tauri.conf.json" => "1.2.3",
      "desktop/src-tauri/Cargo.toml" => "4.5.6" }, JSON.parse(output))
  end

  test "a version without notes is seen before anything is built" do
    changelog ""
    release = PublishRelease.new(tag: TAG, versions: @versions, changelog: @changelog.path)
    assert_match "says nothing about #{TAG}", assert_raises(PublishRelease::Refused) { release.check_version }.message
  end

  test "a tag is checked before anything is built" do
    workflow = YAML.load_file(Rails.root.join(".github/workflows/release-desktop.yml"))
    assert_equal "${{ github.event_name == 'push' && github.ref_name || '' }}", workflow.dig("env", "RELEASE_TAG")
    preflight = workflow.fetch("jobs").fetch("preflight")
    assert_not preflight.fetch("env", {}).key?("RELEASE_TAG")
    step = preflight.fetch("steps").find { |s| s["name"] == "The tag must be the version inside" }
    assert_equal %w[name run], step.keys
    check = ->(tag) { Open3.capture2e({ "RELEASE_TAG" => tag }, "bash", "-e", "-c", step["run"], chdir: Rails.root.to_s) }
    [ "v#{Datum::VERSION}", "" ].each do |tag|
      said, status = check.(tag)
      assert status.success?, said
      assert_equal "v#{Datum::VERSION} is the version inside, and CHANGELOG.md has its notes.\n", said
    end

    { "v#{Datum::VERSION}-rc1" => "is not a version", "v#{Datum::VERSION}\nv1" => "is not a version", Datum::VERSION => "is not a version",
      "v99.0.0" => "but lib/datum/version.rb says #{Datum::VERSION}, desktop" }.each do |tag, why|
      said, status = check.(tag)
      assert_not status.success?, tag
      assert_match(/\A::error::/, said)
      assert_match why, said
    end
  end

  test "pins blob/main links to the tag and appends release-notes.md with THIS_TAG substituted" do
    notes = PublishRelease.new(folder: @dist, tag: "v#{Datum::VERSION}", sha: BUILT, repo: "o/r").send(:notes_from_changelog)
    assert_no_match %r{https://github\.com/Lipford-Dutch/datum/blob/main/}, notes
    assert_includes notes, "https://github.com/Lipford-Dutch/datum/blob/v#{Datum::VERSION}/docs/getting-started/updating.md"
    assert_includes notes, "https://github.com/Lipford-Dutch/datum/blob/v#{Datum::VERSION}/CHANGELOG.md"
    assert_includes notes, "**Downloads for Linux:** both the `.deb` and the `.AppImage` need glibc 2.39 or newer and run on Ubuntu 24.04 or newer, or Debian 13."
    assert_no_match(/^## /, notes)
  end

  test "leaves the lines of a fenced block alone" do
    changelog "One\nline:\n```bash\nbin/one\nbin/two\n\n  bin/three\n```\nand\non.\n\n- In a list\n  too:\n  ```\n  a\n  b\n  ```\n  after\n  it\n"
    publish
    created_body = JSON.parse(@hub.done.first.delete_prefix("api POST repos/o/r/releases "))["body"]
    assert_includes created_body,
      "One line:\n```bash\nbin/one\nbin/two\n\n  bin/three\n```\nand on.\n\n- In a list too:\n  ```\n  a\n  b\n  ```\n  after it\n\n"
  end

  test "waits a little when GitHub is slow to show a change, and not for ever" do
    late = { "create" => ->(hub) { hub.hide = 3 }, "upload" => ->(hub) { hub.hide = 5 }, "edit" => ->(hub) { hub.hide = 5 } }
    late.each do |change, slow|
      setup_again
      @hub.on_change = ->(verb, hub) { slow.(hub) if verb == change }
      publish
      assert_equal [ CREATE, upload(*NAMES), PUBLISH ], @hub.done, change
      assert_equal [ 5 ] * (change == "create" ? 3 : 5), @paused, change
    end

    setup_again
    @hub.on_change = ->(verb, hub) { hub.hide = 6 if verb == "upload" }
    assert_match "GitHub does not show the release", assert_raises(PublishRelease::Refused) { publish }.message
    assert_equal [ CREATE, upload(*NAMES) ], @hub.done
  end

  test "stops before any change when the changelog has no section for the version, or an empty one" do
    changelog ""
    refused "CHANGELOG.md says nothing about #{TAG}"

    changelog "Something.", version: "11.2.3"
    refused "CHANGELOG.md says nothing about #{TAG}"
    changelog "Something.", version: "1.2.30"
    refused "CHANGELOG.md says nothing about #{TAG}"
  end

  test "goes on with a leftover draft: skips matching files, uploads missing, and publishes" do
    there draft: true, files: NAMES.first(1)
    publish
    assert_equal [ upload(*NAMES.drop(1)), PUBLISH ], @hub.done
  end

  test "publishes a leftover draft that already has all four matching files" do
    there draft: true
    publish
    assert_equal [ PUBLISH ], @hub.done
  end

  test "refuses immediately when the release is already published, complete or partial" do
    there draft: false
    refused "already published", "is PUBLIC"

    setup_again
    there draft: false, files: NAMES.first(2)
    refused "already published", "is PUBLIC"

    setup_again
    there draft: false
    @hub.latest = TAG
    refused "already published", "is PUBLIC"
  end

  test "refuses if a draft is published while uploading" do
    there draft: true, files: NAMES.first(1)
    @hub.on_change = ->(verb, hub) { hub.release["draft"] = false if verb == "upload" }
    error = assert_raises(PublishRelease::Refused) { publish }
    assert_match "published while uploading", error.message
    assert_match "is PUBLIC", error.message
    assert_equal [ upload(*NAMES.drop(1)) ], @hub.done
  end

  test "refuses before upload if a leftover draft is published after initial lookup" do
    there draft: true, files: NAMES.first(1)
    looks = 0
    @hub.on_api = lambda do |kind, hub|
      next unless kind == "releases"
      looks += 1
      hub.release["draft"] = false if looks == 1
    end
    error = assert_raises(PublishRelease::Refused) { run_with(out: @out) }
    assert_match "already published", error.message
    assert_match "is PUBLIC", error.message
    assert_empty @hub.done
  end

  test "refuses before edit if a draft is published during final tag check" do
    there draft: true
    tag_checks = 0
    @hub.on_api = lambda do |kind, hub|
      next unless kind == "tag"
      tag_checks += 1
      hub.release["draft"] = false if tag_checks == 2
    end
    error = assert_raises(PublishRelease::Refused) { run_with(out: @out) }
    assert_match "already published", error.message
    assert_match "is PUBLIC", error.message
    assert_empty @hub.done
  end

  test "refuses if the release ID changes between steps" do
    there draft: true, files: NAMES.first(1)
    @hub.on_change = ->(verb, hub) { hub.release["id"] = 999 if verb == "upload" }
    error = assert_raises(PublishRelease::Refused) { publish }
    assert_match "release ID changed", error.message
    assert_equal [ upload(*NAMES.drop(1)) ], @hub.done
  end

  test "refuses if a newly created draft is replaced by another release ID while hidden" do
    @hub.on_change = lambda do |verb, hub|
      if verb == "create"
        hub.hide = 1
        hub.release["id"] = 999
      end
    end
    error = assert_raises(PublishRelease::Refused) { publish }
    assert_match "release ID changed from 2 to 999", error.message
    assert_equal [ CREATE ], @hub.done
  end

  test "refuses loudly if an extra asset appears on the published release during edit" do
    @hub.on_change = lambda do |verb, hub|
      if verb == "edit"
        hub.release["assets"] << { "id" => 99, "name" => "extra.txt", "state" => "uploaded", "size" => 5, "digest" => "sha256:abc" }
      end
    end
    error = assert_raises(PublishRelease::Refused) { publish }
    assert_match "other files are on it: extra.txt", error.message
    assert_match "is PUBLIC", error.message
  end

  test "does not send a person to mark it Latest when a newer version is" do
    @hub.latest = "v1.10.0"
    said = publish
    assert_match "that is still v1.10.0. v1.10.0 is newer, so leave it there.", said
    assert_no_match "--latest", said
  end

  test "never replaces a file on a draft: one that differs stops it with cleanup instructions" do
    there draft: true, files: NAMES.last(1)
    @hub.release["assets"].first["digest"] = "sha256:#{"0" * 64}"
    refused "never replaced", "is a draft: only people with write access see it"
    assert_match "NOT the same", @out.string
    assert_match "gh api --method DELETE repos/o/r/releases/assets/73\n", @out.string
  end

  test "a file without a digest is not taken for the same" do
    there draft: true
    @hub.release["assets"].first["digest"] = nil
    refused "never replaced"
  end

  test "names the command to delete a file whose upload broke off" do
    there draft: true
    @hub.release["assets"][1]["state"] = "starter"
    refused "never replaced"
    assert_match "Its upload broke off", @out.string
    assert_match "gh api --method DELETE repos/o/r/releases/assets/71\n", @out.string
  end

  test "stops before any change when a question has no answer" do
    @hub.silent = true
    refused "HTTP 502", "GitHub does not say what state"
  end

  test "stops before any change when the tag names another commit, there are two releases, or the files are not the four" do
    @hub.tag_names = "2" * 40
    refused "but #{BUILT} was built", "There is no release"

    setup_again
    2.times { there draft: true }
    refused "there are 2 releases"

    setup_again
    File.write(File.join(@dist, NAMES.first), "")
    refused "empty: #{NAMES.first}"
    File.delete(File.join(@dist, NAMES.first))
    refused "does not hold the files"
  end

  test "stays a draft when an upload fails, or what is read back is not what was built" do
    broken = ->(verb, _) { raise PublishRelease::Refused, "gh release upload failed: HTTP 500" if verb == "upload" }
    changed = ->(verb, hub) { hub.release["assets"].last["digest"] = "sha256:0" if verb == "upload" }
    lost = ->(verb, hub) { hub.release["assets"].pop if verb == "upload" }
    { broken => "HTTP 500", changed => "read back", lost => "read back" }.each do |spoil, why|
      setup_again
      @hub.on_change = spoil
      error = assert_raises(PublishRelease::Refused) { publish }
      assert_match why, error.message
      assert_match "is a draft: only people with write access see it.", error.message
      assert_equal [ CREATE, upload(*NAMES) ], @hub.done
    end
  end

  test "does not publish a draft with other files on it, or when the tag moved meanwhile" do
    there draft: true
    @hub.release["assets"] << { "name" => "notes.txt", "state" => "uploaded" }
    refused "other files are on it: notes.txt"

    setup_again
    @hub.on_change = ->(verb, hub) { hub.tag_names = "2" * 40 if verb == "upload" }
    assert_match "but #{BUILT} was built", assert_raises(PublishRelease::Refused) { publish }.message
    assert_equal [ CREATE, upload(*NAMES) ], @hub.done
  end

  test "is not green when it is still a draft after publishing, or when Latest moved" do
    @hub.on_change = ->(verb, hub) { hub.release["draft"] = true if verb == "edit" }
    assert_match(/still a draft after publishing.*is a draft/, assert_raises(PublishRelease::Refused) { publish }.message)

    setup_again
    @hub.on_change = ->(verb, hub) { hub.latest = TAG if verb == "edit" }
    message = assert_raises(PublishRelease::Refused) { publish }.message
    assert_match "Put it back: gh release edit v1.2.2 --latest", message
    assert_match "is PUBLIC", message
  end

  test "a failing gh is an error, with what it said" do
    skip "no gh" unless system("which", "gh", out: File::NULL, err: File::NULL)
    error = assert_raises(PublishRelease::Refused) { PublishRelease::GH.call("release", "view", "--no-such-flag") }
    assert_match "gh release view failed: unknown flag", error.message
  end

  test "release-desktop workflow enforces self-drafting, least privilege, and no clobber" do
    workflow_text = Rails.root.join(".github/workflows/release-desktop.yml").read
    workflow = YAML.load(workflow_text)
    script_text = Rails.root.join("scripts/publish-release.rb").read

    on = workflow.fetch(true)
    assert_equal [ "v*" ], on.dig("push", "tags")
    assert on.key?("workflow_dispatch")
    assert_nil on["workflow_dispatch"]
    assert_equal({ "contents" => "read" }, workflow["permissions"])

    jobs = workflow.fetch("jobs")
    writers = jobs.select { |_, job| job.dig("permissions", "contents") == "write" }.keys
    assert_equal [ "publish" ], writers

    %w[build-macos build-windows build-linux].each do |name|
      job = jobs.fetch(name)
      assert_equal %w[preflight acceptance desktop], job["needs"]
      assert_equal "${{ steps.keep.outputs.artifact-id }}", job.dig("outputs", "artifact")
      upload_step = job.fetch("steps").find { |s| s["id"] == "keep" }
      assert_not_nil upload_step, "#{name} missing id: keep upload step"
      assert_equal "error", upload_step.dig("with", "if-no-files-found")
      job.fetch("steps").each do |step|
        assert_no_match(/\bgh\s+release\b/, step["run"].to_s, "#{name} must not call gh release")
      end
    end

    publish_job = jobs.fetch("publish")
    assert_equal "github.event_name == 'push'", publish_job["if"]
    assert_equal %w[build-macos build-windows build-linux], publish_job["needs"]
    assert_equal "release-${{ github.ref_name }}", publish_job.dig("concurrency", "group")
    assert_equal false, publish_job.dig("concurrency", "cancel-in-progress")
    assert_includes publish_job.fetch("steps").map { |s| s["run"].to_s }.join("\n"), "ruby scripts/publish-release.rb dist"

    rehearse_job = jobs.fetch("rehearse")
    assert_equal "github.event_name == 'workflow_dispatch'", rehearse_job["if"]
    assert_equal %w[build-macos build-windows build-linux], rehearse_job["needs"]
    assert_equal({ "contents" => "read" }, rehearse_job["permissions"])
    rehearse_runs = rehearse_job.fetch("steps").map { |s| s["run"].to_s }.join("\n")
    assert_includes rehearse_runs, "ruby scripts/rehearse-publish.rb dist"
    assert_no_match(/publish-release\.rb/, rehearse_runs)

    assert_includes script_text, "draft: true"
    assert_includes script_text, '"--draft=false"'
    assert_includes script_text, '"--latest=false"'
    non_comment_workflow = workflow_text.lines.reject { |line| line.lstrip.start_with?("#") }.join
    assert_no_match(/--clobber/, non_comment_workflow)
    assert_no_match(/"--clobber"/, script_text)
  end

  private

  def upload(*names) = [ "release upload", TAG, *names ].join(" ")

  def there(draft:, files: NAMES)
    @hub.releases << { "id" => 2, "tag_name" => TAG, "draft" => draft, "assets" => files.map { |name| self.class.asset(File.join(@dist, name)) } }
  end

  def changelog(text, version: TAG.delete_prefix("v"))
    @changelog&.close!
    @changelog = Tempfile.new("changelog")
    @changelog.write "# Changelog\n\n## Unreleased\n\nNot yet.\n\n## #{version} (2026-12-31)\n\n#{text}\n## 1.2.2 (2026-12-30)\n\nOlder.\n"
    @changelog.flush
  end

  def setup_again
    @hub, @out, @paused = Hub.new, StringIO.new, []
  end

  def refused(*why)
    error = assert_raises(PublishRelease::Refused) { publish }
    why.each { |words| assert_match words, error.message }
    assert_empty @hub.done
  end

  # Each case is played as a dry run first, which must change nothing. It stops
  # where the real run stops before its first change.
  def publish
    before, done = Marshal.dump(@hub.releases), @hub.done.dup
    dry = begin
      run_with(dry_run: true, out: StringIO.new)
    rescue PublishRelease::Refused => error
      error
    end
    assert_equal [ before, done ], [ Marshal.dump(@hub.releases), @hub.done ], "a dry run changed something"
    result = begin
      run_with(out: @out)
    rescue PublishRelease::Refused => error
      error
    end
    if dry.is_a?(PublishRelease::Refused)
      assert_kind_of PublishRelease::Refused, result, "only the dry run stopped: #{dry.message}"
      assert_match "Nothing was changed.", dry.message
    else
      assert_match(/\AWould upload \d of 4 files.*Nothing was changed\.\z/, dry)
    end
    raise result if result.is_a?(Exception)
    result
  end

  def run_with(**options)
    PublishRelease.new(folder: @dist, tag: TAG, sha: BUILT, repo: "o/r", gh: @hub, changelog: @changelog.path,
      versions: @versions, pause: ->(seconds) { @paused << seconds }, **options).run
  end
end
