require "net/http"

# One POST to a webhook's URL (M11), made safely: the address is checked
# (Webhooks::Address) and the connection pinned to it; redirects are not
# followed; the whole request (connecting, sending, the answer's headers
# and as much of its body as is read) has one deadline, so a receiver that
# trickles its answer is cut off and the try is a failure; and at most
# MAXIMUM_READ bytes of the answer are read. Answers a Result; never raises
# for the network.
class Webhooks::Request
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 5
  MAXIMUM_READ = 64.kilobytes

  # Raised to stop reading an answer past MAXIMUM_READ; the connection is then closed.
  class ReadEnough < StandardError; end

  Result = Data.define(:status, :error, :duration_ms) do
    def ok? = error.nil? && status.to_i.between?(200, 299)
  end

  class << self
    # Seconds the whole request may take (tests shorten it).
    attr_writer :read_timeout
    def read_timeout = @read_timeout || READ_TIMEOUT
  end

  def initialize(url, allow_private: false)
    @url = url
    @allow_private = allow_private
  end

  def post(body, headers)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status, error = send_it(body, headers)
    Result.new(status: status, error: error, duration_ms: ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round)
  end

  private
    def send_it(body, headers)
      uri, address = Webhooks::Address.check(@url, allow_private: @allow_private)
      http = Net::HTTP.new(uri.hostname, uri.port, nil) # nil: never a proxy from http_proxy, which would look the host up itself
      http.ipaddr = address # connect to the address that was checked, never a new DNS answer
      http.use_ssl = uri.scheme == "https"
      http.open_timeout = OPEN_TIMEOUT
      http.read_timeout = self.class.read_timeout
      http.write_timeout = self.class.read_timeout
      http.ssl_timeout = OPEN_TIMEOUT
      request = Net::HTTP::Post.new(uri.request_uri.presence || "/", headers.merge("Content-Type" => "application/json", "User-Agent" => "datum-webhooks/#{Datum::VERSION}"))
      request.body = body
      status = Timeout.timeout(self.class.read_timeout) { http.start { read(http, request) } }
      return [ status, "The URL answered with a redirect (#{status}), which datum does not follow." ] if status.between?(300, 399)
      return [ status, "The URL answered #{status}." ] unless status.between?(200, 299)

      [ status, nil ]
    rescue Webhooks::Address::Refused => refused
      [ nil, refused.message ]
    rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, Timeout::Error
      [ nil, "The URL did not answer within #{self.class.read_timeout} seconds." ]
    rescue OpenSSL::SSL::SSLError => error
      [ nil, "The secure connection failed: #{error.message.truncate(120)}" ]
    rescue SystemCallError, IOError, SocketError, Net::HTTPBadResponse, Net::ProtocolError => error
      [ nil, "The URL could not be reached: #{error.message.truncate(120)}" ]
    end

    # The status, having read at most MAXIMUM_READ bytes of the answer
    # (past that, the connection is dropped rather than read on).
    def read(http, request)
      status = nil
      http.request(request) do |response|
        status = response.code.to_i
        read = 0
        response.read_body do |chunk|
          read += chunk.bytesize
          raise ReadEnough if read > MAXIMUM_READ
        end
      end
      status
    rescue ReadEnough
      status
    end
end
