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

    def initialize(app)
      @app = app
    end

    def call(env)
      @app.call(env)
    rescue ActionController::BadRequest, ActionDispatch::Http::Parameters::ParseError,
           Rack::QueryParser::InvalidParameterError, Rack::QueryParser::ParameterTypeError, Rack::QueryParser::ParamsTooDeepError
      path = env["PATH_INFO"].to_s
      raise unless path.match?(API) || path.match?(MCP)

      path.match?(MCP) ? answer({ "jsonrpc" => "2.0", "id" => nil, "error" => { "code" => -32_700, "message" => MESSAGE } }) :
        answer({ "error" => { "status" => 400, "message" => MESSAGE, "problems" => [ { "message" => MESSAGE } ] } }, version: true)
    end

    private
      def answer(body, version: false)
        headers = { "content-type" => "application/json; charset=utf-8" }
        headers["datum-api-version"] = "1" if version
        [ 400, headers, [ JSON.generate(body) ] ]
      end
  end
end
