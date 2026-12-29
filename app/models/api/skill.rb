# Dynamic, Access-scoped workspace handbook for AI agents (v0.2.0:
# GET /api/v1/skill.md and MCP resource datum://workspace/skill).
# Only includes pages, tables, fields and views this agent may view, and
# redacts hidden-table fields via Api::Json / Computed::Shown.
class Api::Skill < Api::Base
  # Its address is DATUM_URL, else base_url: the one this request came to.
  def initialize(member, base_url: nil)
    super(member)
    @base_url = Datum::Deployment.new.base_url || base_url.presence || "https://datum.example.com"
  end

  def render
    tables = access.visible.where(kind: "table").includes(:fields, :views).order(:parent_id, :position, :id).to_a
    pages = access.visible.where(kind: "page").order(:parent_id, :position, :id).limit(50).to_a
    lines = []
    lines << "# datum Workspace Handbook"
    lines << ""
    lines << "- **Agent:** #{member.name} (`#{member.role}`)"
    lines << "- **Works for:** #{member.owner.name} (member `#{member.owner.id}`); \"me\" in a person filter means them" if member.agent? && member.owner
    lines << "- **Base URL:** `#{@base_url}`"
    lines << "- **API Version:** `v#{Api::VERSION}` (Rate limit: #{Datum.api_rate_limit} req/min; see `RateLimit-*` headers)"
    lines << "- **MCP Endpoint:** `#{@base_url}/mcp` (#{Mcp::Tools::LIST.size} tools, resources, prompts)"
    lines << "- **OpenAPI 3.1:** `#{@base_url}/api/v1/openapi.json`"
    lines << "- **Pull Events:** `#{@base_url}/api/v1/events?after=0`"
    lines << ""
    lines << "## Visible Tables (#{tables.size})"
    lines << ""
    if tables.empty?
      lines << "_No tables are currently visible to this agent._"
      lines << ""
    else
      tables.each { |table| append_table(lines, table) }
    end

    if pages.any?
      lines << "## Visible Pages (up to 50)"
      lines << ""
      pages.each { |page| lines << "- `#{page.id}` — #{page.title.presence || "Untitled"}" }
      lines << ""
    end

    append_examples(lines, tables.first)
    lines.join("\n")
  end

  private
    def append_table(lines, table)
      lines << "### #{table.title.presence || "Untitled"} (Table `#{table.id}`)"
      lines << ""
      lines << "| Key | Name | Type | Options / Choices | Filter Operators | Sortable |"
      lines << "|---|---|---|---|---|---|"
      table.fields.sort_by(&:position).each do |field|
        info = json.field(field)
        opts = format_options(info)
        ops = Array(info["operators"]).join(", ")
        lines << "| `#{info["key"]}` | #{escape_cell(info["name"])} | `#{info["type"]}` | #{escape_cell(opts)} | #{ops.presence || "—"} | #{info["sortable"] ? "yes" : "no"} |"
      end
      lines << ""
      if table.views.any?
        lines << "**Views:** " + table.views.sort_by(&:position).map { "`#{it.id}` #{it.name} (#{it.layout})" }.join(", ")
        lines << ""
      end
    end

    def format_options(info)
      opts = info["options"] || {}
      if opts["choices"].is_a?(Array) && opts["choices"].any?
        "choices: " + opts["choices"].map { it["name"] }.join(", ")
      elsif opts["formula"].present?
        "formula: `#{opts["formula"]}`"
      elsif opts["function"].present?
        "rollup: #{opts["function"]}"
      elsif opts["table"].present?
        "links table #{opts["table"]}"
      else
        "—"
      end
    end

    def append_examples(lines, sample_table)
      table_id = sample_table ? sample_table.id : "<TABLE_ID>"
      lines << "## Quick Examples"
      lines << ""
      lines << "### List rows (curl)"
      lines << "```sh"
      lines << %(curl -s "#{@base_url}/api/v1/tables/#{table_id}/rows?limit=20" -H "Authorization: Bearer $TOKEN")
      lines << "```"
      lines << ""
      lines << "### Follow a background task (curl)"
      lines << "An answer with `task` started work that is not finished yet. Read it by its id every 2 to 5 seconds until `state` is `done` or `stopped`; `message` says what a finished copy could not take, or how far a stopped task got. MCP: `read_task`."
      lines << "```sh"
      lines << %(curl -s "#{@base_url}/api/v1/tasks/<TASK_ID>" -H "Authorization: Bearer $TOKEN")
      lines << "```"
      lines << ""
      lines << "### Poll events (curl)"
      lines << "Keep `next_after` and `generation` from each answer and send them back as `after` and `generation`. `started_over: true` means the workspace was restored from a backup and the feed starts from the beginning: read again the tables you keep a copy of. MCP: `list_events`."
      lines << "```sh"
      lines << %(curl -s "#{@base_url}/api/v1/events?after=0&limit=50" -H "Authorization: Bearer $TOKEN")
      lines << "```"
      lines << ""
      lines << "### CLI"
      lines << "```sh"
      lines << %(bin/datum rows list #{table_id} --url "#{@base_url}" --token "$TOKEN")
      lines << "```"
      lines << ""
    end

    def escape_cell(text)
      text.to_s.gsub("|", "\\|").gsub("\n", " ")
    end
end
