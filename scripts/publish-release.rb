#!/usr/bin/env ruby
# Puts the desktop files on the GitHub release of their tag, and makes the
# release public only when all four are there:
#
#   ruby scripts/publish-release.rb [--dry-run] <folder>
#   ruby scripts/publish-release.rb --check-tag   # before building: only TAG is needed
#
# with TAG, SHA (the commit that was built), GITHUB_REPOSITORY and GH_TOKEN set.
# The release's notes are the version's section in CHANGELOG.md (with blob/main/
# links pinned to TAG), and under it what every release says, .github/release-notes.md.
#
# Policy:
# - An already-published release for TAG is always refused immediately: this
#   script never uploads, fills, or replaces anything on a published release.
# - A leftover draft release for TAG (from a failed run) can be retried cleanly:
#   assets already uploaded with state "uploaded" and matching sha256 digest are
#   skipped, missing files are uploaded without --clobber, and any differing or
#   incomplete asset is refused with exact hand-cleanup instructions.
# - A new release is created as a draft, uploaded without --clobber, verified by
#   reading back all four assets (state == "uploaded", exact sha256 digest, no
#   extra files) and re-checking the tag SHA, then published with --draft=false
#   --latest=false. Every step binds to the draft's release ID and rechecks that
#   it is still a draft immediately before upload and edit; because GitHub
#   Releases has no atomic compare-and-swap on draft, per-tag concurrency
#   (release-<tag>) and avoiding manual edits during a run cover the remaining
#   non-atomic interval. It never marks a release Latest: a person does, after
#   opening the four files (AGENTS.md).
# - With --dry-run it asks GitHub the same questions and changes nothing.
require "digest"
require "json"
require "open3"
require_relative "../lib/datum/version"

class PublishRelease
  Refused = Class.new(StandardError)

  KINDS = %w[Linux-amd64.deb Linux-x86_64.AppImage macOS-arm64-signed.dmg Windows-x64-setup.exe].freeze
  GH = lambda do |*command, stdin_data: nil|
    opts = stdin_data ? { stdin_data: stdin_data } : {}
    out, err, status = Open3.capture3("gh", *command, **opts)
    raise Refused, "gh #{command.first(2).join(" ")} failed: #{err.strip.tr("\n", " ")}" unless status.success?
    out.force_encoding(Encoding::UTF_8) # Whatever language the computer is set to.
  end

  CHANGELOG = File.expand_path("../CHANGELOG.md", __dir__)
  EVERY_RELEASE = File.expand_path("../.github/release-notes.md", __dir__)
  MAIN_BLOB_URL = "https://github.com/Lipford-Dutch/datum/blob/main/"

  # GitHub may be slow to show a change that it has taken.
  LOOKS = 6
  SECONDS_BETWEEN = 5

  def self.names(tag) = KINDS.map { |kind| "Datum-#{tag}-#{kind}" }

  # The versions the app and the desktop files say they are.
  def self.versions_inside
    desktop = File.expand_path("../desktop/src-tauri", __dir__)
    { "lib/datum/version.rb" => Datum::VERSION,
      "desktop/src-tauri/tauri.conf.json" => JSON.parse(File.read("#{desktop}/tauri.conf.json", encoding: "UTF-8"))["version"],
      "desktop/src-tauri/Cargo.toml" => File.read("#{desktop}/Cargo.toml", encoding: "UTF-8")[/^version = "(.*)"/, 1] }
  end

  def initialize(tag:, folder: nil, sha: nil, repo: nil, dry_run: false, gh: GH, out: $stdout,
    changelog: CHANGELOG, versions: self.class.versions_inside, pause: method(:sleep))
    @folder, @tag, @sha, @repo, @dry_run, @gh, @out = folder, tag, sha, repo, dry_run, gh, out
    @changelog, @versions, @pause = changelog, versions, pause
    @names = self.class.names(tag)
  end

  # What can be known of a tag before anything is built.
  def check_version
    raise Refused, "#{@tag} is not a version such as v1.2.3" unless @tag.match?(/\Av\d+(\.\d+)+\z/)
    other = @versions.reject { |_, version| "v#{version}" == @tag }
    raise Refused, "the tag is #{@tag}, but #{other.map { |file, version| "#{file} says #{version}" }.join(", ")}" if other.any?
    notes_from_changelog
  end

  # What it left, in one sentence. Raises Refused if it stopped.
  def run
    check_version
    check_folder
    notes = notes_from_changelog
    check_tag
    latest = latest_tag
    release = find_release
    if release && !release["draft"]
      raise Refused, "#{@tag} is already published; refusing to upload, fill, or change a published release"
    end
    check_extra_assets(release) if release
    missing = missing_from(release)
    if @dry_run
      return "Would upload #{missing.size} of #{@names.size} files to #{@tag} and publish it, not marked Latest. Nothing was changed."
    end

    if release
      @release_id = release["id"]
    else
      @release_id = create_draft(notes)
      release = wait_for_created_draft(@release_id)
    end

    if missing.any?
      # Recheck immediately before upload when reusing an existing draft.
      if release["assets"].any? || !@just_created
        release = require_bound_draft
        check_extra_assets(release)
        missing = missing_from(release)
      end
      # Without --clobber: a name taken since the look above is an error.
      gh "release", "upload", @tag, *missing.map { |name| File.join(@folder, name) } if missing.any?
    end
    release = read_back
    unless release["draft"]
      raise Refused, "#{@tag} was published while uploading; refusing to change a published release"
    end

    check_tag
    # Recheck bound draft and exact asset set immediately before publishing.
    release = require_bound_draft
    wrong = wrong_with(release)
    raise Refused, wrong if wrong

    gh "release", "edit", @tag, "--draft=false", "--latest=false"
    read_back(published: true)

    now = latest_tag
    if now != latest
      raise Refused, "Latest moved from #{latest} to #{now}. Put it back: gh release edit #{latest} --latest"
    end
    "#{@tag} is public with its four files, and NOT marked Latest: that is still #{latest}. #{next_step(latest)}"
  rescue Refused => error
    raise Refused, "#{error.message}. #{state}"
  end

  private

  def gh(*command) = @gh.call(*command, "--repo", @repo)

  def ask(path, *flags) = JSON.parse(@gh.call("api", *flags, "repos/#{@repo}/#{path}"))

  def check_folder
    found = Dir.children(@folder).sort
    raise Refused, "#{@folder} does not hold the files of #{@tag}, but: #{found.join(", ")}" if found != @names.sort
    empty = @names.select { |name| File.zero?(File.join(@folder, name)) }
    raise Refused, "empty: #{empty.join(", ")}" if empty.any?
    @digests = @names.to_h { |name| [ name, "sha256:#{Digest::SHA256.file(File.join(@folder, name)).hexdigest}" ] }
  end

  # The section's text as it is, with blob/main/ links pinned to @tag and each
  # paragraph on one line: GitHub shows a line break in a release's notes as a
  # line break. A fenced block stays as it is.
  def notes_from_changelog
    heading = /^## #{Regexp.escape(@tag.delete_prefix("v"))} .*\n/
    notes = File.read(@changelog, encoding: "UTF-8")[/#{heading}(.*?)(?=^## |\z)/m, 1].to_s.strip
    raise Refused, "CHANGELOG.md says nothing about #{@tag}" if notes.empty?
    notes = notes.gsub(MAIN_BLOB_URL, "https://github.com/Lipford-Dutch/datum/blob/#{@tag}/")
    every = File.read(EVERY_RELEASE, encoding: "UTF-8").gsub("THIS_TAG", @tag).strip
    notes = notes.gsub(/(^ *```.*?^ *```[^\n]*(?:\n|\z))|(?<=\S)\n(?! *(?:[-*+>|#]|\d+\. |```)|\n) */m) { $1 || " " }
    "#{notes}\n\n#{every}"
  end

  def check_tag
    named = ask("commits/refs/tags/#{@tag}")["sha"]
    raise Refused, "#{@tag} names #{named} now, but #{@sha} was built" if named != @sha
  end

  def latest_tag = ask("releases/latest")["tag_name"]

  # Asked as a list, drafts too, so that a failed question is an error and never
  # "there is no release".
  def find_release
    found = ask("releases?per_page=100", "--paginate", "--slurp").flatten(1).select { |release| release["tag_name"] == @tag }
    raise Refused, "there are #{found.size} releases for #{@tag}" if found.size > 1
    found.first
  end

  def check_extra_assets(release)
    others = release["assets"].map { |asset| asset["name"] } - @names
    raise Refused, "other files are on it: #{others.join(", ")}" if others.any?
  end

  def missing_from(release)
    differ = []
    missing = @names.select do |name|
      there = release && release["assets"].find { |asset| asset["name"] == name }
      if there.nil?
        @out.puts "#{name}: not there yet"
        next true
      end
      if there["state"] == "uploaded" && there["digest"] == @digests[name]
        @out.puts "#{name}: already there, and the same"
      else
        differ << name
        explain name, there
      end
      false
    end
    return missing if differ.empty?

    raise Refused, "other files are there under these names: #{differ.join(", ")}. A file that is there is never replaced"
  end

  def explain(name, there)
    @out.puts "#{name}: already there, and NOT the same",
      "  there: #{there["state"]}, #{there["size"]} bytes, #{there["digest"]}",
      "  ours:  uploaded, #{File.size(File.join(@folder, name))} bytes, #{@digests[name]}"
    return if @dry_run

    if there["state"] != "uploaded"
      @out.puts "  Its upload broke off. Delete this one file by hand, then re-run the failed jobs:",
        "    gh api --method DELETE repos/#{@repo}/releases/assets/#{there["id"]}"
    else
      @out.puts "  Inspect the leftover draft asset and delete it by hand (or delete the draft) before retrying:",
        "    gh api --method DELETE repos/#{@repo}/releases/assets/#{there["id"]}"
    end
  end

  def create_draft(notes)
    payload = JSON.generate(tag_name: @tag, name: "Datum #{@tag}", body: notes, draft: true)
    created = JSON.parse(@gh.call("api", "--method", "POST", "repos/#{@repo}/releases", "--input", "-", stdin_data: payload))
    id = created["id"]
    unless id.is_a?(Integer) && id.positive? && created["draft"] == true && created["tag_name"] == @tag
      raise Refused, "unexpected response creating draft #{@tag}: id=#{id.inspect}, draft=#{created["draft"].inspect}, tag_name=#{created["tag_name"].inspect}"
    end
    id
  end

  def wait_for_created_draft(release_id)
    @just_created = true
    LOOKS.times do |look|
      @pause.call(SECONDS_BETWEEN) if look.positive?
      release = find_release
      next unless release
      check_release_id(release, expected_id: release_id)
      raise Refused, "#{@tag} is already published; refusing to upload, fill, or change a published release" unless release["draft"]
      return release
    end
    raise Refused, "GitHub does not show the release"
  end

  def require_bound_draft
    release = find_release
    raise Refused, "GitHub does not show the release" unless release
    check_release_id(release)
    unless release["draft"]
      raise Refused, "#{@tag} is already published; refusing to upload, fill, or change a published release"
    end
    release
  end

  def check_release_id(release, expected_id: @release_id)
    return unless expected_id && release["id"] != expected_id
    raise Refused, "#{@tag} release ID changed from #{expected_id} to #{release["id"]}"
  end

  def read_back(published: false)
    wrong = nil
    LOOKS.times do |look|
      @pause.call(SECONDS_BETWEEN) if look.positive?
      release = find_release
      check_release_id(release) if release
      wrong = wrong_with(release) || ("it is still a draft after publishing" if published && release["draft"])
      return release unless wrong
    end
    raise Refused, wrong
  end

  def wrong_with(release)
    return "GitHub does not show the release" unless release
    return "#{@tag} release ID changed from #{@release_id} to #{release["id"]}" if @release_id && release["id"] != @release_id
    others = release["assets"].map { |asset| asset["name"] } - @names
    return "other files are on it: #{others.join(", ")}" if others.any?
    wrong = @names.reject do |name|
      release["assets"].any? { |asset| asset["name"] == name && asset["state"] == "uploaded" && asset["digest"] == @digests[name] }
    end
    "read back, these are missing or not the same: #{wrong.join(", ")}" if wrong.any?
  end

  def next_step(latest)
    if version(latest) > version(@tag)
      return "#{latest} is newer, so leave it there."
    end
    "Next, a person downloads and opens the four files and reads the version inside; only then: " \
      "gh release edit #{@tag} --latest --repo #{@repo}. No other edit of the release before that."
  end

  def version(tag) = Gem::Version.new(tag.delete_prefix("v"))

  # After it stopped: what can people see?
  def state
    return "Nothing was changed." if @dry_run
    release = find_release
    return "There is no release #{@tag}." unless release
    release["draft"] ? "#{@tag} is a draft: only people with write access see it." : "#{@tag} is PUBLIC: look at it now."
  rescue Refused, JSON::ParserError
    "GitHub does not say what state #{@tag} is in: look at it now."
  end
end

if $PROGRAM_NAME == __FILE__
  dry_run = ARGV.delete("--dry-run")
  check_tag = ARGV.delete("--check-tag")
  abort "usage: ruby scripts/publish-release.rb [--dry-run] <folder> | --check-tag" unless ARGV.size == (check_tag ? 0 : 1)
  begin
    if check_tag
      PublishRelease.new(tag: ENV.fetch("TAG")).check_version
      puts "#{ENV["TAG"]} is the version inside, and CHANGELOG.md has its notes."
      exit
    end
    $stdout.sync = true
    said = PublishRelease.new(folder: ARGV.first, tag: ENV.fetch("TAG"), sha: ENV.fetch("SHA"),
      repo: ENV.fetch("GITHUB_REPOSITORY"), dry_run: dry_run).run
    puts said
    File.write(ENV["GITHUB_STEP_SUMMARY"], "#{said}\n", mode: "a") if ENV["GITHUB_STEP_SUMMARY"]
  rescue PublishRelease::Refused => error
    abort "::error::#{error.message}"
  end
end
