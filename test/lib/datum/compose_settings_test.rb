require "test_helper"

# Every DATUM_ setting the app reads reaches a Docker install: compose.yml
# passes it into the container and docs/INSTALL.md lists it (#97, as #45
# before it). A setting that is not for a Docker install is named here, with
# why, so a new one cannot be forgotten in compose.yml a fourth time.
class ComposeSettingsTest < ActiveSupport::TestCase
  NOT_FOR_DOCKER = {
    "DATUM_DATA" => "the image sets it to its volume, /data",
    "DATUM_DESKTOP" => "the desktop app sets it for its own server",
    "DATUM_PROFILE" => "the bin/datum command line on a person's computer",
    "DATUM_PROFILES_PATH" => "the bin/datum command line on a person's computer",
    "DATUM_TOKEN" => "the bin/datum command line on a person's computer"
  }.freeze

  test "every setting the app reads is passed through compose.yml and listed in docs/INSTALL.md" do
    read = Dir[Rails.root.join("{app,lib,config}/**/*.rb")].flat_map { File.read(it).scan(/["'](DATUM_[A-Z0-9_]+)["']/).flatten }.uniq.sort
    assert_includes read, "DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS", "the scan finds what the app reads"

    compose = Rails.root.join("compose.yml").read
    passed = compose.scan(/^\s+(DATUM_[A-Z0-9_]+): \$\{\1:-\}$/).flatten
    install = Rails.root.join("docs/INSTALL.md").read
    (read - NOT_FOR_DOCKER.keys).each do |name|
      assert_includes passed, name, "compose.yml passes #{name} into the container"
      assert_match(/^#\s+#{name}\b/, compose, "compose.yml's header says what #{name} is")
      assert_match(/^\| `#{name}` \|/, install, "docs/INSTALL.md's settings list #{name}")
    end
  end
end
