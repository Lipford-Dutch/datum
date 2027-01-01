#!/usr/bin/env ruby
# Asks GitHub what publishing asks, before there is a tag to publish. A dry run
# of release-desktop.yml runs it with the files it built:
#
#   ruby scripts/rehearse-publish.rb <folder>
#
# with GITHUB_REPOSITORY and GH_TOKEN (one that may only read) set. Strictly
# read-only: validates the four freshly built dry-run artifacts, checks the
# version and changelog inside this checkout, verifies the newest public
# release's four uploaded assets and digests, and proves PublishRelease in
# --dry-run mode refuses the already-published release without changing anything.
require "digest"
require "fileutils"
require "tmpdir"
require_relative "publish-release"

folder = ARGV.fetch(0)
repo = ENV.fetch("GITHUB_REPOSITORY")
$stdout.sync = true

puts "== Validating freshly built dry-run artifacts in #{folder}"
built_files = Dir.children(folder).sort
abort "::error::expected 4 dry-run artifacts in #{folder}, found #{built_files.size}: #{built_files.join(", ")}" unless built_files.size == 4

by_kind = {}
PublishRelease::KINDS.each do |kind|
  ext = File.extname(kind)
  matches = built_files.select { |name| name.start_with?("Datum-dryrun-") && name.end_with?(ext) }
  abort "::error::expected one Datum-dryrun-*#{ext} artifact, found: #{matches.join(", ")}" unless matches.one?
  path = File.join(folder, matches.first)
  abort "::error::dry-run artifact is empty: #{matches.first}" if File.zero?(path)
  by_kind[kind] = path
  puts "  #{matches.first}: #{File.size(path)} bytes"
end

puts "== Checking version and changelog for v#{Datum::VERSION}"
PublishRelease.new(tag: "v#{Datum::VERSION}").check_version
puts "  v#{Datum::VERSION} matches version files and CHANGELOG.md"

releases = JSON.parse(PublishRelease::GH.call("api", "--paginate", "--slurp", "repos/#{repo}/releases?per_page=100")).flatten(1)
newest = releases.find { |release| !release["draft"] }
abort "::error::no published release found in #{repo}" unless newest
tag = newest["tag_name"]

# The commit of the tag, found another way than publish-release.rb does. An
# annotated tag has a second line, which names the commit.
refs, status = Open3.capture2("git", "ls-remote", "https://github.com/#{repo}", "refs/tags/#{tag}", "refs/tags/#{tag}^{}")
abort "::error::git does not name the commit of #{tag}" unless status.success? && !refs.empty?
sha = refs.lines.last.split.first
puts "== Rehearsing read-only against #{tag} at #{sha}"

Dir.mktmpdir do |work|
  play = lambda do |files|
    # This tree may have a newer version than that release.
    PublishRelease.new(folder: files, tag: tag, sha: sha, repo: repo, dry_run: true, versions: {}).run
  end

  puts "== Verifying readback and sha256 digests of #{tag}"
  same = File.join(work, "same")
  PublishRelease::GH.call("release", "download", tag, "--repo", repo, "--dir", same,
    *PublishRelease.names(tag).flat_map { |name| [ "--pattern", name ] })
  expected = PublishRelease.names(tag)
  assets = newest["assets"]
  extra = assets.map { |asset| asset["name"] } - expected
  abort "::error::unexpected assets on #{tag}: #{extra.join(", ")}" if extra.any?
  expected.each do |name|
    asset = assets.find { |a| a["name"] == name }
    abort "::error::missing asset #{name} on #{tag}" unless asset
    abort "::error::asset #{name} state is #{asset["state"]}, expected uploaded" unless asset["state"] == "uploaded"
    digest = "sha256:#{Digest::SHA256.file(File.join(same, name)).hexdigest}"
    abort "::error::digest mismatch for #{name}: local #{digest} vs remote #{asset["digest"]}" unless asset["digest"] == digest
    puts "  #{name}: verified (#{digest})"
  end

  puts "== Dry-run against published #{tag} with its own files: must be refused"
  begin
    play.(same)
    abort "::error::published release #{tag} was not refused with its own files"
  rescue PublishRelease::Refused => error
    puts "  Refused: #{error.message}"
    abort "::error::unexpected refusal reason: #{error.message}" unless error.message.include?("already published")
  end

  puts "== Dry-run against published #{tag} with this build's files: must be refused"
  other = File.join(work, "other")
  FileUtils.mkdir other
  PublishRelease::KINDS.zip(expected).each do |kind, name|
    FileUtils.cp by_kind.fetch(kind), File.join(other, name)
  end
  begin
    play.(other)
    abort "::error::published release #{tag} was not refused with freshly built files"
  rescue PublishRelease::Refused => error
    puts "  Refused: #{error.message}"
    abort "::error::unexpected refusal reason: #{error.message}" unless error.message.include?("already published")
  end
end

puts "Rehearsed with #{tag}. Nothing was uploaded or changed."
