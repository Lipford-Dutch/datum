# A small HTTP server on a free port of 127.0.0.1 for webhook tests (M11):
# it keeps each request it receives and answers as told (a status, a
# redirect, a pause, or a long body). One for a path the test did not give out
# is some other program on the computer looking what answers there: it gets a
# 404 and is not kept.
class WebhookListener
  Received = Data.define(:verb, :path, :headers, :body)

  attr_reader :port, :written
  attr_accessor :status, :location, :pause, :body_bytes, :trickle

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @received = Queue.new
    @paths = Set["/hook"]
    @status = 200
    @written = 0
    @thread = Thread.new { loop { serve(@server.accept) } }
  end

  def url(path = "/hook")
    @paths << path
    "http://127.0.0.1:#{port}#{path}"
  end

  # The next request received, waiting up to timeout seconds.
  def next_request(timeout: 5) = @received.pop(timeout: timeout)

  def close
    @thread.kill
    @server.close
  end

  private
    # The status, then one header line a second for trickle seconds.
    def trickle_answer(socket)
      socket.write("HTTP/1.1 200 OK\r\n")
      trickle.times { |i| sleep 1 && socket.write("X-Slow-#{i}: yes\r\n") }
      socket.write("Content-Length: 2\r\n\r\nok")
    end

    def serve(socket)
      line = socket.gets.to_s
      headers = {}
      while (header = socket.gets) && header != "\r\n"
        name, value = header.split(":", 2)
        headers[name.downcase] = value.strip
      end
      body = socket.read(headers["content-length"].to_i)
      method, path = line.split(" ")
      return socket.write("HTTP/1.1 404 X\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") unless @paths.include?(path)

      @received << Received.new(verb: method, path: path, headers: headers, body: body)
      sleep pause if pause
      answer(socket)
    rescue IOError, SystemCallError
      nil
    ensure
      socket.close unless socket.closed?
    end

    def answer(socket)
      return trickle_answer(socket) if trickle

      extra = location ? "Location: #{location}\r\n" : ""
      length = body_bytes || 2
      socket.write("HTTP/1.1 #{status} X\r\n#{extra}Content-Length: #{length}\r\nConnection: close\r\n\r\n")
      return socket.write("ok") unless body_bytes

      chunk = "x" * 65_536
      @written = 0
      while @written < body_bytes
        socket.write(chunk)
        @written += chunk.bytesize
      end
    end
end

module WebhookTestHelper
  # A webhook made by owner, allowed to reach this machine (the listener).
  # owner: whose webhook it is (whose access its deliveries read with). Only
  # an owner may allow private addresses (#54), so an owner makes it and it
  # is then handed to them.
  def create_webhook(url, table_ids: nil, events: Webhook::EVENTS, allow_private: true, signing_format: "datum", owner: members(:owner))
    Webhook.create!(created_by: members(:owner), url: url, table_ids: table_ids, events: events, allow_private: allow_private, signing_format: signing_format)
      .tap { it.update_column(:created_by_id, owner.id) }
  end

  # Resolves host names as given ({ host => [addresses] }) for the block.
  def resolving(map)
    previous = Webhooks::Address.resolver
    with_resolver(->(host) { map.fetch(host) { previous.call(host) } }) { yield }
  end

  def with_resolver(resolver)
    previous = Webhooks::Address.resolver
    Webhooks::Address.resolver = resolver
    yield
  ensure
    Webhooks::Address.resolver = previous
  end
end

ActiveSupport.on_load(:active_support_test_case) { include WebhookTestHelper }
