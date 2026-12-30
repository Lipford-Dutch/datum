# The MCP server's tools (M11, expanded in v0.2.0): each a name, a sentence a
# model can act on, MCP annotations, a precise input schema, and a call into
# the same Api objects the REST API uses, so a tool can do exactly what the API
# can and no more.
module Mcp::Tools
  ID = { "type" => "integer", "minimum" => 1 }.freeze
  PAGING = {
    "offset" => { "type" => "integer", "minimum" => 0, "description" => "How many to skip, for the next page of results. Default 0." },
    "limit" => { "type" => "integer", "minimum" => 1, "maximum" => 500, "description" => "How many to return, 1 to 500. Default 100." }
  }.freeze
  CONDITION = { "type" => "object", "required" => %w[field op], "additionalProperties" => false,
                "properties" => { "field" => { "type" => "string" }, "op" => { "type" => "string" }, "value" => {} } }.freeze
  FILTER = {
    "type" => "array", "maxItems" => 20,
    "description" => "Only rows matching every filter. Each names a field (by key or name), an operator the field takes (read_table lists each field's operators) and a value, e.g. {\"field\": \"Status\", \"op\": \"is\", \"value\": \"Open\"}. " \
      "{\"any\": [filters]} matches rows meeting any one of them. A person field takes \"me\": the person you work for (your owner, as read_me says), not you; a date takes \"within\" with today, yesterday, tomorrow, this_week, past_7_days, next_7_days, this_month or overdue; a link takes has_any_of or has_none_of with row ids.",
    "items" => { "anyOf" => [ CONDITION,
      { "type" => "object", "required" => %w[any], "additionalProperties" => false,
        "properties" => { "any" => { "type" => "array", "minItems" => 1, "maxItems" => 20, "items" => CONDITION } } } ] }
  }.freeze
  SORT = {
    "type" => "array", "maxItems" => 5,
    "description" => "The order, first sort first, e.g. [{\"field\": \"Price\", \"direction\": \"desc\"}]. Ties keep the table's order.",
    "items" => { "type" => "object", "required" => %w[field], "additionalProperties" => false,
                 "properties" => { "field" => { "type" => "string" }, "direction" => { "type" => "string", "enum" => %w[asc desc] } } }
  }.freeze
  VALUES = { "type" => "object", "description" => "Field values by field key (\"f12\") or name (\"Price\"), each in the field type's JSON form: text as a string, a number as a number, a checkbox true or false, a date \"2026-11-29\", a select by choice name, a person by member id, a link as a list of row ids." }.freeze
  VIEW_SETTINGS = {
    "name" => { "type" => "string", "maxLength" => 100 },
    "filters" => FILTER,
    "sorts" => SORT,
    "group_by" => { "type" => %w[object null], "description" => "Grouping object {field, direction} or null." },
    "hidden_fields" => { "type" => "array", "items" => { "type" => "string" } },
    "field_order" => { "type" => "array", "items" => { "type" => "string" } },
    "card_fields" => { "type" => "array", "items" => { "type" => "string" } },
    "date_field" => { "type" => %w[string null] },
    "end_date_field" => { "type" => %w[string null] },
    "form" => { "type" => "object" },
    "row_height" => { "type" => "string", "enum" => View::ROW_HEIGHTS, "description" => "How tall a grid's rows are." },
    "summaries" => { "type" => "object", "description" => "The total under each grid column, by field name: {\"Price\": \"sum\"}. read_table's fields say which a type takes: count, filled, empty; for numbers also sum, avg, min, max; for a checkbox checked, unchecked, percent_checked; none for no total. Merged into the view's; null puts a field back to its default." },
    "frozen_fields" => { "type" => "integer", "minimum" => View::FROZEN.min, "maximum" => View::FROZEN.max, "description" => "How many fields stay in place on the left of a grid as it scrolls." },
    "field_widths" => { "type" => "object", "description" => "Column widths in pixels (#{View::WIDTHS.min} to #{View::WIDTHS.max}) by field name: {\"Name\": 240}. Merged into the view's; null takes a width away." },
    "hidden_columns" => { "type" => "array", "items" => { "type" => "string" }, "description" => "A board's columns to hide, by choice name, or \"none\" for the rows with no value. The whole list." },
    "collapsed_columns" => { "type" => "array", "items" => { "type" => "string" }, "description" => "A board's columns to show narrow, by choice name, or \"none\". The whole list." }
  }.freeze
  RULE_SETTINGS = {
    "name" => { "type" => "string", "maxLength" => 100 },
    "trigger" => { "type" => "string", "enum" => Rule::TRIGGERS },
    "action" => { "type" => "string", "enum" => Rule::ACTIONS },
    "runs_per_hour" => { "type" => %w[integer string] },
    "watch_field" => { "type" => "string", "description" => "Field key or name for changed trigger." },
    "op" => { "type" => "string" },
    "value" => {},
    "date_field" => { "type" => "string", "description" => "Date field key or name for date trigger." },
    "offset_days" => { "type" => %w[integer string] },
    "offset_side" => { "type" => "string", "enum" => %w[before after] },
    "offset" => { "type" => %w[integer string] },
    "set_field" => { "type" => "string", "description" => "Field key or name for set_field action." },
    "set_value" => {},
    "notify" => { "type" => "string", "description" => "\"member:<id>\" or \"field:<key>\" for notify action." },
    "message" => { "type" => "string" },
    "url" => { "type" => "string" },
    "allow_private" => { "type" => "boolean" },
    "signing_format" => { "type" => "string", "enum" => Webhooks::Secrets::FORMATS },
    "version" => { "type" => "string" }
  }.freeze

  Tool = Data.define(:name, :description, :properties, :required, :annotations, :call) do
    def self.define(name, description, properties, required, read_only: false, destructive: false, idempotent: false, &call)
      new(
        name: name, description: description, properties: properties, required: required,
        annotations: { "readOnlyHint" => read_only, "destructiveHint" => destructive, "idempotentHint" => idempotent, "openWorldHint" => false }.freeze,
        call: call
      )
    end
  end

  LIST = [
    # --- Pages ---
    Tool.define("list_pages", "Lists the pages and tables you may see, by parent and then position, with each one's id, kind (page or table), title and parent_id. Give parent_id to list one page's children, or \"top\" for the top level.",
      { "parent_id" => { "type" => %w[integer string], "description" => "A page id, or \"top\"." } }.merge(PAGING), [], read_only: true, idempotent: true) { |member, args| Api::Pages.new(member).list(args) },

    Tool.define("read_page", "Reads one page by id: its title, kind, parent, body as text and HTML, and body_version.",
      { "id" => ID }, %w[id], read_only: true, idempotent: true) { |member, args| Api::Pages.new(member).read(args["id"]) },

    Tool.define("create_page", "Creates a new page or table (kind: \"page\" or \"table\") at the top level or under parent_id.",
      { "title" => { "type" => "string", "maxLength" => Page::TITLE_MAXIMUM },
        "kind" => { "type" => "string", "enum" => %w[page table], "description" => "Default \"page\"." },
        "parent_id" => { "type" => %w[integer null], "description" => "Parent page id, or null for top level." } }, [], read_only: false) { |member, args| Api::Pages.new(member).create(args) },

    Tool.define("update_page", "Renames or moves a page, table, or row (title, parent_id, before_id).",
      { "id" => ID,
        "title" => { "type" => "string", "maxLength" => Page::TITLE_MAXIMUM },
        "parent_id" => { "type" => %w[integer null] },
        "before_id" => { "type" => %w[integer string null] },
        "sharing_confirmed" => { "type" => "boolean" },
        "switch_off_links" => { "type" => "boolean" } }, %w[id], idempotent: true) { |member, args| Api::Pages.new(member).update(args["id"], args.except("id")) },

    Tool.define("update_page_body", "Replaces a page or row body with Markdown or sanitized HTML. Give body_version (from read_page) for optimistic locking (returns 409 conflict if stale).",
      { "id" => ID,
        "markdown" => { "type" => "string", "description" => "Body as Markdown (mutually exclusive with html)." },
        "html" => { "type" => "string", "description" => "Body as HTML, sanitized before saving (mutually exclusive with markdown)." },
        "body_version" => { "type" => "integer", "minimum" => 0, "description" => "Current body_version from read_page for optimistic locking." } }, %w[id], idempotent: true) { |member, args| Api::Pages.new(member).update_body(args["id"], args.except("id")) },

    Tool.define("trash_page", "Moves a page, table, or row to the trash (restorable for 30 days).",
      { "id" => ID }, %w[id], destructive: true, idempotent: true) { |member, args| Api::Pages.new(member).trash(args["id"]) },

    # --- Tables & Fields ---
    Tool.define("read_table", "Reads a table by id: its fields (each with its key, name, type, options and the filter operators it takes) and its saved views. Read this before list_rows, create_row or update_row to learn the field names.",
      { "id" => ID }, %w[id], read_only: true, idempotent: true) { |member, args| Api::Tables.new(member).read(args["id"]) },

    Tool.define("duplicate_table", "Duplicates a table beside it: its fields, views and links, and with include_rows its rows, copied in the background (the answer has the task: follow it with read_task). A table restricted on itself gives the copy the same members. Each other table it links to gains a link field to the copy, unless copy_links is false, which leaves those links and the lookups and rollups through them out. left_out names the fields and view filters not copied.",
      { "table_id" => ID,
        "name" => { "type" => "string", "maxLength" => Page::TITLE_MAXIMUM, "description" => "Default \"Copy of\" and the table's name." },
        "include_rows" => { "type" => "boolean", "description" => "Copy the rows too. Default false." },
        "copy_links" => { "type" => "boolean", "description" => "Keep links to other tables. Default true." } }, %w[table_id]) { |member, args| Api::Tables.new(member).duplicate(args["table_id"], args.except("table_id")) },

    Tool.define("add_field", "Adds a new field (column) to a table.",
      { "table_id" => ID,
        "name" => { "type" => "string", "minLength" => 1, "maxLength" => Field::NAME_MAXIMUM },
        "type" => { "type" => "string", "enum" => Field::TYPES },
        "options" => { "type" => "object", "description" => "Type-specific options (e.g. choices for select, formula for formula, table for link)." } }, %w[table_id name type]) { |member, args| Api::Tables.new(member).add_field(args["table_id"], args.except("table_id")) },

    Tool.define("update_field", "Renames a field, changes a select's choices, changes its options, or retypes it. To add choices (a board column), send add_choices with only the new ones; never resend the list. " \
        "A choices list that leaves out a choice the field has is refused, naming the rows that would lose it, unless remove_choices is true. Retyping can blank values in every row. A change that recalculates a large table answers with task (read_task).",
      { "id" => ID,
        "name" => { "type" => "string", "minLength" => 1, "maxLength" => Field::NAME_MAXIMUM },
        "add_choices" => { "type" => "array", "description" => "Choices to add after the others: names, or {\"name\", \"color\"}. A name the field already has (ignoring capitals and accents) is left alone and listed in the answer's skipped. Not with choices.",
                           "items" => { "anyOf" => [ { "type" => "string" }, { "type" => "object", "required" => %w[name], "additionalProperties" => false,
                             "properties" => { "name" => { "type" => "string" }, "color" => { "type" => "string", "enum" => Field::Types::Choices::COLORS } } } ] } },
        "choices" => { "type" => "array", "description" => "The whole list of select choices: names, or {id, name, color} to rename or recolor one. A name the field already has keeps that choice. Leaving one out is refused unless remove_choices is true." },
        "remove_choices" => { "type" => "boolean", "description" => "true to let choices remove the choices it leaves out, blanking them in every row that has one." },
        "options" => { "type" => "object" },
        "type" => { "type" => "string", "enum" => Field::TYPES } }, %w[id], destructive: true, idempotent: true) { |member, args| Api::Tables.new(member).change_field(args["id"], args.except("id")) },

    Tool.define("delete_field", "Deletes a non-primary field from a table and removes its values from rows.",
      { "id" => ID }, %w[id], destructive: true) { |member, args| Api::Tables.new(member).delete_field(args["id"]) },

    Tool.define("preview_formula", "Checks a formula expression against a table's fields without saving it and previews its result on up to 5 rows.",
      { "table_id" => ID,
        "formula" => { "type" => "string", "description" => "Formula text, e.g. \"{Price} * {Qty}\"." },
        "field_id" => { "type" => %w[integer null], "description" => "Existing formula field id if editing one." },
        "name" => { "type" => "string", "maxLength" => Field::NAME_MAXIMUM } }, %w[table_id formula], read_only: true, idempotent: true) { |member, args| Api::Tables.new(member).preview_formula(args["table_id"], args.except("table_id")) },

    Tool.define("read_task", "Reads where a background task has got, by the id in an answer's task (a duplicate with rows, a field change that recalculates over 500 rows, a change of over 500 links): state (queued, running, done or stopped), done of total, count and message, " \
        "which says what a finished copy could not take, or how far a stopped task got. While it is queued or running, read it again every 2 to 5 seconds. You may read any task on a table you may view.",
      { "id" => ID }, %w[id], read_only: true, idempotent: true) { |member, args| Api::Tasks.new(member).read(args["id"]) },

    # --- Rows ---
    Tool.define("list_rows", "Lists a table's rows with their values, filtered, sorted and paged, and says the total. Give view to use a saved view's filters and sorts, and summaries: true for the column totals the grid shows.",
      { "table_id" => ID, "view" => ID.merge("description" => "A view id from read_table."), "filter" => FILTER, "sort" => SORT,
        "summaries" => { "type" => "boolean", "description" => "true adds summaries: each field's total over every row matched, {fn, value} by field key, as the view (or the field's default) totals it." } }.merge(PAGING), %w[table_id], read_only: true, idempotent: true) { |member, args| Api::Rows.new(member).list(args["table_id"], args.except("table_id")) },

    Tool.define("read_row", "Reads one row by id: its values by field key, the field names, and its version.",
      { "id" => ID }, %w[id], read_only: true, idempotent: true) { |member, args| Api::Rows.new(member).read(args["id"]) },

    Tool.define("create_row", "Adds a row to a table with the values given; fields left out stay blank. Answers the row as saved.",
      { "table_id" => ID, "values" => VALUES }, %w[table_id values]) { |member, args| Api::Rows.new(member).create(args["table_id"], args.slice("values")) },

    Tool.define("update_row", "Changes some values of a row; only the fields given change. Give version (from read_row) to refuse the change if someone edited the row since. Over 500 links changed in one cell finish in the background: the answer has the task (read_task).",
      { "id" => ID, "values" => VALUES, "version" => { "type" => "string", "pattern" => "^[0-9]{1,25}$", "description" => "The row's version when you read it." } }, %w[id values], idempotent: true) { |member, args| Api::Rows.new(member).update(args["id"], args.slice("values"), version: args["version"]) },

    Tool.define("trash_row", "Moves a row to the trash (restorable for 30 days).",
      { "id" => ID }, %w[id], destructive: true, idempotent: true) { |member, args| Api::Rows.new(member).trash(args["id"]) },

    Tool.define("batch_rows", "Changes, adds and moves to the trash many rows of one table at once (up to 500 in all). A refused value is reported and the row's other values save; a new row with a refused value is not added; trash moves rows to the trash (restorable for 30 days).",
      { "table_id" => ID,
        "rows" => { "type" => "array", "items" => { "type" => "object", "required" => %w[id values], "properties" => { "id" => ID, "values" => VALUES } } },
        "add" => { "type" => "array", "items" => { "type" => "object", "required" => %w[values], "properties" => { "values" => VALUES } } },
        "trash" => { "type" => "array", "items" => ID, "description" => "Row ids to move to the trash. A row is not both changed and trashed in one batch." } }, %w[table_id], destructive: true) { |member, args| Api::Rows.new(member).batch(args["table_id"], args.except("table_id")) },

    # --- Views ---
    Tool.define("create_view", "Creates a saved view (grid, board, calendar, or form) on a table, with any of the settings update_view takes.",
      { "table_id" => ID, "layout" => { "type" => "string", "enum" => View::LAYOUTS } }.merge(VIEW_SETTINGS), %w[table_id]) { |member, args| Api::Views.new(member).create(args["table_id"], args.except("table_id")) },

    Tool.define("update_view", "Changes a saved view's settings: name, filters, sorts, grouping, hidden fields, field order, a grid's row height, column totals (summaries), frozen fields and widths, a board's hidden and collapsed columns, card fields and dates. Its layout is fixed. " \
        "On a view with a public link, a change anyone with the link would see (its fields, or which rows it shows and how) is refused unless confirm_public is true; a new name or a width needs nothing.",
      { "id" => ID }.merge(VIEW_SETTINGS).merge("confirm_public" => { "type" => "boolean",
        "description" => "true to save a change that anyone with the view's public link will see. Ask the person first." }), %w[id], idempotent: true) { |member, args| Api::Views.new(member).update(args["id"], args.except("id")) },

    Tool.define("delete_view", "Deletes a saved view from a table.",
      { "id" => ID }, %w[id], destructive: true) { |member, args| Api::Views.new(member).delete(args["id"]) },

    Tool.define("read_board", "Reads a board view's columns, card counts, and first cards.",
      { "view_id" => ID }, %w[view_id], read_only: true, idempotent: true) { |member, args| Api::Views.new(member).board(args["view_id"]) },

    Tool.define("read_calendar", "Reads a calendar view's rows dated between from (inclusive) and to (exclusive).",
      { "view_id" => ID,
        "from" => { "type" => "string", "description" => "Start date YYYY-MM-DD (inclusive)." },
        "to" => { "type" => "string", "description" => "End date YYYY-MM-DD (exclusive)." } }.merge(PAGING), %w[view_id from to], read_only: true, idempotent: true) { |member, args| Api::Views.new(member).calendar(args["view_id"], args.except("view_id")) },

    # --- Comments, Events, Members, Attachments, Search ---
    Tool.define("list_comments", "Lists comments on a page, table, or row, oldest first.",
      { "page_id" => ID }.merge(PAGING), %w[page_id], read_only: true, idempotent: true) { |member, args| Api::Comments.new(member).list(args["page_id"], args.except("page_id")) },

    Tool.define("add_comment", "Adds a comment, in plain text, to a page, table or row by its id.",
      { "page_id" => ID, "text" => { "type" => "string", "minLength" => 1, "maxLength" => Api::Comments::MAXIMUM_TEXT } }, %w[page_id text]) { |member, args| Api::Comments.new(member).create(args["page_id"], args.slice("text")) },

    Tool.define("list_events", "Polls workspace events after a cursor id (Access-filtered and redacted). Send back generation with next_after; started_over is true when a restore made the feed start from the beginning.",
      { "after" => { "type" => "integer", "minimum" => 0, "description" => "Return events with id > after. Default 0." },
        "limit" => PAGING["limit"],
        "kind" => { "type" => "string", "description" => "Event kind or comma-separated kinds." },
        "table_id" => ID,
        "generation" => { "type" => "string", "description" => "The generation the last answer gave, sent back with its next_after. When started_over is true, the workspace was restored from a backup and the feed starts from the beginning: read again the tables you keep a copy of." } }, [], read_only: true, idempotent: true) { |member, args| Api::Events.new(member).list(args) },

    Tool.define("list_members", "Lists active workspace members (id, name, kind, role; never email addresses).",
      PAGING, [], read_only: true, idempotent: true) { |member, args| Api::Members.new(member).list(args) },

    Tool.define("read_me", "Says who you are in datum: your member id, name, kind and role, and the person you work for (owner), whom \"me\" in a filter means.",
      {}, [], read_only: true, idempotent: true) { |member, _args| Api::Me.new(member).read },

    Tool.define("list_attachments", "Lists files attached to a page body or row attachment fields (metadata only).",
      { "page_id" => ID }, %w[page_id], read_only: true, idempotent: true) { |member, args| Api::Pages.new(member).attachments(args["page_id"]) },

    Tool.define("search", "Searches page titles, page bodies and row values you may see for the words given.",
      { "q" => { "type" => "string", "minLength" => 1, "maxLength" => 500 },
        "group" => { "type" => "string", "enum" => %w[pages rows], "description" => "Only pages (and tables), or only rows. Default both, pages first." },
        "offset" => PAGING["offset"],
        "limit" => { "type" => "integer", "minimum" => 1, "maximum" => Search::MAXIMUM_LIMIT, "description" => "How many to return, 1 to #{Search::MAXIMUM_LIMIT}. Default #{Search::MAXIMUM_LIMIT}." } }, %w[q], read_only: true, idempotent: true) { |member, args| Api::Search.new(member).call(args) },

    # --- Rules ---
    Tool.define("list_rules", "Lists automation rules on a table you may edit. calls_held is true while a rule's webhook calls are held after a restore: only a person can turn them back on, on the rule's page.",
      { "table_id" => ID }.merge(PAGING), %w[table_id], read_only: true, idempotent: true) { |member, args| Api::Rules.new(member).list(args["table_id"], args.except("table_id")) },

    Tool.define("create_rule", "Creates an automation rule on a table (trigger + action).",
      { "table_id" => ID }.merge(RULE_SETTINGS), %w[table_id trigger action]) { |member, args| Api::Rules.new(member).create(args["table_id"], args.except("table_id")) },

    Tool.define("update_rule", "Updates an automation rule's settings.",
      { "id" => ID }.merge(RULE_SETTINGS), %w[id trigger action], idempotent: true) { |member, args| Api::Rules.new(member).update(args["id"], args.except("id")) },

    Tool.define("toggle_rule", "Switches an automation rule on or off.",
      { "id" => ID, "enabled" => { "type" => "boolean" } }, %w[id enabled], idempotent: true) { |member, args| Api::Rules.new(member).switch(args["id"], args.slice("enabled")) },

    Tool.define("delete_rule", "Deletes an automation rule.",
      { "id" => ID }, %w[id], destructive: true) { |member, args| Api::Rules.new(member).delete(args["id"]) }
  ].freeze

  BY_NAME = LIST.index_by(&:name).freeze

  # What tools/list answers.
  def self.listing
    LIST.map do |tool|
      {
        "name" => tool.name,
        "description" => tool.description,
        "annotations" => tool.annotations,
        "inputSchema" => { "type" => "object", "properties" => tool.properties, "required" => tool.required, "additionalProperties" => false }
      }
    end
  end
end
