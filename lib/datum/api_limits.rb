# M11: how many requests one API token may make in a minute, from
# DATUM_API_RATE_LIMIT (a whole number); 600 when unset. Past it the API and
# MCP answer 429 with Retry-After.
module Datum
  API_RATE_LIMIT_DEFAULT = 600

  class << self
    def api_rate_limit
      text = ENV["DATUM_API_RATE_LIMIT"].to_s.strip
      return API_RATE_LIMIT_DEFAULT if text.empty?

      number = Integer(text, 10) rescue nil
      raise ArgumentError, "DATUM_API_RATE_LIMIT is #{text.inspect}, which is not a whole number of requests a minute." unless number&.positive?

      number
    end
  end
end
