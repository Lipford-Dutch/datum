require "test_helper"

# Where a webhook may send (M11): refused for a scheme that is not http or
# https, loopback, link-local and private addresses (unless allowed), a
# redirect, a DNS answer that changes to one of those before the send; the
# connection goes to the address checked; slow and long answers are cut off.
class WebhookAddressesTest < ActiveSupport::TestCase
  setup { @listener = WebhookListener.new }
  teardown { @listener.close }

  test "only http and https URLs with a host" do
    [ "ftp://example.com/x", "javascript:alert(1)", "file:///etc/passwd", "gopher://example.com", "http://", "not a url", "",
      "http://user:pass@example.com/", "https://#{"a" * 2001}.com" ].each do |url|
      webhook = Webhook.new(created_by: members(:owner), url: url, events: Webhook::EVENTS)
      assert_not webhook.valid?, url
    end
  end

  test "loopback, private and shared addresses are refused unless allowed; link-local and reserved always" do
    %w[127.0.0.1 10.1.2.3 172.16.5.4 192.168.1.10 100.64.0.1 198.18.0.5 [::1] [fd00::1] [::ffff:127.0.0.1]
      [64:ff9b::7f00:1] [64:ff9b:1::a00:1] [2002:7f00:1::1] [2001:0:4136:e378:8000:63bf:3fff:fdd2]].each do |host|
      refused = Webhook.new(created_by: members(:owner), url: "http://#{host}/hook", events: Webhook::EVENTS)
      assert_not refused.valid?, host
      assert_match "private address", refused.errors.full_messages.to_sentence, host
      assert Webhook.new(created_by: members(:owner), url: "http://#{host}/hook", events: Webhook::EVENTS, allow_private: true).valid?, host
    end
    %w[169.254.169.254 0.0.0.0 224.0.0.1 [fe80::1] [fd00:ec2::254]].each do |host|
      refused = Webhook.new(created_by: members(:owner), url: "http://#{host}/hook", events: Webhook::EVENTS, allow_private: true)
      assert_not refused.valid?, host
      assert_match "link-local or reserved", refused.errors.full_messages.to_sentence, host
    end
  end

  test "a cloud's metadata addresses are refused even when private ones are allowed, translated ones too" do
    before = ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"]
    ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"] = "100.64.0.0/10,fc00::/7,64:ff9b::/96"
    %w[100.100.100.200 192.0.0.192 168.63.129.16 fd00:ec2::254 fd00:ec2::23 fd20:ce::254 fd00:c1::a9fe:a9fe fd00:42::42
      ::ffff:100.100.100.200 64:ff9b::a9fe:a9fe 64:ff9b:1::a9fe:a9fe 2002:a9fe:a9fe::1 64:ff9b::6464:64c8].each do |address|
      [ true, false ].each do |allow_private|
        resolving("meta.example" => [ address ]) do
          refused = assert_raises(Webhooks::Address::Refused, address) { Webhooks::Address.check("http://meta.example/hook", allow_private: allow_private) }
          assert_match "link-local or reserved", refused.message, address
        end
      end
    end
    %w[100.100.100.201 100.64.0.1 fd20:ce::253 64:ff9b::a00:1 2002:a00:1::1].each do |address|
      resolving("near.example" => [ address ]) { assert Webhooks::Address.check("http://near.example/hook", allow_private: true), address }
    end
  ensure
    before.nil? ? ENV.delete("DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS") : ENV["DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS"] = before
  end

  # RFC 6052 §2.3: where the IPv4 address sits depends on the prefix's length,
  # and 64:ff9b:1::/48 (RFC 8215) may be used with any from /48 to /96.
  test "a metadata address is found in every layout a local translation prefix may use" do
    layouts = { "169.254.169.254" => %w[64:ff9b:1:a9fe:a9:fe00:: 64:ff9b:1:7a9:fe:a9fe:: 64:ff9b:1:7:a9:fea9:fe00:0 64:ff9b:1:7::a9fe:a9fe],
      "100.100.100.200" => %w[64:ff9b:1:6464:64:c800:: 64:ff9b:1:764:64:64c8:: 64:ff9b:1:7:64:6464:c800:0 64:ff9b:1:7::6464:64c8] }
    layouts.each do |inner, forms|
      forms.each do |address|
        resolving("nat.example" => [ address ]) do
          assert_raises(Webhooks::Address::Refused, "#{inner} as #{address}") { Webhooks::Address.check("http://nat.example/hook", allow_private: true) }
        end
      end
    end
    %w[64:ff9b:1:a00:0:100:: 64:ff9b:1:70a:0:1:: 64:ff9b:1:7:a:0:100:0 64:ff9b:1:7::a00:1].each do |address| # 10.0.0.1
      resolving("nat.example" => [ address ]) { assert Webhooks::Address.check("http://nat.example/hook", allow_private: true), address }
    end
  end

  test "a host is refused when any of its addresses is private" do
    resolving("hooks.example" => [ "93.184.216.34", "10.0.0.7" ], "public.example" => [ "93.184.216.34" ]) do
      assert_not Webhook.new(created_by: members(:owner), url: "https://hooks.example/x", events: Webhook::EVENTS).valid?
      assert Webhook.new(created_by: members(:owner), url: "https://public.example/x", events: Webhook::EVENTS).valid?
    end
  end

  test "a DNS answer that changes to a private address between the check and the send is refused at the send" do
    webhook = resolving("flip.example" => [ "93.184.216.34" ]) { create_webhook("http://flip.example/hook", allow_private: false) }
    result = resolving("flip.example" => [ "127.0.0.1" ]) { Webhooks::Request.new(webhook.url).post("{}", {}) }
    assert_not result.ok?
    assert_match "private address", result.error
    assert_nil @listener.next_request(timeout: 0.2)
  end

  test "the request goes to the address that was checked, never a new DNS answer" do
    result = resolving("pinned.example" => [ "127.0.0.1" ]) do
      Webhooks::Request.new("http://pinned.example:#{@listener.port}/hook", allow_private: true).post("{}", {})
    end
    assert result.ok?, result.error
    assert_equal "pinned.example:#{@listener.port}", @listener.next_request.headers["host"]
  end

  test "a proxy named in the environment is not used: it would look the host up itself" do
    before = ENV.to_h.slice("http_proxy", "no_proxy")
    ENV["http_proxy"] = "http://127.0.0.1:1"
    ENV.delete("no_proxy")
    result = resolving("pinned.example" => [ "127.0.0.1" ]) do
      Webhooks::Request.new("http://pinned.example:#{@listener.port}/hook", allow_private: true).post("{}", {})
    end
    assert result.ok?, result.error
    assert_equal "/hook", @listener.next_request.path
  ensure
    ENV.delete("http_proxy")
    ENV.update(before)
  end

  test "a redirect is not followed and counts as a failure" do
    @listener.status = 302
    @listener.location = "http://169.254.169.254/latest/meta-data"
    result = Webhooks::Request.new(@listener.url, allow_private: true).post("{}", {})
    assert_not result.ok?
    assert_equal 302, result.status
    assert_match "redirect", result.error
    assert @listener.next_request
    assert_nil @listener.next_request(timeout: 0.2), "nothing followed it"
  end

  test "a URL that does not answer in time is given up on" do
    Webhooks::Request.read_timeout = 1
    @listener.pause = 3
    result = Webhooks::Request.new(@listener.url, allow_private: true).post("{}", {})
    assert_equal "The URL did not answer within 1 seconds.", result.error
    assert_operator result.duration_ms, :<, 2_500
  ensure
    Webhooks::Request.read_timeout = nil
  end

  test "at most 64 KB of an answer is read" do
    @listener.body_bytes = 200.megabytes
    result = Webhooks::Request.new(@listener.url, allow_private: true).post("{}", {})
    assert result.ok?, result.error
    assert_operator @listener.written, :<, 100.megabytes, "the connection was dropped, not read to the end"
  end
end
