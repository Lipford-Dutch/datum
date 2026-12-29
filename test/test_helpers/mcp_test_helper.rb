module McpTestHelper
  private
    def rpc(method, params = nil, token: @token)
      api(:post, "/mcp", token: token, params: { jsonrpc: "2.0", id: 1, method: method, params: params }.compact)
    end

    def mcp_request(name, arguments, token: @token)
      rpc("tools/call", { name: name, arguments: arguments }, token: token)
    end

    def mcp_call(name, arguments, token: @token) = mcp_request(name, arguments, token: token)["result"]

    def call(name, arguments = {}) = mcp_call(name, arguments)
end
