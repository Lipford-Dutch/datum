# One JSON-RPC message to the MCP server, answered for one agent. Requests
# get a result or an error; notifications (no id) get nothing. A tool's
# refusal comes back as a tool result with isError: true and the API's
# sentence, so the model can read it and correct itself.
class Mcp::Server
  PROTOCOL_VERSIONS = %w[2025-06-18 2025-03-26 2024-11-05].freeze
  INSTRUCTIONS = "datum is a workspace of pages and tables. Use list_pages to find a table, read_table to learn its fields, then list_rows, read_row, create_row and update_row. Fields are named by key or name.".freeze

  PARSE_ERROR = -32_700
  INVALID_REQUEST = -32_600
  METHOD_NOT_FOUND = -32_601
  INVALID_PARAMS = -32_602

  def initialize(member)
    @member = member
  end

  # The answer to message (a parsed JSON value), or nil for a notification.
  def handle(message)
    return error(nil, INVALID_REQUEST, "A message is one JSON-RPC 2.0 object.") unless message.is_a?(Hash) && message["jsonrpc"] == "2.0" && message["method"].is_a?(String)

    id = message["id"]
    return nil unless message.key?("id") # a notification, such as notifications/initialized
    return error(nil, INVALID_REQUEST, "An id is a string or a number.") unless id.is_a?(String) || id.is_a?(Integer)

    params = message["params"] || {}
    return error(id, INVALID_PARAMS, "params must be an object.") unless params.is_a?(Hash)

    case message["method"]
    when "initialize" then result(id, initialize_result(params))
    when "ping" then result(id, {})
    when "tools/list" then result(id, { "tools" => Mcp::Tools.listing })
    when "tools/call" then call_tool(id, params)
    else error(id, METHOD_NOT_FOUND, "datum has no method #{message["method"].truncate(60).inspect}.")
    end
  end

  private
    def initialize_result(params)
      asked = params["protocolVersion"]
      {
        "protocolVersion" => PROTOCOL_VERSIONS.include?(asked) ? asked : PROTOCOL_VERSIONS.first,
        "capabilities" => { "tools" => { "listChanged" => false } },
        "serverInfo" => { "name" => "datum", "version" => Datum::VERSION },
        "instructions" => INSTRUCTIONS
      }
    end

    def call_tool(id, params)
      tool = Mcp::Tools::BY_NAME[params["name"]]
      return error(id, INVALID_PARAMS, "datum has no tool #{params["name"].to_s.truncate(60).inspect}.") unless tool

      args = params["arguments"] || {}
      return error(id, INVALID_PARAMS, "arguments must be an object.") unless args.is_a?(Hash)

      result(id, tool_result(tool, args))
    end

    def tool_result(tool, args)
      unknown = args.keys - tool.properties.keys
      raise Api::Error.invalid(unknown.map { "#{it.truncate(40)} is not an argument of #{tool.name}. It takes: #{tool.properties.keys.join(", ")}." }) if unknown.any?

      missing = tool.required - args.keys
      raise Api::Error.invalid(missing.map { "#{it} is needed." }) if missing.any?

      answer = tool.call.call(@member, args)
      { "content" => [ { "type" => "text", "text" => JSON.generate(answer) } ], "structuredContent" => answer, "isError" => false }
    rescue Api::Error => refusal
      { "content" => [ { "type" => "text", "text" => refusal.message } ], "structuredContent" => refusal.as_json, "isError" => true }
    rescue Access::Denied, ActiveRecord::RecordNotFound
      refusal = Api::Error.not_found
      { "content" => [ { "type" => "text", "text" => refusal.message } ], "structuredContent" => refusal.as_json, "isError" => true }
    end

    def result(id, value) = { "jsonrpc" => "2.0", "id" => id, "result" => value }

    def error(id, code, message) = { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
end
