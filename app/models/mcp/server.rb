# One JSON-RPC message to the MCP server, answered for one agent. Requests
# get a result or an error; notifications (no id) get nothing. A tool's
# refusal comes back as a tool result with isError: true and the API's
# sentence, so the model can read it and correct itself.
class Mcp::Server
  PROTOCOL_VERSIONS = %w[2025-06-18 2025-03-26 2024-11-05].freeze
  INSTRUCTIONS = "datum is a workspace of pages and tables. Read resource datum://workspace/skill or call list_pages to find tables, read_table to learn fields and operators, then use row, page body, view, rule, comment, and event tools. Fields are named by key or name.".freeze

  PARSE_ERROR = -32_700
  INVALID_REQUEST = -32_600
  METHOD_NOT_FOUND = -32_601
  INVALID_PARAMS = -32_602
  RESOURCE_NOT_FOUND = -32_002

  # base_url: the address the request came to, for the workspace handbook.
  def initialize(member, base_url: nil)
    @member = member
    @base_url = base_url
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
    when "resources/list" then result(id, { "resources" => Mcp::Resources.list })
    when "resources/templates/list" then result(id, { "resourceTemplates" => Mcp::Resources.templates })
    when "resources/read" then read_resource(id, params)
    when "prompts/list" then result(id, { "prompts" => Mcp::Prompts.list })
    when "prompts/get" then get_prompt(id, params)
    else error(id, METHOD_NOT_FOUND, "datum has no method #{message["method"].truncate(60).inspect}.")
    end
  end

  private
    def initialize_result(params)
      asked = params["protocolVersion"]
      {
        "protocolVersion" => PROTOCOL_VERSIONS.include?(asked) ? asked : PROTOCOL_VERSIONS.first,
        "capabilities" => {
          "tools" => { "listChanged" => false },
          "resources" => { "subscribe" => false, "listChanged" => false },
          "prompts" => { "listChanged" => false }
        },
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

    def read_resource(id, params)
      uri = params["uri"]
      return error(id, INVALID_PARAMS, "uri is needed.") unless uri.is_a?(String) && uri.present?

      result(id, Mcp::Resources.read(@member, uri, base_url: @base_url))
    rescue Api::Error => refusal
      code = refusal.status == 404 ? RESOURCE_NOT_FOUND : INVALID_PARAMS
      error(id, code, refusal.message)
    rescue Access::Denied, ActiveRecord::RecordNotFound
      error(id, RESOURCE_NOT_FOUND, Api::Error::NOT_FOUND)
    end

    def get_prompt(id, params)
      name = params["name"]
      return error(id, INVALID_PARAMS, "name is needed.") unless name.is_a?(String) && name.present?

      args = params["arguments"] || {}
      return error(id, INVALID_PARAMS, "arguments must be an object.") unless args.is_a?(Hash)

      result(id, Mcp::Prompts.get(@member, name, args, base_url: @base_url))
    rescue Api::Error => refusal
      error(id, INVALID_PARAMS, refusal.message)
    rescue Access::Denied, ActiveRecord::RecordNotFound
      error(id, INVALID_PARAMS, Api::Error::NOT_FOUND)
    end

    def result(id, value) = { "jsonrpc" => "2.0", "id" => id, "result" => value }

    def error(id, code, message) = { "jsonrpc" => "2.0", "id" => id, "error" => { "code" => code, "message" => message } }
end
