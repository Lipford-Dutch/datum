# Refuses a request to send a public form (POST /public/form) whose body is
# over the form's limit before Rails reads or parses it, so a large upload
# is never written to a temporary file or parsed as parameters. A body with
# a Content-Length over the limit is answered at once; one without (sent in
# chunks) is read here, up to the limit and no further, and refused once it
# goes past. Only this path is checked; every other request passes through.
module Datum
  class PublicFormLimit
    # As the router reads it: repeated slashes as one, and any format.
    PATH = %r{\A/public/form(?:\.[^/]+)?/?\z}
    MESSAGE = "This form is too large to send. Shorten what you wrote, or send fewer or smaller files.\n".freeze
    CHUNK = 64.kilobytes

    def initialize(app)
      @app = app
    end

    def call(env)
      return @app.call(env) unless env["REQUEST_METHOD"] == "POST" && env["PATH_INFO"].to_s.squeeze("/").match?(PATH)

      limit = limit_for(env)
      length = env["CONTENT_LENGTH"].presence
      return too_large if length && length.to_i > limit
      return @app.call(env) if length

      buffered = read_at_most(env["rack.input"], limit) or return too_large
      begin
        @app.call(env.merge("rack.input" => buffered, "CONTENT_LENGTH" => buffered.size.to_s))
      ensure
        buffered.close! if buffered.respond_to?(:close!) # the app has read it; the file goes now, not at GC
      end
    end

    private
      # The form's own limit, read from its token (the smallest when the
      # token opens nothing: the app answers 404 then).
      def limit_for(env)
        token = Rack::Utils.parse_query(env["QUERY_STRING"].to_s)["token"]
        Forms::Submission.request_limit(View.find_form(token.is_a?(String) ? token : nil))
      end

      def read_at_most(input, limit)
        return StringIO.new("".b) unless input

        buffer = Tempfile.new("public-form", binmode: true)
        while (chunk = input.read(CHUNK))
          buffer.write(chunk)
          return discard(buffer) if buffer.size > limit
        end
        buffer.rewind
        buffer
      rescue StandardError
        discard(buffer)
        raise
      end

      def discard(buffer)
        buffer&.close!
        nil
      end

      def too_large
        [ 413, { "content-type" => "text/plain; charset=utf-8", "x-robots-tag" => "noindex, nofollow" }, [ MESSAGE ] ]
      end
  end
end
