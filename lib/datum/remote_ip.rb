require "ipaddr"

module Datum
  # M15: the address a request came from (request.remote_ip), which the
  # sign-in, public link, public form and API rate limits key on. It takes
  # the place of Rails' own RemoteIp, which believes X-Forwarded-For from
  # anyone, so any visitor could send a new address with each request and
  # never be limited. Here X-Forwarded-For counts only as far as trusted
  # proxies (Datum::Deployment#trusted_proxies) vouch for it: starting from
  # the address that connected, each trusted proxy names the one before it,
  # and the first address that is not a trusted proxy is the visitor's.
  class RemoteIp
    def initialize(app, proxies)
      @app = app
      @proxies = proxies
    end

    def call(env)
      env["action_dispatch.remote_ip"] = address(env)
      @app.call(env)
    end

    private
      def address(env)
        connected = env["REMOTE_ADDR"].to_s.strip
        named = env["HTTP_X_FORWARDED_FOR"].to_s.split(",").map(&:strip).reject(&:empty?)
        current = connected
        while trusted?(current) && (previous = named.pop)
          break unless valid?(previous)

          current = previous
        end
        current
      end

      def trusted?(text)
        ip = parse(text)
        ip = ip.native if ip&.ipv4_mapped? # how a server listening on IPv6 names an IPv4 proxy
        ip && @proxies.any? { it.include?(ip) }
      end

      def valid?(text) = !parse(text).nil?

      def parse(text)
        IPAddr.new(text)
      rescue IPAddr::Error
        nil
      end
  end
end
