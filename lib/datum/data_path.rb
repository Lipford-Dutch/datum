require "pathname"

# The folder that holds every SQLite database and every stored file.
# DATUM_DATA sets it; unset, it is the app's own storage/. Plain Ruby, so
# bin/datum backup and restore find it without loading Rails.
module Datum
  def self.data_path
    given = ENV["DATUM_DATA"].to_s.strip
    Pathname.new(given.empty? ? File.expand_path("../../storage", __dir__) : given).expand_path
  end

  # Whether path is folder or under it, links followed and, where the disk
  # ignores capitals, ignoring them. path need not exist yet.
  def self.inside?(path, folder)
    return false unless File.directory?(folder)

    Pathname.new(path).expand_path.ascend.find(&:exist?).realpath.ascend.any? { File.identical?(it, folder) }
  end
end
