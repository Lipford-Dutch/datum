require "test_helper"
require "open3"

# M15: the settings for being served behind a proxy or a tunnel, from the
# environment: which proxies may name the visitor's address, HTTPS, the
# host names served and the origins live updates take.
class DeploymentTest < ActiveSupport::TestCase
  test "trusted proxies: loopback by default, private ranges, addresses, or none" do
    assert_equal %w[127.0.0.0/8 ::1/128], ranges(nil)
    assert_includes ranges("private"), "172.16.0.0/12"
    assert_includes ranges("private"), "127.0.0.0/8"
    assert_equal %w[127.0.0.0/8 ::1/128 10.0.0.2/32], ranges("loopback, 10.0.0.2")
    assert_equal [ "172.18.0.0/16" ], ranges("172.18.0.0/16")
    assert_equal [], ranges("none")
    error = assert_raises(ArgumentError) { ranges("my proxy") }
    assert_equal 'DATUM_TRUSTED_PROXIES names "my proxy", which is not an address, a range, loopback, private or none.', error.message
    assert_raises(ArgumentError) { ranges("none,loopback") }
  end

  test "DATUM_URL decides HTTPS, the hosts served and the origins live updates take" do
    plain = Datum::Deployment.new({})
    assert_not plain.https?
    assert_equal [], plain.hosts
    assert_nil plain.cable_origins

    served = Datum::Deployment.new("DATUM_URL" => "https://datum.example.com/")
    assert served.https?
    assert_equal [ "datum.example.com" ], served.hosts
    assert_equal [ "https://datum.example.com" ], served.cable_origins

    home = Datum::Deployment.new("DATUM_URL" => "http://192.168.1.20:3000")
    assert_not home.https?
    assert_equal [ "http://192.168.1.20:3000" ], home.cable_origins
    assert_raises(ArgumentError) { Datum::Deployment.new("DATUM_URL" => "datum.example.com").url }
  end

  test "behind a trusted proxy the visitor's address is the forwarded one; from anyone else the header is ignored" do
    proxies = Datum::Deployment.new("DATUM_TRUSTED_PROXIES" => "loopback,172.18.0.0/16").trusted_proxies
    assert_equal "203.0.113.9", address(proxies, "127.0.0.1", "203.0.113.9")
    assert_equal "203.0.113.9", address(proxies, "127.0.0.1", "203.0.113.9, 172.18.0.5"), "a chain of trusted proxies"
    assert_equal "203.0.113.9", address(proxies, "127.0.0.1", "6.6.6.6, 203.0.113.9"), "what the visitor wrote before it is ignored"
    assert_equal "198.51.100.4", address(proxies, "198.51.100.4", "203.0.113.9"), "a visitor cannot name another address"
    assert_equal "127.0.0.1", address(proxies, "127.0.0.1", "not an address")
    assert_equal "127.0.0.1", address(proxies, "127.0.0.1", nil)
    assert_equal "127.0.0.1", address([], "127.0.0.1", "203.0.113.9"), "none: nobody is trusted"
  end

  test "the app uses it in place of Rails' own, and production boots with the settings" do
    assert_includes Rails.application.middleware.map(&:klass), Datum::RemoteIp
    assert_not_includes Rails.application.middleware.map(&:klass), ActionDispatch::RemoteIp

    out, err, status = production("DATUM_URL" => "https://datum.example.com", "DATUM_TRUSTED_PROXIES" => "private")
    assert status.success?, err
    assert_equal [ "true", "true", "[\"datum.example.com\"]", "[\"https://datum.example.com\"]", "true", "true", "true" ], out.lines.map(&:strip)

    out, err, status = production({})
    assert status.success?, err
    assert_equal [ "false", "false", "[]", "nil", "true", "true", "true" ], out.lines.map(&:strip)
  end

  private
    def ranges(text)
      Datum::Deployment.new("DATUM_TRUSTED_PROXIES" => text).trusted_proxies.map { "#{it}/#{it.prefix}" }
    end

    def address(proxies, connected, forwarded)
      seen = nil
      app = Datum::RemoteIp.new(->(env) { seen = ActionDispatch::Request.new(env).remote_ip; [ 200, {}, [] ] }, proxies)
      env = Rack::MockRequest.env_for("/", "REMOTE_ADDR" => connected)
      env["HTTP_X_FORWARDED_FOR"] = forwarded if forwarded
      app.call(env)
      seen
    end

    # Boots production in a scratch data folder and prints its settings: force_ssl,
    # assume_ssl, hosts, cable origins, logging to standard output, tokens
    # filtered, and the proxies in use.
    def production(env)
      script = <<~RUBY
        config = Rails.application.config
        puts config.force_ssl, config.assume_ssl, config.hosts.inspect, config.action_cable.allowed_request_origins.inspect
        puts Rails.logger.broadcasts.any? { it.instance_variable_get(:@logdev)&.dev == STDOUT }
        puts ActiveSupport::ParameterFilter.new(config.filter_parameters).filter("token" => "datum_x")["token"] == "[FILTERED]"
        puts Rails.application.middleware.map(&:klass).include?(Datum::RemoteIp)
      RUBY
      Dir.mktmpdir do |data|
        base = { "RAILS_ENV" => "production", "DATUM_DATA" => data, "SECRET_KEY_BASE_DUMMY" => "1", "DATUM_URL" => nil, "DATUM_TRUSTED_PROXIES" => nil }
        Open3.capture3(base.merge(env), RbConfig.ruby, Rails.root.join("bin/rails").to_s, "runner", script, chdir: Rails.root.to_s)
      end
    end
end
