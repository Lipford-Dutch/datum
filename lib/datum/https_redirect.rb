require "rack"

module Datum
  # M15: with DATUM_URL=https://..., a request a trusted proxy passes on as
  # plain HTTP (X-Forwarded-Proto: http) is sent to the same path at
  # DATUM_URL over HTTPS: 301 for a read, 308 for anything else, so a form
  # is not resent as a GET. Only a trusted proxy's word counts, and the
  # address sent to is DATUM_URL's, never the request's Host. A request with
  # no such header is taken as HTTPS (the proxy ended TLS: assume_ssl); the
  # health check is answered either way.
  class HttpsRedirect
    def initialize(app, url, proxies)
      @app, @url, @proxies = app, url, proxies
    end

    def call(env)
      return @app.call(env) unless plain?(env) && env["PATH_INFO"] != "/up"

      location = "https://#{@url.host}#{":#{@url.port}" unless @url.port == 443}#{env["PATH_INFO"]}"
      location += "?#{env["QUERY_STRING"]}" unless env["QUERY_STRING"].to_s.empty?
      status = %w[GET HEAD].include?(env["REQUEST_METHOD"]) ? 301 : 308
      [ status, { "location" => location, "content-type" => "text/plain; charset=utf-8" }, [ "This address is served over HTTPS: #{location}\n" ] ]
    end

    private
      def plain?(env)
        proto = env["HTTP_X_FORWARDED_PROTO"].to_s.split(",").first.to_s.strip.downcase
        proto == "http" && trusted?(env["REMOTE_ADDR"])
      end

      def trusted?(address)
        ip = IPAddr.new(address.to_s)
        ip = ip.native if ip.ipv4_mapped? # as in RemoteIp
        @proxies.any? { it.include?(ip) }
      rescue IPAddr::Error
        false
      end
  end
end
