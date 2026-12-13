# Public, zero-PII discovery endpoints (v0.2.0): GET /llms.txt and
# GET /.well-known/datum.json. Toggleable via DATUM_DISCOVERY=0.
# Never reads workspace pages, tables, rows or members.
class DiscoveryController < ActionController::Base
  skip_forgery_protection
  before_action :ensure_enabled

  def llms_txt
    base = request.base_url
    render plain: <<~TEXT, content_type: "text/plain; charset=utf-8"
      # datum

      > Self-hosted relational workspace with typed tables, linked records, views, formulas, REST API, and MCP server.

      Version: #{Datum::VERSION}
      API Version: v#{Api::VERSION}

      ## Authentication

      All API and MCP endpoints require an agent bearer token:
      `Authorization: Bearer datum_...`

      ## Endpoints

      - Discovery metadata: #{base}/.well-known/datum.json
      - Authenticated workspace handbook (Access-scoped): #{base}/api/v1/skill.md
      - Authenticated OpenAPI 3.1 schema: #{base}/api/v1/openapi.json
      - REST API base: #{base}/api/v1
      - MCP server (Streamable HTTP JSON-RPC): #{base}/mcp
      - Pull event feed: #{base}/api/v1/events?after=0

      ## Connecting an Agent

      1. Create an agent and API token in datum (Account -> Agents, or `bin/datum agent add`).
      2. Fetch `#{base}/api/v1/skill.md` with your bearer token to discover visible tables, field keys, choices, operators, and views.
      3. Use the MCP endpoint (`#{base}/mcp`) for interactive tools, resources, and prompts, or the REST API / `bin/datum` CLI for scripting.
    TEXT
  end

  def well_known
    base = request.base_url
    render json: {
      service: "datum",
      version: Datum::VERSION,
      api_version: Api::VERSION,
      auth: {
        type: "bearer",
        header: "Authorization",
        prefix: "Bearer "
      },
      endpoints: {
        api: "#{base}/api/v1",
        mcp: "#{base}/mcp",
        skill: "#{base}/api/v1/skill.md",
        openapi: "#{base}/api/v1/openapi.json",
        events: "#{base}/api/v1/events",
        llms_txt: "#{base}/llms.txt"
      },
      mcp: {
        transport: "streamable-http",
        protocol_versions: Mcp::Server::PROTOCOL_VERSIONS,
        capabilities: %w[tools resources prompts]
      }
    }
  end

  private
    def ensure_enabled
      head :not_found unless Datum::Discovery.enabled?
    end
end
