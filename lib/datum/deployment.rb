require "ipaddr"
require "uri"

module Datum
  # M15: the settings that depend on where datum is served from, read from
  # the environment once at boot (config/application.rb and
  # config/environments/production.rb). Plain Ruby, so it is tested without
  # booting each environment. docs/INSTALL.md explains each variable.
  #
  # DATUM_TRUSTED_PROXIES: who may say, in X-Forwarded-For, which address a
  # request came from. Unset, nobody: every request's address is the one it
  # came from, which is right for datum used directly on a home network.
  # Behind a proxy or a tunnel, name the address (or CIDR range) it reaches
  # datum from, comma separated, such as 172.31.250.1 (on Linux, the gateway
  # of datum's own compose network, which a proxy on the same computer
  # connects from); "loopback" names 127.0.0.0/8 and ::1, a proxy on the
  # same computer when datum runs without Docker. There is no preset for
  # "every private address": that would trust every visitor on the network.
  #
  # DATUM_URL: the address members open, such as https://datum.example.com.
  # Its host is the only one served (DNS rebinding protection) and its origin
  # the only one live updates accept. https:// turns on HTTPS only: plain
  # HTTP is sent to HTTPS, cookies are secure and browsers are told to keep
  # to HTTPS. Unset, or http://, serves plain HTTP on any host name, for a
  # home network.
  class Deployment
    LOOPBACK = %w[127.0.0.0/8 ::1/128].freeze

    def initialize(env = ENV)
      @env = env
    end

    # The proxies to trust, as IPAddr ranges (empty: nobody).
    def trusted_proxies
      words = @env["DATUM_TRUSTED_PROXIES"].to_s.split(",").map(&:strip).reject(&:empty?)
      words.flat_map { it.casecmp?("loopback") ? LOOPBACK : [ it ] }.uniq.map { range(it) }
    end

    # The address members open, or nil when unset.
    def url
      text = @env["DATUM_URL"].to_s.strip
      return if text.empty?

      uri = URI.parse(text)
      raise ArgumentError, "DATUM_URL is #{text.inspect}, which is not an address like https://datum.example.com." unless uri.is_a?(URI::HTTP) && uri.host.to_s != ""

      uri
    rescue URI::InvalidURIError
      raise ArgumentError, "DATUM_URL is #{text.inspect}, which is not an address like https://datum.example.com."
    end

    def https? = url&.scheme == "https"

    # The configured base URL without a trailing slash, or nil when unset.
    def base_url
      uri = url
      return unless uri

      uri.to_s.sub(%r{/+\z}, "")
    end

    # The host names served: DATUM_URL's, or any (an empty list) when unset.
    def hosts = url ? [ url.host ] : []

    # The origins Action Cable accepts: DATUM_URL's, or nil (the page's own
    # host, Rails' default) when unset.
    def cable_origins
      return unless url

      default_port = url.port == url.default_port
      [ "#{url.scheme}://#{url.host}#{":#{url.port}" unless default_port}" ]
    end

    private
      def range(text)
        IPAddr.new(text)
      rescue IPAddr::Error
        raise ArgumentError, "DATUM_TRUSTED_PROXIES names #{text.inspect}, which is not an address, a range such as 172.31.250.0/24, or loopback."
      end
  end
end
