# MCP Resources (v0.2.0): read-only, Access-scoped views of the workspace:
#   datum://workspace/skill
#   datum://pages/{id}
#   datum://tables/{id}/schema
#   datum://tables/{id}/views/{view_id}/csv
module Mcp::Resources
  STATIC = [
    {
      "uri" => "datum://workspace/skill",
      "name" => "Workspace Handbook",
      "description" => "Dynamic, Access-scoped handbook listing visible tables, field keys/choices/operators, views, and examples.",
      "mimeType" => "text/markdown"
    }
  ].freeze

  TEMPLATES = [
    {
      "uriTemplate" => "datum://pages/{id}",
      "name" => "Page",
      "description" => "One page, table, or row with its body as HTML and text.",
      "mimeType" => "application/json"
    },
    {
      "uriTemplate" => "datum://tables/{id}/schema",
      "name" => "Table Schema",
      "description" => "A table's fields (keys, types, options, operators) and saved views.",
      "mimeType" => "application/json"
    },
    {
      "uriTemplate" => "datum://tables/{id}/views/{view_id}/csv",
      "name" => "View CSV Export",
      "description" => "A table view exported as CSV.",
      "mimeType" => "text/csv"
    }
  ].freeze

  def self.list = STATIC

  def self.templates = TEMPLATES

  def self.read(member, uri, base_url: nil)
    case uri.to_s
    when "datum://workspace/skill"
      text_content(uri, "text/markdown", Api::Skill.new(member, base_url: base_url).render)
    when %r{\Adatum://pages/(\d+)\z}
      data = Api::Pages.new(member).read(Regexp.last_match(1).to_i)
      text_content(uri, "application/json", JSON.generate(data))
    when %r{\Adatum://tables/(\d+)/schema\z}
      data = Api::Tables.new(member).read(Regexp.last_match(1).to_i)
      text_content(uri, "application/json", JSON.generate(data))
    when %r{\Adatum://tables/(\d+)/views/(\d+)/csv\z}
      table_id = Regexp.last_match(1).to_i
      view_id = Regexp.last_match(2).to_i
      view = View.find_by(id: view_id, table_id: table_id)
      raise Api::Error.not_found unless view

      export = Api::Views.new(member).export(view.id)
      csv = +""
      export.each { |line| csv << line }
      text_content(uri, "text/csv", csv)
    else
      raise Api::Error.not_found("Unknown resource URI #{uri.to_s.truncate(80).inspect}.")
    end
  end

  def self.text_content(uri, mime_type, text)
    { "contents" => [ { "uri" => uri, "mimeType" => mime_type, "text" => text } ] }
  end
  private_class_method :text_content
end
