# The MCP server's tools (M11): each a name, a sentence a model can act on,
# a precise input schema, and a call into the same Api objects the REST API
# uses, so a tool can do exactly what the API can and no more.
module Mcp::Tools
  ID = { "type" => "integer", "minimum" => 1 }.freeze
  PAGING = {
    "offset" => { "type" => "integer", "minimum" => 0, "description" => "How many to skip, for the next page of results. Default 0." },
    "limit" => { "type" => "integer", "minimum" => 1, "maximum" => 500, "description" => "How many to return, 1 to 500. Default 100." }
  }.freeze
  FILTER = {
    "type" => "array", "maxItems" => 20,
    "description" => "Only rows matching every filter. Each names a field (by key or name), an operator the field takes (read_table lists each field's operators) and a value, e.g. {\"field\": \"Status\", \"op\": \"is\", \"value\": \"Open\"}.",
    "items" => { "type" => "object", "required" => %w[field op], "additionalProperties" => false,
                 "properties" => { "field" => { "type" => "string" }, "op" => { "type" => "string" }, "value" => {} } }
  }.freeze
  SORT = {
    "type" => "array", "maxItems" => 5,
    "description" => "The order, first sort first, e.g. [{\"field\": \"Price\", \"direction\": \"desc\"}]. Ties keep the table's order.",
    "items" => { "type" => "object", "required" => %w[field], "additionalProperties" => false,
                 "properties" => { "field" => { "type" => "string" }, "direction" => { "type" => "string", "enum" => %w[asc desc] } } }
  }.freeze
  VALUES = { "type" => "object", "description" => "Field values by field key (\"f12\") or name (\"Price\"), each in the field type's JSON form: text as a string, a number as a number, a checkbox true or false, a date \"2026-11-29\", a select by choice name, a person by member id, a link as a list of row ids." }.freeze

  Tool = Data.define(:name, :description, :properties, :required, :call)

  LIST = [
    Tool.new("list_pages", "Lists the pages and tables you may see, by parent and then position, with each one's id, kind (page or table), title and parent_id. Give parent_id to list one page's children, or \"top\" for the top level.",
      { "parent_id" => { "type" => %w[integer string], "description" => "A page id, or \"top\"." } }.merge(PAGING), [],
      ->(member, args) { Api::Pages.new(member).list(args) }),
    Tool.new("read_page", "Reads one page by id: its title, kind, parent and body as text and HTML.",
      { "id" => ID }, %w[id], ->(member, args) { Api::Pages.new(member).read(args["id"]) }),
    Tool.new("read_table", "Reads a table by id: its fields (each with its key, name, type, options and the filter operators it takes) and its saved views. Read this before list_rows, create_row or update_row to learn the field names.",
      { "id" => ID }, %w[id], ->(member, args) { Api::Tables.new(member).read(args["id"]) }),
    Tool.new("list_rows", "Lists a table's rows with their values, filtered, sorted and paged, and says the total. Give view to use a saved view's filters and sorts.",
      { "table_id" => ID, "view" => ID.merge("description" => "A view id from read_table."), "filter" => FILTER, "sort" => SORT }.merge(PAGING), %w[table_id],
      ->(member, args) { Api::Rows.new(member).list(args["table_id"], args.except("table_id")) }),
    Tool.new("read_row", "Reads one row by id: its values by field key, the field names, and its version.",
      { "id" => ID }, %w[id], ->(member, args) { Api::Rows.new(member).read(args["id"]) }),
    Tool.new("create_row", "Adds a row to a table with the values given; fields left out stay blank. Answers the row as saved.",
      { "table_id" => ID, "values" => VALUES }, %w[table_id values],
      ->(member, args) { Api::Rows.new(member).create(args["table_id"], args.slice("values")) }),
    Tool.new("update_row", "Changes some values of a row; only the fields given change. Give version (from read_row) to refuse the change if someone edited the row since.",
      { "id" => ID, "values" => VALUES, "version" => { "type" => "string", "pattern" => "^[0-9]{1,25}$", "description" => "The row's version when you read it." } }, %w[id values],
      ->(member, args) { Api::Rows.new(member).update(args["id"], args.slice("values"), version: args["version"]) }),
    Tool.new("add_comment", "Adds a comment, in plain text, to a page, table or row by its id.",
      { "page_id" => ID, "text" => { "type" => "string", "minLength" => 1, "maxLength" => Api::Comments::MAXIMUM_TEXT } }, %w[page_id text],
      ->(member, args) { Api::Comments.new(member).create(args["page_id"], args.slice("text")) }),
    Tool.new("search", "Searches page titles, page bodies and row values you may see for the words given.",
      { "q" => { "type" => "string", "minLength" => 1, "maxLength" => 500 },
        "group" => { "type" => "string", "enum" => %w[pages rows], "description" => "Only pages (and tables), or only rows. Default both, pages first." },
        "offset" => PAGING["offset"],
        "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Search::MAXIMUM_LIMIT, "description" => "How many to return, 1 to #{Search::MAXIMUM_LIMIT}. Default #{Search::MAXIMUM_LIMIT}." } }, %w[q],
      ->(member, args) { Api::Search.new(member).call(args) })
  ].freeze

  BY_NAME = LIST.index_by(&:name).freeze

  # What tools/list answers.
  def self.listing
    LIST.map do |tool|
      { "name" => tool.name, "description" => tool.description,
        "inputSchema" => { "type" => "object", "properties" => tool.properties, "required" => tool.required, "additionalProperties" => false } }
    end
  end
end
