require "test_helper"

# The small servers other tests listen with: another program on the computer
# that asks for "/" on every open port does not count, and what a test waits
# for does.
class TestServersTest < ActiveSupport::TestCase
  test "a webhook listener passes over a stranger and keeps what was sent to it" do
    listener = WebhookListener.new
    assert_equal "404", Net::HTTP.get_response(URI(listener.url("/hook").sub("/hook", "/"))).code
    Net::HTTP.post(URI(listener.url), "one")
    Net::HTTP.get_response(URI(listener.url("/other")))
    assert_equal [ [ "POST", "/hook", "one" ], [ "GET", "/other", "" ] ], Array.new(2) { listener.next_request.then { [ it.verb, it.path, it.body ] } }
    assert_nil listener.next_request(timeout: 0.1)
  ensure
    listener&.close
  end

  test "another site passes over a stranger and keeps every other request" do
    site = OutsideSite.new
    [ "/", "/roof.png", "/?a" ].each { |path| assert_raises(EOFError) { Net::HTTP.get_response(URI(site.url(path))) } }
    assert_equal [ "GET /roof.png HTTP/1.1\r\n", "GET /?a HTTP/1.1\r\n" ], site.asked.uniq
    assert_empty site.asked
  ensure
    site&.close
  end
end
