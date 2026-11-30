require "ipaddr"
require "uri"

module Datum
  # M15: the settings that depend on where datum is served from, read from
  # the environment once at boot (config/application.rb and
  # config/environments/production.rb). Plain Ruby, so it is tested without
  # booting each environment. docs/INSTALL.md explains each variable.
  #
  # DATUM_TRUSTED_PROXIES: who may say, in X-Forwarded-For, which address a
  # request came from. Comma separated: "loopback" (127.0.0.0/8 and ::1, the
  # default: Thruster in the image, or a proxy on the same machine),
  # "private" (loopback and the private ranges: a proxy in another container,
  # a Cloudflare Tunnel, or a reverse proxy in front of the container),
  # addresses or ranges such as 10.0.0.2 or 172.18.0.0/16, or "none" (trust
  # nobody: every request's address is the one it came from).
  #
  # DATUM_URL: the address members open, such as https://datum.example.com.
  # Its host is the only one served (DNS rebinding protection) and its origin
  # the only one live updates accept. https:// turns on HTTPS only: plain
  # HTTP is sent to HTTPS, cookies are secure and browsers are told to keep
  # to HTTPS. Unset, or http://, serves plain HTTP on any host name, for a
  # home network.
  class Deployment
    LOOPBACK = %w[127.0.0.0/8 ::1/128].freeze
    PRIVATE = (LOOPBACK + %w[10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 fc00::/7 fe80::/10]).freeze

    def initialize(env = ENV)
      @env = env
    end

    # The proxies to trust, as IPAddr ranges (empty for "none").
    def trusted_proxies
      words = @env["DATUM_TRUSTED_PROXIES"].to_s.split(",").map(&:strip).reject(&:empty?)
      words = [ "loopback" ] if words.empty?
      return [] if words == [ "none" ]

      words.flat_map do |word|
        case word.downcase
        when "loopback" then LOOPBACK
        when "private" then PRIVATE
        when "none" then raise ArgumentError, "DATUM_TRUSTED_PROXIES is #{@env["DATUM_TRUSTED_PROXIES"].inspect}: \"none\" cannot be combined with other proxies."
        else [ word ]
        end
      end.uniq.map { range(it) }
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
        raise ArgumentError, "DATUM_TRUSTED_PROXIES names #{text.inspect}, which is not an address, a range, loopback, private or none."
      end
  end
end
