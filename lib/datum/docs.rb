# #100: where Help's "Docs" goes, from DATUM_DOCS_URL (an http or https
# address), so an install with docs of its own can send people there;
# datum's own docs when it is unset.
module Datum
  DOCS_URL_DEFAULT = "https://lipfordutch.com/datum/docs/".freeze

  class << self
    def docs_url(env = ENV)
      text = env["DATUM_DOCS_URL"].to_s.strip
      return DOCS_URL_DEFAULT if text.empty?
      raise ArgumentError, "DATUM_DOCS_URL is #{text.inspect}, which is not a web address. Use one that starts with https://." unless text.match?(%r{\Ahttps?://[^\s/]+}i)

      text
    end
  end
end
