# The REST API, version 1 (/api/v1): JSON in and out, signed in by an
# agent's token (TokenAuthentication). Controllers here only read the
# request and render; every rule is in the Api objects they call, which the
# MCP server calls too.
#
# Every answer carries the version (the path, and Datum-Api-Version). Every
# refusal is { "error": { status, message, problems } }: 400 for a body that
# is not JSON, 401 without a working token, 404 for anything the agent may
# not see (never 403), 409 for a conflict, 422 for input of the wrong shape
# or a value refused, 429 past the rate limit, 503 when the workspace is busy.
class Api::V1::BaseController < ActionController::API
  include TokenAuthentication
  include Idempotent

  wrap_parameters false # the body is read as JSON here, exactly as sent (body)

  before_action :refuse_bad_input, prepend: true
  after_action { response.headers["Datum-Api-Version"] = Api::VERSION.to_s }

  # M15: a full disk: reads go on, a change answers 507 with DiskFull's
  # sentence. Declared first, so the handlers below are asked before it.
  rescue_from ActiveRecord::StatementInvalid, SQLite3::Exception do |error|
    raise error unless DiskFull.error?(error)

    DiskFull.seen!
    render_error(Api::Error.new(507, DiskFull::SENTENCE))
  end
  rescue_from Api::Error, with: :render_error
  rescue_from(Access::Denied, ActiveRecord::RecordNotFound) { render_error(Api::Error.not_found) }
  rescue_from ActiveRecord::StatementTimeout do
    response.headers["Retry-After"] = "1"
    render_error(Api::Error.new(503, BusyWorkspace::SENTENCE))
  end

  private
    def render_error(error)
      response.headers["Datum-Api-Version"] = Api::VERSION.to_s
      render json: error.as_json, status: error.status
    end

    def render_token_refusal(message, status) = render_error(Api::Error.new(status, message))

    # The request's input: the JSON body for a write, the query string for a read.
    def body
      @body ||= Api::Input.new(@parsed_body || {})
    end

    def query = Api::Input.new(request.query_parameters)

    def render_data(data, status: :ok) = render(json: data, status: status)

    # 400 before anything else for a body that is not a JSON object, or a
    # null byte anywhere in the request (SQLite refuses them), as the web does.
    def refuse_bad_input
      raw = request.raw_post.to_s
      if raw.strip.present?
        @parsed_body = JSON.parse(raw)
        return render_error(Api::Error.invalid([ "The body must be a JSON object." ])) unless @parsed_body.is_a?(Hash)
      elsif request.post? && body_required?
        return render_error(Api::Error.invalid([ "The body must be a JSON object." ]))
      end
      render_error(Api::Error.invalid([ "The request holds a null character, which datum does not take." ], status: 400)) if null_byte?(request.query_parameters) || null_byte?(@parsed_body) || request.path.include?("\0")
    rescue JSON::ParserError
      render_error(Api::Error.invalid([ "The body is not valid JSON." ], status: 400))
    end

    def body_required? = true

    def null_byte?(value)
      case value
      when Hash then value.any? { |key, inner| null_byte?(key) || null_byte?(inner) }
      when Array then value.any? { null_byte?(it) }
      when String then value.include?("\0")
      else false
      end
    end
end
