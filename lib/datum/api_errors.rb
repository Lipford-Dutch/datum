# M11: a request to the API or MCP that Rails refuses before any controller
# runs (bad encoding, parameters it cannot parse) is answered in the API's
# own shape: the JSON error under /api, JSON-RPC under /mcp, never Rails'
# HTML page. It sits just above the router, so it sees what the router and
# the controllers raise while reading parameters; every other path passes on.
module Datum
  class ApiErrors
    API = %r{\A/api(?:/|\z)}
    MCP = %r{\A/mcp(?:/|\.|\z)}
    MESSAGE = "The request could not be read: its parameters or body are not valid UTF-8 text, or are not shaped as datum reads them.".freeze
    NOT_FOUND = "There is no such API endpoint.".freeze

    def initialize(app)
      @app = app
    end

    def call(env)
      status, headers, body = @app.call(env)
      if status == 404 && headers["x-cascade"] == "pass" && env["PATH_INFO"].to_s.match?(API)
        body.close if body.respond_to?(:close)
        return api_error(404, NOT_FOUND)
      end
      [ status, headers, body ]
    rescue ActionController::RoutingError
      raise unless env["PATH_INFO"].to_s.match?(API)

      api_error(404, NOT_FOUND)
    rescue ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError,
           Rack::QueryParser::InvalidParameterError, Rack::QueryParser::ParameterTypeError, Rack::QueryParser::ParamsTooDeepError
      path = env["PATH_INFO"].to_s
      raise unless path.match?(API) || path.match?(MCP)

      path.match?(MCP) ? answer(400, { "jsonrpc" => "2.0", "id" => nil, "error" => { "code" => -32_700, "message" => MESSAGE } }) :
        api_error(400, MESSAGE)
    end

    private
      def api_error(status, message)
        answer(status, { "error" => { "status" => status, "message" => message, "problems" => [ { "message" => message } ] } }, version: true)
      end

      def answer(status, body, version: false)
        headers = { "content-type" => "application/json; charset=utf-8" }
        headers["datum-api-version"] = "1" if version
        [ status, headers, [ JSON.generate(body) ] ]
      end
  end
end
