# MCP

datum is an **MCP server**. MCP (the Model Context Protocol) is how AI
assistants such as Claude Code, Claude Desktop and Codex use outside tools.
Connect one to datum and it can find tables, read rows, add and change rows,
comment and search, as an [agent](index.md) with its own name and role.

## What you need

- datum's address, such as `https://datum.example.com`. The MCP server is
  at `/mcp` on it: `https://datum.example.com/mcp`.
- An [agent](index.md#adding-an-agent) and one of its
  [tokens](index.md#making-a-token). Give the agent the lowest role that does
  the job: a viewer agent can read and comment but not change rows.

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

| Tool | Does | Takes |
|---|---|---|
| `list_pages` | Lists the pages and tables the agent may see, or one page's children | `parent_id` (a page id, or `top`), `offset`, `limit` |
| `read_page` | Reads one page, table or row, with its body as text | `id` |
| `read_table` | Reads a table's fields (with the filter operators each takes) and its views | `id` |
| `list_rows` | Lists a table's rows, filtered, sorted and paged, with the total | `table_id`, `view` (use a view's filters and sorts), `filter`, `sort`, `offset`, `limit` |
| `read_row` | Reads one row, with its version | `id` |
| `create_row` | Adds a row | `table_id`, `values` |
| `update_row` | Changes some values of a row. With `version`, refused if the row changed since it was read | `id`, `values`, `version` |
| `add_comment` | Adds a plain-text comment to a page, table or row | `page_id`, `text` |
| `search` | Finds pages and rows by words, pages first | `q`, `group` (`pages` or `rows`), `offset`, `limit` |

Lists take `limit` from 1 to 500 (100 if not given); search takes up to 50.

Each tool does what the matching [REST API](../API.md) route does, with the
same access and the same answers. When datum refuses (a value of the wrong
kind, a row the agent may not change), the tool's answer says why in a
sentence, so the assistant can correct itself.

Values are sent in each field type's JSON form: text as a string, a number
as a number, a checkbox `true` or `false`, a date `"2026-11-29"`, a select by
its choice's name, a person by member id, a link as a list of row ids. See
[Fields and values](../API.md#fields-and-values).

## What an agent cannot do through MCP

MCP covers reading, adding and changing rows, commenting and search. Today
it cannot:

- write or change a page's **body**: `read_page` reads it, nothing writes it;
- add, rename, move or delete **pages or tables**;
- add or change **fields**, or **views**;
- **delete** rows;
- upload **files**;
- share pages, make rules or webhooks, manage members, import or export.

The [REST API](../API.md) adds pages and tables (create, rename, move,
delete), fields, deleting rows, and views, for a program that needs them.
Everything else is done by a person in the app.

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
