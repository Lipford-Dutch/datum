# The MCP server's reference in Markdown (#98): every tool, resource,
# resource template and prompt, written from Mcp::Tools, Mcp::Resources
# and Mcp::Prompts, so the docs list exactly what the server has. bin/rails
# docs:mcp writes it into each file in FILES between the markers, and
# McpReferenceTest fails when a file's copy differs.
module Mcp::Reference
  FILES = %w[docs/API.md docs/agents/mcp.md].freeze
  BEGIN_MARK = "<!-- mcp-reference: written by bin/rails docs:mcp from Mcp::Tools, Mcp::Resources and Mcp::Prompts; do not edit by hand -->".freeze
  END_MARK = "<!-- /mcp-reference -->".freeze
  BLOCK = /#{Regexp.escape(BEGIN_MARK)}\n.*?#{Regexp.escape(END_MARK)}/m

  def self.markdown
    [ BEGIN_MARK, tools, resources, prompts, END_MARK ].join("\n")
  end

  # The block as it is in text, or nil when text has none.
  def self.in(text) = text[BLOCK]

  # text with its block written again.
  def self.written(text)
    raise ArgumentError, "no #{BEGIN_MARK} ... #{END_MARK} block" unless text.match?(BLOCK)

    text.sub(BLOCK) { markdown }
  end

  def self.tools
    rows = Mcp::Tools::LIST.map do |tool|
      needs = tool.required.map { "`#{it}`" }.join(", ").presence || "nothing"
      also = (tool.properties.keys - tool.required).map { "`#{it}`" }.join(", ").presence || "—"
      "| `#{tool.name}` | #{cell(tool.description)} | #{needs} | #{also} | #{kind(tool.annotations)} |"
    end
    [ "#### Tools (#{Mcp::Tools::LIST.size})", "", "| Tool | Does | Needs | Also takes | Kind |", "|---|---|---|---|---|", *rows, "" ].join("\n")
  end

  def self.resources
    rows = Mcp::Resources.list.map { "| `#{it["uri"]}` | #{cell(it["name"])}: #{cell(it["description"])} | `#{it["mimeType"]}` |" } +
      Mcp::Resources.templates.map { "| `#{it["uriTemplate"]}` (template) | #{cell(it["name"])}: #{cell(it["description"])} | `#{it["mimeType"]}` |" }
    [ "#### Resources (#{rows.size})", "", "| URI | Is | Type |", "|---|---|---|", *rows, "" ].join("\n")
  end

  def self.prompts
    rows = Mcp::Prompts.list.map do |prompt|
      arguments = prompt["arguments"].map { "`#{it["name"]}`#{" (needed)" if it["required"]}" }.join(", ").presence || "—"
      "| `#{prompt["name"]}` | #{cell(prompt["description"])} | #{arguments} |"
    end
    [ "#### Prompts (#{rows.size})", "", "| Prompt | Does | Arguments |", "|---|---|---|", *rows, "" ].join("\n")
  end

  # read only, changes, or changes and may remove (destructive).
  def self.kind(annotations)
    return "reads" if annotations["readOnlyHint"]

    annotations["destructiveHint"] ? "changes; may remove" : "changes"
  end

  def self.cell(text) = text.to_s.gsub("|", "\\|").gsub("\n", " ")
  private_class_method :tools, :resources, :prompts, :kind, :cell
end
