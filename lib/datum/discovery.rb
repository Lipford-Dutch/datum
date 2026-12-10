# Toggle for public zero-PII discovery endpoints (/llms.txt, /.well-known/datum.json).
module Datum::Discovery
  DISABLED = %w[0 false no off].freeze

  def self.enabled?
    !DISABLED.include?(ENV["DATUM_DISCOVERY"].to_s.strip.downcase)
  end
end
