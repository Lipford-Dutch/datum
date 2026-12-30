# MCP

datum is an **MCP server**. MCP (the Model Context Protocol) is how AI
assistants such as Claude Code, Claude Desktop and Codex use outside tools.
Connect one to datum and it can find tables, read rows, add and change rows,
comment and search, as an [agent](index.md) with its own name and role.

## What you need

- datum's address, such as `https://datum.example.com`. The MCP server is
  at `/mcp` on it: `https://datum.example.com/mcp`.
- An [agent](../guide/agents.md#making-an-agent) and one of its
  [tokens](../guide/agents.md#giving-it-a-token). Give the agent the lowest
  role that does the job: a viewer agent can read and comment but not change
  rows.

Keep the token out of files you share or commit. The examples below read it
from an environment variable, `DATUM_TOKEN`.

## Connecting Claude Code

Add datum as an HTTP MCP server with the token in an `Authorization`
header:

```sh
export DATUM_TOKEN=datum_…
claude mcp add --transport http datum https://datum.example.com/mcp \
  --header "Authorization: Bearer $DATUM_TOKEN"
```

Or, to share the setup with a project without its token, put this in the
project's `.mcp.json` and set `DATUM_TOKEN` in each person's environment:

```json
{
  "mcpServers": {
    "datum": {
      "type": "http",
      "url": "https://datum.example.com/mcp",
      "headers": { "Authorization": "Bearer ${DATUM_TOKEN}" }
    }
  }
}
```

Run `/mcp` in Claude Code to check that datum is connected and to list its
tools.

## Connecting Codex

In `~/.codex/config.toml`, add datum as a streamable HTTP server that sends
the token from `DATUM_TOKEN` as a Bearer token:

```toml
[mcp_servers.datum]
url = "https://datum.example.com/mcp"
bearer_token_env_var = "DATUM_TOKEN"
```

Then set `DATUM_TOKEN` in the environment Codex runs in.

## Other MCP clients

Any client that speaks MCP's **streamable HTTP** transport works. It needs
the URL and the header:

```json
{ "url": "https://datum.example.com/mcp", "headers": { "Authorization": "Bearer datum_…" } }
```

datum answers protocol versions 2025-06-18, 2025-03-26 and 2024-11-05. It
keeps no session and sends nothing unasked. A request from a web page on
another site (an `Origin` header that is not datum's) is refused.

## Tools

datum tells the assistant how to start: use `list_pages` to find a table,
`read_table` to learn its fields, then `list_rows`, `read_row`, `create_row`
and `update_row`. Fields are named by key (`f12`) or by name (`Price`).

<!-- mcp-reference: written by bin/rails docs:mcp from Mcp::Tools, Mcp::Resources and Mcp::Prompts; do not edit by hand -->
#### Tools (36)

| Tool | Does | Needs | Also takes | Kind |
|---|---|---|---|---|
| `list_pages` | Lists the pages and tables you may see, by parent and then position, with each one's id, kind (page or table), title and parent_id. Give parent_id to list one page's children, or "top" for the top level. | nothing | `parent_id`, `offset`, `limit` | reads |
| `read_page` | Reads one page by id: its title, kind, parent, body as text and HTML, and body_version. | `id` | — | reads |
| `create_page` | Creates a new page or table (kind: "page" or "table") at the top level or under parent_id. | nothing | `title`, `kind`, `parent_id` | changes |
| `update_page` | Renames or moves a page, table, or row (title, parent_id, before_id). | `id` | `title`, `parent_id`, `before_id`, `sharing_confirmed`, `switch_off_links` | changes |
| `update_page_body` | Replaces a page or row body with Markdown or sanitized HTML. Give body_version (from read_page) for optimistic locking (returns 409 conflict if stale). | `id` | `markdown`, `html`, `body_version` | changes |
| `trash_page` | Moves a page, table, or row to the trash (restorable for 30 days). | `id` | — | changes; may remove |
| `read_table` | Reads a table by id: its fields (each with its key, name, type, options and the filter operators it takes) and its saved views. Read this before list_rows, create_row or update_row to learn the field names. | `id` | — | reads |
| `duplicate_table` | Duplicates a table beside it: its fields, views and links, and with include_rows its rows, copied in the background (the answer has the task: follow it with read_task). A table restricted on itself gives the copy the same members. Each other table it links to gains a link field to the copy, unless copy_links is false, which leaves those links and the lookups and rollups through them out. left_out names the fields and view filters not copied. | `table_id` | `name`, `include_rows`, `copy_links` | changes |
| `add_field` | Adds a new field (column) to a table. | `table_id`, `name`, `type` | `options` | changes |
| `update_field` | Renames a field, changes a select's choices, changes its options, or retypes it. To add choices (a board column), send add_choices with only the new ones; never resend the list. A choices list that leaves out a choice the field has is refused, naming the rows that would lose it, unless remove_choices is true. Retyping can blank values in every row. A change that recalculates a large table answers with task (read_task). | `id` | `name`, `add_choices`, `choices`, `remove_choices`, `options`, `type` | changes; may remove |
| `delete_field` | Deletes a non-primary field from a table and removes its values from rows. | `id` | — | changes; may remove |
| `preview_formula` | Checks a formula expression against a table's fields without saving it and previews its result on up to 5 rows. | `table_id`, `formula` | `field_id`, `name` | reads |
| `read_task` | Reads where a background task has got, by the id in an answer's task (a duplicate with rows, a field change that recalculates over 500 rows, a change of over 500 links): state (queued, running, done or stopped), done of total, count and message, which says what a finished copy could not take, or how far a stopped task got. While it is queued or running, read it again every 2 to 5 seconds. You may read any task on a table you may view. | `id` | — | reads |
| `list_rows` | Lists a table's rows with their values, filtered, sorted and paged, and says the total. Give view to use a saved view's filters and sorts, and summaries: true for the column totals the grid shows. | `table_id` | `view`, `filter`, `sort`, `summaries`, `offset`, `limit` | reads |
| `read_row` | Reads one row by id: its values by field key, the field names, and its version. | `id` | — | reads |
| `create_row` | Adds a row to a table with the values given; fields left out stay blank. Answers the row as saved. | `table_id`, `values` | — | changes |
| `update_row` | Changes some values of a row; only the fields given change. Give version (from read_row) to refuse the change if someone edited the row since. Over 500 links changed in one cell finish in the background: the answer has the task (read_task). | `id`, `values` | `version` | changes |
| `trash_row` | Moves a row to the trash (restorable for 30 days). | `id` | — | changes; may remove |
| `batch_rows` | Changes, adds and moves to the trash many rows of one table at once (up to 500 in all). A refused value is reported and the row's other values save; a new row with a refused value is not added; trash moves rows to the trash (restorable for 30 days). | `table_id` | `rows`, `add`, `trash` | changes; may remove |
| `create_view` | Creates a saved view (grid, board, calendar, or form) on a table, with any of the settings update_view takes. | `table_id` | `layout`, `name`, `filters`, `sorts`, `group_by`, `hidden_fields`, `field_order`, `card_fields`, `date_field`, `end_date_field`, `form`, `row_height`, `summaries`, `frozen_fields`, `field_widths`, `hidden_columns`, `collapsed_columns` | changes |
| `update_view` | Changes a saved view's settings: name, filters, sorts, grouping, hidden fields, field order, a grid's row height, column totals (summaries), frozen fields and widths, a board's hidden and collapsed columns, card fields and dates. Its layout is fixed. On a view with a public link, a change anyone with the link would see (its fields, or which rows it shows and how) is refused unless confirm_public is true; a new name or a width needs nothing. | `id` | `name`, `filters`, `sorts`, `group_by`, `hidden_fields`, `field_order`, `card_fields`, `date_field`, `end_date_field`, `form`, `row_height`, `summaries`, `frozen_fields`, `field_widths`, `hidden_columns`, `collapsed_columns`, `confirm_public` | changes |
| `delete_view` | Deletes a saved view from a table. | `id` | — | changes; may remove |
| `read_board` | Reads a board view's columns, card counts, and first cards. | `view_id` | — | reads |
| `read_calendar` | Reads a calendar view's rows dated between from (inclusive) and to (exclusive). | `view_id`, `from`, `to` | `offset`, `limit` | reads |
| `list_comments` | Lists comments on a page, table, or row, oldest first. | `page_id` | `offset`, `limit` | reads |
| `add_comment` | Adds a comment, in plain text, to a page, table or row by its id. | `page_id`, `text` | — | changes |
| `list_events` | Polls workspace events after a cursor id (Access-filtered and redacted). Send back generation with next_after; started_over is true when a restore made the feed start from the beginning. | nothing | `after`, `limit`, `kind`, `table_id`, `generation` | reads |
| `list_members` | Lists active workspace members (id, name, kind, role; never email addresses). | nothing | `offset`, `limit` | reads |
| `read_me` | Says who you are in datum: your member id, name, kind and role, and the person you work for (owner), whom "me" in a filter means. | nothing | — | reads |
| `list_attachments` | Lists files attached to a page body or row attachment fields (metadata only). | `page_id` | — | reads |
| `search` | Searches page titles, page bodies and row values you may see for the words given. | `q` | `group`, `offset`, `limit` | reads |
| `list_rules` | Lists automation rules on a table you may edit. calls_held is true while a rule's webhook calls are held after a restore: only a person can turn them back on, on the rule's page. | `table_id` | `offset`, `limit` | reads |
| `create_rule` | Creates an automation rule on a table (trigger + action). | `table_id`, `trigger`, `action` | `name`, `runs_per_hour`, `watch_field`, `op`, `value`, `date_field`, `offset_days`, `offset_side`, `offset`, `set_field`, `set_value`, `notify`, `message`, `url`, `allow_private`, `signing_format`, `version` | changes |
| `update_rule` | Updates an automation rule's settings. | `id`, `trigger`, `action` | `name`, `runs_per_hour`, `watch_field`, `op`, `value`, `date_field`, `offset_days`, `offset_side`, `offset`, `set_field`, `set_value`, `notify`, `message`, `url`, `allow_private`, `signing_format`, `version` | changes |
| `toggle_rule` | Switches an automation rule on or off. | `id`, `enabled` | — | changes |
| `delete_rule` | Deletes an automation rule. | `id` | — | changes; may remove |

#### Resources (4)

| URI | Is | Type |
|---|---|---|
| `datum://workspace/skill` | Workspace Handbook: Dynamic, Access-scoped handbook listing visible tables, field keys/choices/operators, views, and examples. | `text/markdown` |
| `datum://pages/{id}` (template) | Page: One page, table, or row with its body as HTML and text. | `application/json` |
| `datum://tables/{id}/schema` (template) | Table Schema: A table's fields (keys, types, options, operators) and saved views. | `application/json` |
| `datum://tables/{id}/views/{view_id}/csv` (template) | View CSV Export: A table view exported as CSV. | `text/csv` |

#### Prompts (3)

| Prompt | Does | Arguments |
|---|---|---|
| `explore_workspace` | Inspect the workspace's visible tables, pages, and recent events to understand its structure. | — |
| `query_table` | Read a table's schema and build an accurate filtered/sorted query for a goal. | `table_id` (needed), `goal` |
| `build_formula` | Design and test a datum formula field on a table using preview_formula before saving. | `table_id` (needed), `description` |

<!-- /mcp-reference -->

Lists take `limit` from 1 to 500 (100 if not given); search takes up to 50.

Each tool does what the matching [REST API](../API.md) route does, with the
same access and the same answers. When datum refuses (a value of the wrong
kind, a row the agent may not change), the tool's answer says why in a
sentence, so the assistant can correct itself.

Values are sent in each field type's JSON form: text as a string, a number
as a number, a checkbox `true` or `false`, a date `"2026-11-29"`, a select by
its choice's name, a person by member id, a link as a list of row ids. See
[Fields and values](../API.md#fields-and-values).

## "Me"

A filter on a person field can name `"me"`. For an agent, "me" is the
person it works for: the member who added it. So an assistant reading your
"My deals" view sees your deals. Everything else stays the agent's own: its
role, what it may see, and the name on its changes. `read_me` tells the
assistant who it is and whom it works for.

## What an agent cannot do through MCP

Through MCP an agent works with pages, tables, fields, rows, views, rules,
comments and search. Today it cannot import a file, upload or download a
file, edit or delete a comment, restore anything from the trash, manage
webhooks (the [REST API](../API.md#webhooks) can), share pages or manage
members. A person does those in the app.

## Limits

MCP shares the API's limits: 600 requests a minute per token unless the
install sets another (see [Settings](../reference/settings.md)). Past it,
datum answers 429 with how long to wait.

## Trying it

Ask the assistant something like "List the tables in datum", "Show the open
deals", or "Add a deal for Copperkettle Bakery: a website refresh, closing
next month". It
should call `list_pages`, `read_table` and `list_rows` or `create_row`, and
each change it makes shows in the row's change log as the agent.
