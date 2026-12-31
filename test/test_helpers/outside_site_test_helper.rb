# Another site, on a free port of 127.0.0.1, for tests that say nothing on it
# is asked for. It keeps the first line of each request. Every address a test
# gives out has a path, so one for "/" is some other program on the computer
# looking what answers there, and is not kept.
class OutsideSite
  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @asked = Queue.new
    @thread = Thread.new { loop { serve(@server.accept) } }
  end

  def url(path) = "http://127.0.0.1:#{@server.addr[1]}#{path}"

  # The requests kept so far, once.
  def asked = Array.new(@asked.size) { @asked.pop }

  def close
    @thread.kill
    @server.close
  end

  private
    def serve(socket)
      line = socket.gets
      @asked << line unless line&.match?(%r{\AGET / })
    rescue IOError, SystemCallError
      nil
    ensure
      socket.close
    end
end
