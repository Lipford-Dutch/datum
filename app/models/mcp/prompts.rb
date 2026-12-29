# MCP Prompts (v0.2.0): reusable workflow templates for agents:
#   explore_workspace, query_table, build_formula.
module Mcp::Prompts
  LIST = [
    {
      "name" => "explore_workspace",
      "description" => "Inspect the workspace's visible tables, pages, and recent events to understand its structure.",
      "arguments" => []
    },
    {
      "name" => "query_table",
      "description" => "Read a table's schema and build an accurate filtered/sorted query for a goal.",
      "arguments" => [
        { "name" => "table_id", "description" => "The table's numeric id.", "required" => true },
        { "name" => "goal", "description" => "What you want to find or summarize.", "required" => false }
      ]
    },
    {
      "name" => "build_formula",
      "description" => "Design and test a datum formula field on a table using preview_formula before saving.",
      "arguments" => [
        { "name" => "table_id", "description" => "The table's numeric id.", "required" => true },
        { "name" => "description", "description" => "What the formula should calculate.", "required" => false }
      ]
    }
  ].freeze

  BY_NAME = LIST.index_by { it["name"] }.freeze

  def self.list = LIST

  def self.get(member, name, args = {}, base_url: nil)
    prompt = BY_NAME[name]
    raise Api::Error.invalid([ "datum has no prompt #{name.to_s.truncate(60).inspect}." ]) unless prompt

    args = args.is_a?(Hash) ? args.stringify_keys : {}
    text =
      case name
      when "explore_workspace"
        skill = Api::Skill.new(member, base_url: base_url).render
        "Explore this datum workspace and summarize its structure, tables, and key views.\n\n#{skill}"
      when "query_table"
        table_id = args["table_id"].presence || raise(Api::Error.invalid([ "table_id is needed." ]))
        schema = Api::Tables.new(member).read(table_id)
        goal = args["goal"].presence || "Answer the user's question using the table's rows."
        "Use `list_rows` on table #{table_id} with valid field keys/names and operators from this schema.\nGoal: #{goal}\n\nSchema:\n```json\n#{JSON.generate(schema)}\n```"
      when "build_formula"
        table_id = args["table_id"].presence || raise(Api::Error.invalid([ "table_id is needed." ]))
        schema = Api::Tables.new(member).read(table_id)
        desc = args["description"].presence || "Build the requested formula."
        functions = Formula.functions.join(", ")
        "Build a datum formula for table #{table_id}. Reference fields with `{Field Name}` and test with `preview_formula` before adding or updating the field.\nRequirement: #{desc}\nAvailable functions: #{functions}\n\nSchema:\n```json\n#{JSON.generate(schema)}\n```"
      end

    {
      "description" => prompt["description"],
      "messages" => [
        { "role" => "user", "content" => { "type" => "text", "text" => text } }
      ]
    }
  end
end
