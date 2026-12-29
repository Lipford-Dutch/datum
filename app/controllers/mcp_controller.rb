# The MCP endpoint (Mcp::Server): POST /mcp with one JSON-RPC message,
# answered as application/json; a notification gets 202 and no body. GET
# (an event stream) and DELETE (ending a session) answer 405: this server
# keeps no session and sends nothing unasked. The same tokens and rate limit
# as the API; a request from a web page of another site (an Origin header
# that is not this one) is refused, as the protocol asks.
class McpController < ActionController::API
  include TokenAuthentication

  wrap_parameters false
  before_action :refuse_foreign_origin, prepend: true
  skip_before_action :authenticate_token, unless: -> { request.post? }

  rescue_from ActiveRecord::StatementTimeout do
    response.headers["Retry-After"] = "1"
    render json: rpc_error(nil, -32_000, BusyWorkspace::SENTENCE), status: :service_unavailable
  end

  def handle
    return head(:method_not_allowed, allow: "POST") unless request.post?

    message = JSON.parse(request.raw_post.to_s)
    return render(json: rpc_error(nil, -32_600, "Send one JSON-RPC message, not a batch."), status: :bad_request) if message.is_a?(Array)
    return render(json: rpc_error(nil, -32_600, "The message holds a null character, which datum does not take."), status: :bad_request) if request.raw_post.include?("\\u0000")

    answer = Mcp::Server.new(current_agent, base_url: request.base_url).handle(message)
    answer ? render(json: answer) : head(:accepted)
  rescue JSON::ParserError
    render json: rpc_error(nil, -32_700, "The body is not valid JSON."), status: :bad_request
  end

  private
    def render_token_refusal(message, status)
      render json: rpc_error(nil, -32_001, message), status: status
    end

    def rpc_error(id, code, message) = { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }

    def refuse_foreign_origin
      origin = request.headers["Origin"]
      return if origin.blank? || origin == request.base_url

      render json: rpc_error(nil, -32_002, "Requests from other sites are refused."), status: :forbidden
    end
end
