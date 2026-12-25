# Generates an OpenAPI 3.1.0 specification for all /api/v1/* routes (v0.2.0:
# GET /api/v1/openapi.json). Derived directly from Rails.application.routes so
# new routes are automatically reflected and verified by OpenapiTest.
class Api::Openapi
  SUMMARIES = {
    "GET /api/v1/pages" => [ "Pages", "List visible pages and tables" ],
    "POST /api/v1/pages" => [ "Pages", "Create a page or table" ],
    "GET /api/v1/pages/{id}" => [ "Pages", "Read a page with its body" ],
    "PATCH /api/v1/pages/{id}" => [ "Pages", "Rename, move, or update a page" ],
    "PUT /api/v1/pages/{id}/body" => [ "Pages", "Replace a page body (Markdown or sanitized HTML)" ],
    "DELETE /api/v1/pages/{id}" => [ "Pages", "Move a page, table, or row to the trash" ],
    "GET /api/v1/pages/{page_id}/comments" => [ "Comments", "List comments on a page or row" ],
    "POST /api/v1/pages/{page_id}/comments" => [ "Comments", "Add a comment to a page or row" ],
    "GET /api/v1/tables/{id}" => [ "Tables", "Read a table with its fields and views" ],
    "POST /api/v1/tables/{table_id}/duplicate" => [ "Tables", "Duplicate a table, with its rows in the background" ],
    "GET /api/v1/tasks/{id}" => [ "Tasks", "Read where a background task has got" ],
    "POST /api/v1/tables/{table_id}/fields" => [ "Fields", "Add a field to a table" ],
    "PATCH /api/v1/fields/{id}" => [ "Fields", "Update a field's name, choices, options, or type" ],
    "DELETE /api/v1/fields/{id}" => [ "Fields", "Delete a field from a table" ],
    "GET /api/v1/tables/{table_id}/rows" => [ "Rows", "List rows of a table (filtered, sorted, paged)" ],
    "POST /api/v1/tables/{table_id}/rows" => [ "Rows", "Create one or more rows in a table" ],
    "POST /api/v1/tables/{table_id}/rows/batch" => [ "Rows", "Batch update, add and trash rows (partial)" ],
    "GET /api/v1/rows/{id}" => [ "Rows", "Read a single row" ],
    "PATCH /api/v1/rows/{id}" => [ "Rows", "Update values on a row" ],
    "DELETE /api/v1/rows/{id}" => [ "Rows", "Move a row to the trash" ],
    "POST /api/v1/tables/{table_id}/views" => [ "Views", "Create a saved view" ],
    "GET /api/v1/views/{id}" => [ "Views", "Read a saved view" ],
    "PATCH /api/v1/views/{id}" => [ "Views", "Update a saved view" ],
    "DELETE /api/v1/views/{id}" => [ "Views", "Delete a saved view" ],
    "GET /api/v1/views/{view_id}/board" => [ "Views", "Read a board view's columns and cards" ],
    "GET /api/v1/views/{view_id}/calendar" => [ "Views", "Read a calendar view's rows in a date range" ],
    "GET /api/v1/views/{view_id}/export" => [ "Views", "Export a view as CSV" ],
    "GET /api/v1/views/{view_id}/rows" => [ "Views", "List a view's rows, with its column totals when asked" ],
    "POST /api/v1/views/{view_id}/form_link" => [ "Views", "Enable a form view's public link" ],
    "DELETE /api/v1/views/{view_id}/form_link" => [ "Views", "Disable a form view's public link" ],
    "POST /api/v1/views/{view_id}/public_link" => [ "Views", "Share a view by a read-only public link" ],
    "DELETE /api/v1/views/{view_id}/public_link" => [ "Views", "Switch off a view's public link" ],
    "GET /api/v1/tables/{table_id}/rules" => [ "Rules", "List rules on a table" ],
    "POST /api/v1/tables/{table_id}/rules" => [ "Rules", "Create a rule on a table" ],
    "GET /api/v1/rules/{id}" => [ "Rules", "Read a rule" ],
    "PATCH /api/v1/rules/{id}" => [ "Rules", "Update a rule" ],
    "DELETE /api/v1/rules/{id}" => [ "Rules", "Delete a rule" ],
    "PATCH /api/v1/rules/{rule_id}/switch" => [ "Rules", "Switch a rule on or off" ],
    "GET /api/v1/members" => [ "Members", "List active workspace members (no emails)" ],
    "GET /api/v1/me" => [ "Members", "The token's member, and the person an agent works for" ],
    "GET /api/v1/webhooks" => [ "Webhooks", "List webhooks" ],
    "POST /api/v1/webhooks" => [ "Webhooks", "Create a webhook" ],
    "GET /api/v1/webhooks/{id}" => [ "Webhooks", "Read a webhook" ],
    "PATCH /api/v1/webhooks/{id}" => [ "Webhooks", "Update a webhook" ],
    "DELETE /api/v1/webhooks/{id}" => [ "Webhooks", "Delete a webhook" ],
    "POST /api/v1/webhooks/{webhook_id}/ping" => [ "Webhooks", "Send a signed ping event to a webhook" ],
    "GET /api/v1/search" => [ "Search", "Search visible pages and rows" ],
    "GET /api/v1/events" => [ "Events", "Poll workspace events after a cursor" ],
    "GET /api/v1/skill.md" => [ "Discovery", "Read dynamic Access-scoped workspace handbook" ],
    "GET /api/v1/openapi.json" => [ "Discovery", "Read OpenAPI 3.1 schema" ]
  }.freeze

  def initialize(base_url: nil)
    @base_url = base_url.presence || "https://datum.example.com"
  end

  def document
    {
      "openapi" => "3.1.0",
      "info" => {
        "title" => "datum API",
        "version" => Datum::VERSION,
        "description" => "REST API v#{Api::VERSION} for datum workspaces. Every action uses the same Access checks and Rows::Write path as the web UI."
      },
      "servers" => [ { "url" => @base_url } ],
      "security" => [ { "bearerAuth" => [] } ],
      "paths" => build_paths,
      "components" => {
        "securitySchemes" => {
          "bearerAuth" => {
            "type" => "http",
            "scheme" => "bearer",
            "bearerFormat" => "datum_<token>"
          }
        },
        "headers" => {
          "RateLimit-Limit" => { "description" => "Maximum requests per minute for this token.", "schema" => { "type" => "integer" } },
          "RateLimit-Remaining" => { "description" => "Remaining requests in the current minute window.", "schema" => { "type" => "integer" } },
          "RateLimit-Reset" => { "description" => "Seconds until the current rate-limit window resets.", "schema" => { "type" => "integer" } }
        },
        "schemas" => {
          "Error" => {
            "type" => "object",
            "required" => %w[error],
            "properties" => {
              "error" => {
                "type" => "object",
                "required" => %w[status code retryable message problems],
                "properties" => {
                  "status" => { "type" => "integer" },
                  "code" => { "type" => "string" },
                  "retryable" => { "type" => "boolean" },
                  "message" => { "type" => "string" },
                  "problems" => {
                    "type" => "array",
                    "items" => {
                      "type" => "object",
                      "required" => %w[message],
                      "properties" => {
                        "message" => { "type" => "string" },
                        "field" => { "type" => "string" },
                        "row" => { "type" => "integer" }
                      }
                    }
                  }
                }
              }
            }
          }
        }
      }
    }
  end

  private
    def build_paths
      paths = {}
      Rails.application.routes.routes.each do |route|
        next unless route.defaults[:controller].to_s.start_with?("api/")

        verb = route.verb.to_s
        next if verb.empty?

        raw_path = route.path.spec.to_s.delete_suffix("(.:format)")
        oa_path = raw_path.gsub(/:(\w+)/, '{\1}')
        method = verb.downcase
        paths[oa_path] ||= {}
        paths[oa_path][method] = build_operation(verb, oa_path)
      end
      paths.sort.to_h
    end

    def build_operation(verb, oa_path)
      tag, summary = SUMMARIES["#{verb} #{oa_path}"] || [ "API", "#{verb} #{oa_path}" ]
      params = oa_path.scan(/\{(\w+)\}/).flatten.map do |name|
        { "name" => name, "in" => "path", "required" => true, "schema" => { "type" => "integer" } }
      end

      content_type =
        case oa_path
        when "/api/v1/skill.md" then "text/markdown"
        when "/api/v1/views/{view_id}/export" then "text/csv"
        else "application/json"
        end

      op = {
        "tags" => [ tag ],
        "summary" => summary,
        "responses" => {
          "200" => {
            "description" => "Success",
            "headers" => {
              "RateLimit-Limit" => { "$ref" => "#/components/headers/RateLimit-Limit" },
              "RateLimit-Remaining" => { "$ref" => "#/components/headers/RateLimit-Remaining" },
              "RateLimit-Reset" => { "$ref" => "#/components/headers/RateLimit-Reset" }
            },
            "content" => { content_type => { "schema" => content_type == "application/json" ? { "type" => "object" } : { "type" => "string" } } }
          },
          "401" => { "description" => "Unauthorized", "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/Error" } } } },
          "404" => { "description" => "Not found or no access", "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/Error" } } } },
          "422" => { "description" => "Validation error", "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/Error" } } } },
          "429" => { "description" => "Rate limit exceeded", "content" => { "application/json" => { "schema" => { "$ref" => "#/components/schemas/Error" } } } }
        }
      }
      op["parameters"] = params if params.any?
      if %w[POST PATCH PUT].include?(verb) && !oa_path.end_with?("/ping", "/form_link")
        op["requestBody"] = {
          "required" => true,
          "content" => { "application/json" => { "schema" => { "type" => "object" } } }
        }
      end
      op
    end
end
