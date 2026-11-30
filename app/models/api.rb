# The REST API and the MCP server (M11): plain objects that read and change
# the workspace for an agent through the same objects the web UI uses
# (Access, Rows::Write, Rows::Query, Fields::Shape, Comments::Write,
# Computed::Shown and Computed::Reading). Api::V1 controllers and the MCP
# tools both call them, so every rule lives once.
module Api
  VERSION = 1
end
