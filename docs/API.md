# datum API

The REST API (version 1) and the MCP server let other programs and agents
read and change the workspace. Every action goes through the same checks
as the web: the one access check for pages, the one write path for rows,
the same sentences when something is refused. Settled in M11; the contract
is `PLAN.md` §6. Terms are from `../CONTEXT.md`.

- [Signing in: agents and tokens](#signing-in-agents-and-tokens)
- [Requests and answers](#requests-and-answers): JSON, the version, errors, paging, limits
- [Fields and values](#fields-and-values): naming fields, the value form of each type
- [Conflicts](#conflicts) and [retries](#retrying-a-post-idempotency-key)
- Endpoints: [pages](#pages), [comments](#comments), [tables and fields](#tables-and-fields), [background tasks](#background-tasks), [rows](#rows), [views](#views), [search](#search)
- More endpoints: [the handbook](#get-apiv1skillmd) and [OpenAPI](#get-apiv1openapijson), [events](#get-apiv1events), [batches of rows](#post-apiv1tablestable_idrowsbatch), [rules](#get-apiv1tablestable_idrules), [members](#get-apiv1members), [webhooks](#get-apiv1webhooks)
- [MCP](#mcp)
- [Webhooks](#webhooks)
- [The command line](reference/command-line.md): the same API from a terminal

The examples use three shell variables: `DATUM` is the install's address
(such as `https://datum.example.com`), `TOKEN` an agent's token, and
`PAGE`, `TABLE`, `ROW`, `FIELD`, `TASK` ids, and `VIEW`, `BOARD`, `CALENDAR` and
`FORM` the ids of a grid, a board, a calendar and a form. Each example is
run by `test/integration/api_docs_test.rb` against a workspace like the one
shown: a table Orders with Name, Price (currency), Status (Open or Done)
and Due (a date), and rows Website (1200, Open, due 2026-11-10) and Brochure
(450.50, Done).

## Signing in: agents and tokens

A program acts as an **agent**: a member with a name and a role, added by a
person under **Agents** (on their Account page), or headless:

```sh
bin/datum agent add --name "Sync bot" --owner sam@example.com --role editor
```

which prints the new token. An agent's role is at most its owner's, and
falls with it: when the owner is demoted the agent's role is lowered, and
when the owner is deactivated so is the agent. Shares apply to an agent as
to a person: it sees a restricted page only if the page is shared with the
agent itself. Its changes and comments are logged as the agent's, marked
with its owner's name ("Sync bot (agent of Sam)").

An agent has one or more **tokens**. A token is shown once, when it is
made; datum keeps only a digest. Each has a name, an optional expiry, and
records when and from which address it was last used. Send it on every
request:

```
Authorization: Bearer datum_…
```

A token works only for `/api` and `/mcp`; a browser's session never works
there, and a token never signs in to the web. No token, an unknown one, a
revoked or expired one, or one whose agent (or the agent's owner) is
deactivated answers `401`:

```json
{ "error": { "status": 401, "message": "This API token does not work: it is unknown, revoked or expired, or its agent is deactivated.", "problems": [ … ] } }
```

Revoking a token, or deactivating its agent, stops it at once. Tokens never
appear in the log.

## Requests and answers

- **JSON in and out.** A body is a JSON object (`Content-Type:
  application/json`); a read takes its options in the query string.
- **The version** is in the path, `/api/v1`, and in every answer's
  `Datum-Api-Version: 1` header. A change that breaks a client will be
  `/api/v2`; v1 only gains fields.
- **Rate-limit headers.** Every authenticated `/api` and `/mcp` response
  carries IETF `RateLimit-Limit`, `RateLimit-Remaining`, and `RateLimit-Reset`
  headers (plus `Retry-After` on `429`).
- **One error shape**, with the sentences the web shows, a machine-readable
  `code`, and a `retryable` boolean; each problem names the field (by key) or
  the row (by its place in the request) when it is about one:

  ```json
  { "error": { "status": 422, "code": "validation_error", "retryable": false,
               "message": "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.",
               "problems": [ { "message": "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50.", "field": "f2" } ] } }
  ```

  | Status | When |
  |---|---|
  | 400 | The body is not JSON, or the request holds a null character |
  | 401 | No working token |
  | 404 | The page, table, row, field or task does not exist **or the agent may not see it** (never 403, so nothing reveals that a page exists), and any write a viewer agent may not make |
  | 409 | A conflict: the row changed since it was read ([Conflicts](#conflicts)), or an Idempotency-Key still being answered |
  | 413 | The body is larger than 20 MB |
  | 422 | Input of the wrong shape (a name the request does not take, text where a number goes, a list where an object goes), or a value or change refused |
  | 429 | Past the token's rate limit; `Retry-After` says how many seconds to wait |
  | 503 | The workspace is busy; `Retry-After: 1` |

  Bad input never answers 500 (`test/integration/api_fuzz_test.rb` sends
  every route wrong types).
- **Paging.** Every list answers `{ "data": [ … ], "total": n, "offset": n,
  "limit": n }` and takes `offset` (from 0) and `limit` (1 to 500, 100 when
  not given).

### Limits

| What | Limit |
|---|---|
| Requests per token | 600 a minute (`DATUM_API_RATE_LIMIT`, a whole number, sets it for the install) |
| A request's body | 20 MB |
| Items in a list | 500 (`limit`); `offset` up to 10,000,000 |
| Rows added in one request | 100 |
| Filters, sorts | 20 filters, 5 sorts |
| Page title | 255 characters; a field name 100 |
| Comment | 20,000 characters (100 KB) |
| Idempotency-Key | 255 characters, kept 24 hours |

## Fields and values

**Fields are named by key or by name** in every request: in `values`,
`expected`, `filter` and `sort`, `"f2"` and `"Price"` (any capitals) are the
same field. A key wins when a name looks like one. Answers give values by
key, with the table's fields (key, name and type) beside them, so both are
always there. A name that is no field of the table is refused (422).

**Values** in and out are each field type's JSON form:

| Type | Sent | Answered |
|---|---|---|
| text, long text, URL, email, phone | a string | a string |
| number, currency, percent | a number, or text as typed (`"1,234.50"`, `"$12"`, `"50%"`) | a number (percent: 50 means 50%) |
| checkbox | `true` or `false` | `true` or `false` |
| date | `"2026-11-29"`; with a time, ISO 8601 (`"2026-11-29T14:02:00Z"`; with no offset, a time in the workspace's time zone) | the same |
| single select | a choice's name (or its id) | the choice's id (`"opt_…"`; the table's fields list the names) |
| multi select | a list of names or ids | a list of ids |
| person | a member's id, or their name or email | a member's id |
| link | a list of row ids (replacing the list), `{ "add": [ids] }`, `{ "remove": [ids] }`, or titles as text | `{ "rows": [ { "id", "title" } ], "hidden": 0, "more": 0 }` (at most 20 rows, `more` counts the rest) |
| attachment | not sent through the API in v1 | a list of signed file ids |
| autonumber, created time, updated time | set by datum, refused | a number; ISO 8601 times |
| lookup, rollup, formula | worked out by datum, refused | the value (a lookup: a list), or `{ "error", "kind", "root" }` |

Blank is `null` (or the key left out). A value that comes from a table the
agent may not view (a link to it, a lookup or rollup through it, a formula
reading one) answers only how many there are, `{ "hidden": 2 }`, and
filtering or sorting by it is refused with a sentence that names the field,
never the other table (such a field lists no `operators` and is not
`sortable`).

## Conflicts

An update sends only the fields to change, so two programs changing
different fields of a row both keep theirs. To refuse a change if someone
changed the row since you read it, send its version as `If-Match` (every row
answers its `version`, and a row's own read and write send it as the
`ETag`); any edit of the row since then answers 409:

```json
{ "error": { "status": 409, "message": "Someone else changed this row since you read it. Read it again to see their change.", "problems": [ … ] } }
```

Or send `expected`, the values you read: a field you send with its value
unchanged is left alone, and one someone else changed first is a 409,
naming it, as in the grid ("Someone else changed Price while you were
editing. Reload to see their change."). Values datum works out again
(formulas, lookups, rollups) never change a row's version.

## Retrying a POST: Idempotency-Key

Send `Idempotency-Key: <any text up to 255 characters>` with a POST, and a
repeat of it within 24 hours answers with what the first made (the same
status, the same page, field, comment or rows; for a
[batch](#post-apiv1tablestable_idrowsbatch), the rows it changed and added,
what it saved and what it refused), with
`Idempotent-Replayed: true`, instead of adding a second row. What was made
is read again as the agent may see it now: datum keeps only the ids, never
the first answer's values, so a value the agent has lost access to since is
only a count, and a thing it may no longer see at all is 404. Keys belong
to the agent. The same key with a different request is refused (422); a
repeat while the first is still being answered gets 409. Refusals are not
kept, so a corrected retry with the same key goes through.

## Pages

### GET /api/v1/pages

The pages and tables the agent may see (never rows), ordered by parent and then position, with their parents. `parent_id` lists one page's children instead (`top` for the top level). A page shared with the agent under a page it may not see comes with `parent_id: null`.

```sh
curl -s "$DATUM/api/v1/pages?limit=2" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [
    {
      "id": 10,
      "kind": "page",
      "title": "Projects",
      "parent_id": null,
      "position": 0,
      "restricted": false,
      "trashed": false,
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z"
    },
    {
      "id": 11,
      "kind": "page",
      "title": "Handbook",
      "parent_id": null,
      "position": 1,
      "restricted": false,
      "trashed": false,
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z"
    }
  ],
  "total": 6,
  "offset": 0,
  "limit": 2
}
```

### GET /api/v1/pages/:id

One page (or table, or row) with its body as HTML and as text. A mention, a file and an embedded view each read as a short placeholder in brackets (`[@Sam]`, `[file: plan.pdf]`, `[view: Open orders of Orders]`, or `[a table you cannot see]`). A picture, video or sound on another site, which an older page may hold, reads as a sentence saying it is not shown.

```sh
curl -s "$DATUM/api/v1/pages/$PAGE" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 12,
    "kind": "page",
    "title": "Shop notes",
    "parent_id": null,
    "position": 4,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "body": {
      "html": "",
      "text": ""
    },
    "body_version": 0
  }
}
```

### POST /api/v1/pages

Adds a page, or a table with its primary field Name and its first view (`kind`: `page` or `table`), at the top level or under `parent_id`. Rows are added through [rows](#rows).

```sh
curl -s "$DATUM/api/v1/pages" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"title":"Suppliers","kind":"table"}'
```

`201`
```json
{
  "data": {
    "id": 13,
    "kind": "table",
    "title": "Suppliers",
    "parent_id": null,
    "position": 5,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "body": {
      "html": "",
      "text": ""
    },
    "body_version": 0
  }
}
```

### PATCH /api/v1/pages/:id

Renames (`title`) or moves (`parent_id`, `null` for the top level, and `before_id`: a sibling to land before, `"first"`, or none for last). A move that changes who can see the page is refused with the sentence that says how, until it is sent again with `"sharing_confirmed": true` (and `"switch_off_links": true` to switch off public links it would carry). A row's title is its Name; a row moves only within its table.

With `body` (markdown text, or `{ "markdown" }` or `{ "html" }`) and `body_version`, it also replaces the body, as [PUT …/body](#put-apiv1pagesidbody) does. A change is all or nothing: `body_version` is checked first, and a `409` for a stale one (or any other refusal) leaves the title and the place as they were. MCP's `update_page` is the same.

```sh
curl -s -X PATCH "$DATUM/api/v1/pages/$PAGE" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"title":"Site visits"}'
```

`200`
```json
{
  "data": {
    "id": 12,
    "kind": "page",
    "title": "Site visits",
    "parent_id": null,
    "position": 4,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "body": {
      "html": "",
      "text": ""
    },
    "body_version": 0
  }
}
```

### PUT /api/v1/pages/:id/body

Replaces a page's (or row's) body with Markdown (`markdown`) or sanitized HTML (`html`). Send `body_version` (or `If-Match`) for optimistic locking; a stale version answers `409`.

```sh
curl -s -X PUT "$DATUM/api/v1/pages/$PAGE/body" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"markdown":"# Notes\n\nReady for review.","body_version":0}'
```

`200`
```json
{
  "data": {
    "id": 12,
    "kind": "page",
    "title": "Shop notes",
    "parent_id": null,
    "position": 4,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "body": {
      "html": "<h1>Notes</h1>\n<p>Ready for review.</p>",
      "text": "Notes\nReady for review."
    },
    "body_version": 1
  }
}
```

### DELETE /api/v1/pages/:id

Moves a page, table or row to the trash, where it can be restored for 30 days. A page holding pages the agent may not change is refused.

```sh
curl -s -X DELETE "$DATUM/api/v1/pages/$PAGE" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 12,
    "kind": "page",
    "title": "Shop notes",
    "parent_id": null,
    "position": 4,
    "restricted": false,
    "trashed": true,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z"
  }
}
```

## Comments

### GET /api/v1/pages/:page_id/comments

A page's, table's or row's comments, oldest first. A deleted comment keeps its place with `"deleted": true` and no text.

```sh
curl -s "$DATUM/api/v1/pages/$ROW/comments" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [],
  "total": 0,
  "offset": 0,
  "limit": 100
}
```

### POST /api/v1/pages/:page_id/comments

Adds a comment in plain text (`text`; each line a paragraph). Any agent that may view the page may comment, a viewer too.

```sh
curl -s "$DATUM/api/v1/pages/$ROW/comments" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"text":"Booked for Monday."}'
```

`201`
```json
{
  "data": {
    "id": 1,
    "page_id": 14,
    "author": {
      "id": 15,
      "name": "Sync bot",
      "kind": "agent",
      "owner": {
        "id": 16,
        "name": "Eddie Editor"
      }
    },
    "text": "Booked for Monday.",
    "deleted": false,
    "created_at": "2026-11-30T03:14:02Z",
    "edited_at": null
  }
}
```

## Tables and fields

### GET /api/v1/tables/:id

A table with its fields (key, name, type, options, and the filter `operators` each takes) and its views: grids, forms, boards (grouped by a single select, with `card_fields`) and calendars (`date_field`, `end_date_field`). Any of them can be read through with `view=` on the rows.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 17,
    "kind": "table",
    "title": "Orders",
    "parent_id": null,
    "position": 3,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "fields": [
      {
        "id": 1,
        "key": "f1",
        "name": "Name",
        "type": "text",
        "position": 0,
        "primary": true,
        "options": {},
        "computed": false,
        "system": false,
        "operators": [
          "contains",
          "does_not_contain",
          "is",
          "is_not",
          "is_empty",
          "is_not_empty"
        ],
        "sortable": true,
        "table_id": 17
      },
      {
        "id": 2,
        "key": "f2",
        "name": "Price",
        "type": "currency",
        "position": 1,
        "primary": false,
        "options": {
          "decimals": 2,
          "symbol": "$"
        },
        "computed": false,
        "system": false,
        "operators": [
          "=",
          "!=",
          "<",
          "<=",
          ">",
          ">=",
          "is_empty",
          "is_not_empty"
        ],
        "sortable": true,
        "table_id": 17
      },
      {
        "id": 3,
        "key": "f3",
        "name": "Status",
        "type": "single_select",
        "position": 2,
        "primary": false,
        "options": {
          "choices": [
            {
              "id": "opt_2pgziz4nta",
              "name": "Open"
            },
            {
              "id": "opt_b5pagccadi",
              "name": "Done"
            }
          ]
        },
        "computed": false,
        "system": false,
        "operators": [
          "is",
          "is_not",
          "is_any_of",
          "is_none_of",
          "is_empty",
          "is_not_empty"
        ],
        "sortable": true,
        "table_id": 17
      }
    ],
    "views": [
      {
        "id": 1,
        "name": "All rows",
        "layout": "grid",
        "position": 0,
        "filters": [],
        "sorts": [],
        "group_by": null,
        "hidden_fields": [],
        "field_order": [],
        "form_link": false,
        "public_link": false
      }
    ]
  }
}
```

### POST /api/v1/tables/:table_id/duplicate

Duplicates a table beside it, as **⋯ → Duplicate table…** does, for a token that may edit the table and the page it is in. Takes `name` (default "Copy of" and the table's name), `include_rows` (default `false`) and `copy_links` (default `true`). The copy has the table's fields, choices, formulas, lookups, rollups and views; never its rules, webhooks, comments, history, public link or form links. A table restricted on itself gives the copy the same members at the same levels; one that inherits a restriction from a page above keeps it, as the copy sits beside it.

A link to the table itself links the copy to itself. A link to another table is kept, and that table gains a link field to the copy (its partner, named as for a new link field), only when the token may change it; `copy_links: false` leaves out every link to another table and the lookups and rollups that read through them. A view filter that names rows of the table itself (`has_any_of` or `has_none_of` on a link to itself) names the copied rows once they are in; without rows it is left out. `left_out` names the fields the copy does not have, and each filter, sort or grouping a copied view goes without because it named one of them ("the filter on Client in Open jobs").

With `include_rows`, the answer comes at once with `task`, and the rows are copied in the background, in order, with their links and files (the copy shares each stored file): `rows` is how many. Each copied row is one `row.created` event (`GET /api/v1/events`) and one webhook delivery, as an import's rows are, with its values except links to the table itself, which are filled in afterwards and not reported; the rows of other tables that gain a link to the copied rows are not reported either. A person field keeps the member the source row names, even one deactivated since; a link keeps the linked rows that are not in the trash. A value the copy could not take is left out and counted: once done, the task's `message` says so ("Copied 40 rows into Orders 2027. 3 values could not be copied: 2 in Client, 1 in Lead."). Copying notifies nobody. [Read the task](#get-apiv1tasksid) to see how far the copy is; a repeat with the same Idempotency-Key answers with the copy and no `task`. The answer below is shortened: `fields` and `views` are as in `GET /api/v1/tables/:id`.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/duplicate" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Orders 2027","include_rows":true}'
```

`201`
```json
{
  "data": {
    "id": 31,
    "kind": "table",
    "title": "Orders 2027",
    "parent_id": null,
    "position": 4,
    "restricted": false,
    "trashed": false,
    "created_at": "2026-12-21T22:32:49Z",
    "updated_at": "2026-12-21T22:32:49Z",
    "fields": [
      {
        "id": 21,
        "key": "f21",
        "name": "Name",
        "type": "text",
        "position": 0,
        "primary": true,
        "options": {},
        "computed": false,
        "system": false,
        "operators": [
          "contains",
          "does_not_contain",
          "is",
          "is_not",
          "is_empty",
          "is_not_empty"
        ],
        "sortable": true,
        "table_id": 31
      }
    ],
    "views": [
      {
        "id": 9,
        "name": "All rows",
        "layout": "grid",
        "position": 0,
        "filters": [],
        "sorts": [],
        "group_by": null,
        "hidden_fields": [],
        "field_order": [],
        "card_fields": [],
        "date_field": null,
        "end_date_field": null
      }
    ]
  },
  "left_out": [],
  "task": {
    "id": 1,
    "kind": "duplicate",
    "state": "queued",
    "done": 0,
    "total": 2,
    "count": 0,
    "message": null,
    "by": 12,
    "rows": 2
  }
}
```

### POST /api/v1/tables/:table_id/fields

Adds a field: `name`, `type` (one of `text long_text number currency percent checkbox date single_select multi_select person url email phone attachment autonumber created_time updated_time link lookup rollup formula`) and `options` as the type takes them: `decimals`; `symbol` (currency); `include_time` (date); `choices` (a list of names, for a select); `table` and `many` (a link); `link`, `field` and, for a rollup, `function` (sum, average, min, max, count, count_filled); `formula` (a formula field, with field names in braces: `{Price} * 2`).

A link also makes its partner, a link field on the other table, named after this one. If some member who may view the other table may not view this one (this one is restricted), the partner is named `Linked rows` instead, numbered when that name is taken. A table restricted after its link was made leaves the partner's name as it is; `PATCH` renames it. The partner's `options.table` is this table's id either way.

A new field is hidden in every grid view of the table that has a [public
link](#post-apiv1viewsview_idpublic_link), so no link starts showing it
unasked; the answer then says so in `notices`, a list of sentences beside
`data` ("Start is hidden in Open jobs, which has a public link.").

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/fields" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Start","type":"date"}'
```

`201`
```json
{
  "data": {
    "id": 5,
    "key": "f5",
    "name": "Start",
    "type": "date",
    "position": 4,
    "primary": false,
    "options": {
      "include_time": false
    },
    "computed": false,
    "system": false,
    "operators": [
      "=",
      "!=",
      "<",
      "<=",
      ">",
      ">=",
      "is_empty",
      "is_not_empty"
    ],
    "sortable": true,
    "table_id": 17
  }
}
```

### PATCH /api/v1/fields/:id

Changes a field: any of `name`; a select's choices, with `add_choices` or `choices`; `options` (a link, lookup, rollup or formula); `type` (retyped, converting every value, blanking those that will not convert). The choices change first; a refusal of them changes nothing.

- `add_choices` adds choices after the others: names, or `{ "name", "color" }`. Nothing else changes, so no row loses its value: use it to add a board column. A name the field already has (ignoring capitals and however its accents are encoded) is left alone and listed in the answer's `skipped`, with a sentence; it is not an error.
- `choices` is the whole list: a name the field already has keeps that choice and its id; any other name is added; `{ "id", "name" }` keeps or renames one. A list that leaves out a choice the field has is refused with 422 and changes nothing, naming each choice it would remove and how many rows have it. With `"remove_choices": true` the choices left out are removed, and every row that had one loses it.
- `add_choices` and `choices` together are refused.

A change that drops part of what a view with a public link is drawn by (a
choice its filter names, a field it filters, groups or places rows by) switches
that link off. The answer, and `DELETE`'s, then carries `notices`: "The public
link on Open orders is switched off: its filter on Status no longer applies.
Make a new link when the view is right."

Each choice of a select also has a `color`, one of `gray red orange yellow green blue purple pink`, sent on every field read (here, in `GET /api/v1/tables/:id` and in MCP's `read_table`; a choice saved without one reads as `gray`). Writing, a choice may give `{ "name", "color" }` or `{ "id", "name", "color" }`; any other color is refused with 422. A choice that names no color keeps the one it has, and a new one takes the color the field uses least, in that order. Renaming keeps the color. Row values do not change: they hold choice ids, and CSV exports hold names only.

Formulas compare a select's value with a choice's name, so renaming a choice also rewrites, in the same change, every formula of the table that compares the field itself with the old name as text (`IF({Stage} = "Won", …)` becomes `IF({Stage} = "Closed won", …)`; so do `"Won" != {Stage}` and a case of `SWITCH({Stage}, …)`). Formulas on other tables that read the field through a lookup are rewritten too. The answer then has `updated_formulas`, the names of those formula fields (one on another table as "Deal won in Tasks"), beside `data`; it is left out when no formula changed. A formula on a table the token's member cannot see is rewritten all the same but not named: `updated_formulas_hidden` counts those. A text compared with something worked out from the field (`LEFT({Stage}, 3) = "Won"`) or written anywhere else (a result of `IF`) is left as written; a formula that reads the field in such another way, whose result may change with the new name, is named in `formulas_to_check` (and counted in `formulas_to_check_hidden` on tables the member cannot see), left out when there is none. MCP's `update_field` answers the same.

```sh
curl -s -X PATCH "$DATUM/api/v1/fields/$FIELD" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"name":"Stage","add_choices":["On hold",{"name":"Blocked","color":"red"},"open"]}'
```

`200`
```json
{
  "data": {
    "id": 3,
    "key": "f3",
    "name": "Stage",
    "type": "single_select",
    "position": 2,
    "primary": false,
    "options": {
      "choices": [
        { "id": "opt_2pgziz4nta", "name": "Open", "color": "gray" },
        { "id": "opt_b5pagccadi", "name": "Done", "color": "red" },
        { "id": "opt_jldsqsodv9", "name": "On hold", "color": "orange" },
        { "id": "opt_eiutaxvfxo", "name": "Blocked", "color": "red" }
      ]
    },
    "computed": false,
    "system": false,
    "operators": ["is", "is_not", "is_any_of", "is_none_of", "is_empty", "is_not_empty"],
    "sortable": true,
    "table_id": 17
  },
  "skipped": [
    { "name": "open", "message": "Stage already has a choice called Open." }
  ]
}
```

A `choices` list that leaves choices out, without `remove_choices`:

`422`
```json
{
  "error": {
    "status": 422,
    "code": "validation_error",
    "retryable": false,
    "message": "This would remove Done (1 row), On hold (no rows), and Blocked (no rows). Send remove_choices: true to remove them, or use add_choices to add without sending the list.",
    "problems": [
      { "message": "This would remove Done (1 row), On hold (no rows), and Blocked (no rows). Send remove_choices: true to remove them, or use add_choices to add without sending the list." }
    ]
  }
}
```

### DELETE /api/v1/fields/:id

Deletes a field and its values in every row (logged). The primary field is never deleted.

```sh
curl -s -X DELETE "$DATUM/api/v1/fields/$FIELD" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 3,
    "key": "f3",
    "deleted": true
  }
}
```

## Background tasks

Work too big for one request is finished in the background, a chunk at a
time. The answer that started it then has `task` beside its `data`, saying
where the work was as the answer was made:

- `POST /api/v1/tables/:table_id/duplicate` with `include_rows` (its `task`
  also has `rows`, how many rows are copied);
- adding, changing or deleting a field, when that works out a lookup, rollup
  or formula again on a table of more than 500 rows;
- changing a row (`PATCH /api/v1/rows/:id` or `POST …/rows/batch`) by more
  than 500 links in one cell: 500 are made at once and the rest by the task;
- changing a row or moving one to the trash (in a batch's `trash` too), when
  more than 300 rows linked to it must be worked out again: 300 are done at
  once and the rest by the task. A batch's `rows` do up to 500 at once; past
  that the task does all of them;
- any other change to rows that reaches many linked rows, such as a batch's
  `add`.

An answer without `task` left nothing for later that the token may read. When
one change starts several tasks (a field read by lookups on another large
table), `task` is the first and `tasks` lists them all. A repeat answered from
an Idempotency-Key has no `task`. A task on a table the
token may not view is not named. MCP's tools answer the same.

A refused change may already have applied an earlier part: `PATCH
/api/v1/fields/:id` saves a field's choices before it renames it, say. The
error answer then has `task` (and `tasks`) beside `error`, naming what that
part started. A `503` (the workspace is busy) or `507` (its disk is full)
part-way does not name one.

### GET /api/v1/tasks/:id

Where a background task has got. Anyone who may view the task's table now may
read it, whoever started it, and having started it gives no right to it. An
id that does not exist, one that is not a number, and a task on a table the
token may not view or that is in the trash all answer the same `404`: "There
is no such task, or you do not have access to it." (An address that is not
valid text is a `400`, on every route.) A task can be read for as long as its
table exists.

| Key | Is |
|---|---|
| `id` | The task's id |
| `kind` | `duplicate`, `recalculate` or `link` for work the API starts; `clear`, `bulk_edit`, `bulk_trash` or `import` for work started in the browser |
| `state` | `queued` (not begun, or waiting to go on), `running`, `done`, or `stopped` (it could not go on: its member lost access, or it failed five times) |
| `done`, `total` | How much of the work is behind it: rows, or links for `link`. A copy of a table that links to itself goes over its linked rows a second time, and `total` counts them again |
| `count` | How much it changed: rows copied, values cleared, links changed (added or removed) |
| `message` | A sentence, or `null`. A finished copy says what it could not take ("Copied 600 rows into Orders 2027. 9 values could not be copied: 9 in Client."); a stopped task says how far it got |
| `by` | The id of the member or agent who started it |

Read it every 2 to 5 seconds until `state` is `done` or `stopped`; each read
counts towards the token's rate limit. Events are not needed to follow a
task, and none marks its end. A task left `queued` or `running` for a minute
with no progress, and with no job at work on it, is taken to be lost: its
process ended, or it is waiting to try again after a failure. Reading it queues
it again from where it was, as the browser's own read does. Reading a `done` or
`stopped` task changes nothing, and a stopped task does not go on by itself: a
stopped copy is continued from the browser, with **Copy the rest**.

```sh
curl -s "$DATUM/api/v1/tasks/$TASK" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 1,
    "kind": "duplicate",
    "state": "running",
    "done": 200,
    "total": 600,
    "count": 200,
    "message": null,
    "by": 12
  }
}
```

## Rows

### GET /api/v1/tables/:table_id/rows

A table's rows. `filter` is a list of `{ "field", "op", "value" }` (an operator the field takes; JSON text in a query string), all of which a row must match; an item may instead be `{ "any": [filters] }`, matched when any one of its filters is (one level deep; every filter counts towards the 20). A person field takes `"me"`: the person the agent works for (its owner, as [GET /api/v1/me](#get-apiv1me) says), so an agent reading its person's "My deals" view gets what they get; an agent whose person has gone is "me" itself. Only "me" changes: the agent's role, what it may see and the name on its changes stay its own. A date, created time or updated time takes `within` with `today`, `yesterday`, `tomorrow`, `this_week`, `past_7_days`, `next_7_days`, `this_month` or `overdue`, on the workspace's clock. A link takes `has_any_of` or `has_none_of` with a list of row ids, only when the token may view the linked table; `sort` is a list of `{ "field", "direction" }`, or `Price,-Name` (a minus for highest first). `view` uses a saved view's filters and sorts: given filters are added to its own, a given sort replaces its own. Ties keep the table's order; blanks sort last. `summaries=true` adds `summaries`: each field's total over every row matched (not only this page), `{ "fn", "value" }` by field key, worked out as the grid's summary bar does: the view's choice for the field, or the field's default (`count` for the primary field, `sum` for numbers, `none` otherwise). A field whose values the token may not see has none.

```sh
curl -s -G "$DATUM/api/v1/tables/$TABLE/rows" -H "Authorization: Bearer $TOKEN" --data-urlencode 'filter=[{"field":"Status","op":"is","value":"Open"}]' --data-urlencode 'sort=-Price' --data-urlencode 'limit=50'
```

`200`
```json
{
  "data": [
    {
      "id": 14,
      "title": "Website",
      "position": 0,
      "values": {
        "f1": "Website",
        "f2": 1200,
        "f3": "opt_2pgziz4nta"
      },
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z",
      "table_id": 17,
      "version": "1796008442242829"
    }
  ],
  "total": 1,
  "offset": 0,
  "limit": 50,
  "fields": [
    {
      "key": "f1",
      "name": "Name",
      "type": "text"
    },
    {
      "key": "f2",
      "name": "Price",
      "type": "currency"
    },
    {
      "key": "f3",
      "name": "Status",
      "type": "single_select"
    }
  ]
}
```

### POST /api/v1/tables/:table_id/rows

Adds a row (`values`), or up to 100 (`rows`: a list of `{ "values" }`), all or none: a refused value refuses them all, each problem naming its row's place in the list as `index` (from 0), with `field` when it is about one value. Fields left out stay blank.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/rows" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -H "Idempotency-Key: flyers-2026-11-29" -d '{"values":{"Name":"Flyers","Price":12.5,"Status":"Open"}}'
```

`201`
```json
{
  "data": {
    "id": 13,
    "title": "Flyers",
    "position": 2,
    "values": {
      "f1": "Flyers",
      "f2": 12.5,
      "f3": "opt_2pgziz4nta"
    },
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "table_id": 17,
    "version": "1796008442600692"
  },
  "fields": [
    {
      "key": "f1",
      "name": "Name",
      "type": "text"
    },
    {
      "key": "f2",
      "name": "Price",
      "type": "currency"
    },
    {
      "key": "f3",
      "name": "Status",
      "type": "single_select"
    }
  ]
}
```

### GET /api/v1/rows/:id

One row, with its version.

```sh
curl -s "$DATUM/api/v1/rows/$ROW" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 14,
    "title": "Website",
    "position": 0,
    "values": {
      "f1": "Website",
      "f2": 1200,
      "f3": "opt_2pgziz4nta"
    },
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "table_id": 17,
    "version": "1796008442242829"
  },
  "fields": [
    {
      "key": "f1",
      "name": "Name",
      "type": "text"
    },
    {
      "key": "f2",
      "name": "Price",
      "type": "currency"
    },
    {
      "key": "f3",
      "name": "Status",
      "type": "single_select"
    }
  ]
}
```

### PATCH /api/v1/rows/:id

Changes the values sent and nothing else. `expected` or `If-Match` make a change someone else made first a 409 ([Conflicts](#conflicts)).

```sh
curl -s -X PATCH "$DATUM/api/v1/rows/$ROW" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"values":{"Price":1300},"expected":{"Price":1200}}'
```

`200`
```json
{
  "data": {
    "id": 14,
    "title": "Website",
    "position": 0,
    "values": {
      "f1": "Website",
      "f2": 1300,
      "f3": "opt_2pgziz4nta"
    },
    "created_at": "2026-11-30T03:14:02Z",
    "updated_at": "2026-11-30T03:14:02Z",
    "table_id": 17,
    "version": "1796008442623599"
  },
  "fields": [
    {
      "key": "f1",
      "name": "Name",
      "type": "text"
    },
    {
      "key": "f2",
      "name": "Price",
      "type": "currency"
    },
    {
      "key": "f3",
      "name": "Status",
      "type": "single_select"
    }
  ]
}
```

### DELETE /api/v1/rows/:id

Moves a row to the trash.

```sh
curl -s -X DELETE "$DATUM/api/v1/rows/$ROW" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 14,
    "trashed": true
  }
}
```

## Views

Added in M15. A table's saved views: grids, boards, calendars and forms,
through the same object as the web's view controls. Wherever a setting
names a field (`filters`, `sorts`, `group_by`, `hidden_fields`,
`field_order`, `card_fields`, `date_field`, `end_date_field`, `summaries`,
`field_widths`, a form's `field`), it takes a key or a name; answers name
fields by key. A viewer agent may read views and their rows but not change
them (404).

The settings a person changes in the grid and on a board are here too,
checked as the app checks them:

| Setting | What it is |
|---|---|
| `row_height` | a grid's rows: `compact`, `medium` or `tall` |
| `summaries` | the total under each column, `{ field: function }`: `count`, `filled`, `empty` for any field; `sum`, `avg`, `min`, `max` for a number; `checked`, `unchecked`, `percent_checked` for a checkbox; `none` for no total. Added to the view's own; `null` puts a field back to its default. A function the field's type does not take is refused |
| `frozen_fields` | how many fields stay in place on the left as the grid scrolls, 1 to 10 |
| `field_widths` | column widths in pixels, `{ field: 60 to 800 }`, added to the view's own; `null` takes a width away |
| `hidden_columns`, `collapsed_columns` | a board's columns to hide or show narrow, the whole list: each a choice's name or id, or `"none"` for the rows with no value. Answers give choice ids. Only a board takes them |

### POST /api/v1/tables/:table_id/views

Adds a view. `layout` is `grid` (when not given), `board`, `calendar` or
`form`, fixed from then on; `name` is made up when not given. A board groups
by a single select (`group_by`, its first when not given); a calendar places
rows by a date (`date_field`, its first when not given, and optionally
`end_date_field`). A form's settings are changed one at a time with
[PATCH](#patch-apiv1viewsid).

```sh
curl -s -X POST "$DATUM/api/v1/tables/$TABLE/views" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"layout":"board","name":"Orders by status","group_by":{"field":"Status"},"card_fields":["Price"],"collapsed_columns":["Done"]}'
```

`201`
```json
{
  "data": {
    "id": 21,
    "name": "Orders by status",
    "layout": "board",
    "position": 1,
    "filters": [],
    "sorts": [],
    "group_by": { "field": "f3" },
    "hidden_fields": [],
    "field_order": [],
    "field_widths": {},
    "summaries": {},
    "frozen_fields": 1,
    "row_height": "compact",
    "card_fields": ["f2"],
    "hidden_columns": [],
    "collapsed_columns": ["opt_b5pagccadi"],
    "date_field": null,
    "end_date_field": null,
    "form_link": false,
    "public_link": false
  }
}
```

### GET /api/v1/views/:id

One view's settings, for a form whether its public link is on
(`form_link`), and for any other view whether it is shared by a public
link (`public_link`).

```sh
curl -s "$DATUM/api/v1/views/$VIEW" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 20,
    "name": "All rows",
    "layout": "grid",
    "position": 0,
    "filters": [],
    "sorts": [],
    "group_by": null,
    "hidden_fields": [],
    "field_order": [],
    "field_widths": {},
    "summaries": {},
    "frozen_fields": 1,
    "row_height": "compact",
    "card_fields": [],
    "hidden_columns": [],
    "collapsed_columns": [],
    "date_field": null,
    "end_date_field": null,
    "form_link": false,
    "public_link": false
  }
}
```

### PATCH /api/v1/views/:id

Changes any of a view's settings but its layout. `filters` and `sorts`
replace the view's own; `summaries` and `field_widths` are added to its
own. A form takes `form`, one change at a time: `title`, `intro` and
`message` (the text after sending), or `field`, one field's `label`,
`help`, `required` and `shown`. A change that leaves a view with a public
link one that could not be shared now (it sorts by a person field, for
example) switches the link off, and the answer says so in `notices`.

On a view with a public link, a change anyone with the link would see (a
field shown or hidden, or a change to which rows it shows or how: filters,
sorts, grouping, a board's columns, a calendar's dates) is refused, with
status `422` and changing nothing: "This view has a public link: anyone with it will
see this change. Send confirm_public: true to save it." Ask the person,
then send the same change with `"confirm_public": true`. A change the link
does not show (a new name, a width, a row height, totals) needs nothing.
MCP's `update_view` takes `confirm_public` the same way.

```sh
curl -s -X PATCH "$DATUM/api/v1/views/$VIEW" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" \
  -d '{"name":"Open orders","filters":[{"field":"Status","op":"is","value":"Open"}],"sorts":[{"field":"Price","direction":"desc"}],"row_height":"tall","summaries":{"Price":"avg"},"frozen_fields":2,"field_widths":{"Name":240}}'
```

`200`
```json
{
  "data": {
    "id": 20,
    "name": "Open orders",
    "layout": "grid",
    "position": 0,
    "filters": [{ "field": "f3", "op": "is", "value": "Open" }],
    "sorts": [{ "field": "f2", "direction": "desc" }],
    "group_by": null,
    "hidden_fields": [],
    "field_order": [],
    "field_widths": { "f1": 240 },
    "summaries": { "f2": "avg" },
    "frozen_fields": 2,
    "row_height": "tall",
    "card_fields": [],
    "hidden_columns": [],
    "collapsed_columns": [],
    "date_field": null,
    "end_date_field": null,
    "form_link": false,
    "public_link": false
  }
}
```

### DELETE /api/v1/views/:id

Deletes a view. A table always keeps one.

```sh
curl -s -X DELETE "$DATUM/api/v1/views/$BOARD" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 21,
    "deleted": true
  }
}
```

### GET /api/v1/views/:view_id/board

A board's columns, one per choice and one for rows with none, each with its
count and its first cards (rows, as [rows](#rows) answers them). A hidden
column has no cards.

```sh
curl -s "$DATUM/api/v1/views/$BOARD/board" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "view": { "id": 21, "name": "Orders by status", "layout": "board" },
    "field": "f3",
    "columns": [
      { "id": "opt_open", "name": "Open", "count": 1, "hidden": false, "collapsed": false, "rows": [{ "id": 14, "title": "Website" }] },
      { "id": "opt_done", "name": "Done", "count": 1, "hidden": false, "collapsed": false, "rows": [{ "id": 15, "title": "Brochure" }] },
      { "id": "none", "name": "No value", "count": 0, "hidden": false, "collapsed": false, "rows": [] }
    ]
  }
}
```

### GET /api/v1/views/:view_id/calendar

A calendar's rows dated from `from` (included) to `to` (not included), in
date order, paged like every list.

```sh
curl -s -G "$DATUM/api/v1/views/$CALENDAR/calendar" -H "Authorization: Bearer $TOKEN" --data-urlencode 'from=2026-11-01' --data-urlencode 'to=2026-12-01'
```

`200`
```json
{
  "data": [{ "id": 14, "title": "Website", "values": { "f4": "2026-11-10" } }],
  "total": 1,
  "offset": 0,
  "limit": 100,
  "fields": [{ "key": "f4", "name": "Due", "type": "date" }]
}
```

### GET /api/v1/views/:view_id/export

The view's rows as a CSV file, as the web's export: its filters, sorts and
visible fields, UTF-8 with a byte order mark, and a value that starts with
`=`, `+`, `-` or `@` written with a `'` in front so a spreadsheet does not
run it.

```sh
curl -s "$DATUM/api/v1/views/$VIEW/export" -H "Authorization: Bearer $TOKEN"
```

`200`
```csv
Name,Price,Status,Due
Website,1200.00,Open,2026-11-10
Brochure,450.50,Done,
```

### GET /api/v1/views/:view_id/rows

A view's rows, in its filters and sorts, as
[GET /api/v1/tables/:table_id/rows](#get-apiv1tablestable_idrows) answers
them with `view`: `filter` adds to its filters and `sort` replaces its
sorts, and `summaries=true` adds its column totals, as its summary bar
shows them (`{ "fn", "value" }` by field key, over every row it matches).
A field whose values the token may not see has no total.

```sh
curl -s -G "$DATUM/api/v1/views/$VIEW/rows" -H "Authorization: Bearer $TOKEN" --data-urlencode 'summaries=true' --data-urlencode 'limit=50'
```

`200`
```json
{
  "data": [
    {
      "id": 14,
      "title": "Website",
      "position": 0,
      "values": { "f1": "Website", "f2": 1200, "f3": "opt_2pgziz4nta" },
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z",
      "table_id": 17,
      "version": "1796008442242829"
    }
  ],
  "total": 1,
  "offset": 0,
  "limit": 50,
  "fields": [
    { "key": "f1", "name": "Name", "type": "text" },
    { "key": "f2", "name": "Price", "type": "currency" },
    { "key": "f3", "name": "Status", "type": "single_select" }
  ],
  "summaries": {
    "f1": { "fn": "count", "value": 1 },
    "f2": { "fn": "avg", "value": 1200 },
    "f3": { "fn": "none", "value": null }
  }
}
```

### POST /api/v1/views/:view_id/form_link

Switches on a form's public link, or makes a new one (the old one stops
working). The link is in this answer only: datum keeps its digest, not the
link. Anyone holding it can send the form, signed out.

```sh
curl -s -X POST "$DATUM/api/v1/views/$FORM/form_link" -H "Authorization: Bearer $TOKEN"
```

`201`
```json
{
  "data": {
    "id": 22,
    "form_link": true,
    "url": "https://datum.example.com/public/form?token=Jx8kq2..."
  }
}
```

### DELETE /api/v1/views/:view_id/form_link

Switches a form's public link off; it opens nothing from then on.

```sh
curl -s -X DELETE "$DATUM/api/v1/views/$FORM/form_link" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 22,
    "form_link": false
  }
}
```

### POST /api/v1/views/:view_id/public_link

Shares a view (not a form) by a public link, or makes a new one (the view's
old link stops working). Anyone holding it can read that view signed out:
its fields in its order and the rows its filter keeps, in its layout, and
nothing else of the table. Person fields are left out, and so is any field
worked out from a table the agent may not view. The link is in this answer
only: datum keeps its digest, not the link. A view that groups or places
rows by a person field, or uses a field from a table the agent may not
view, is refused (`422`) with a sentence saying why. A viewer's agent, which
may read the view but not share it, gets `404` with "Only someone who may
edit this table can share its views."; so does switching the link off.

With `{"restore": true}` it instead switches back on the link datum
switched off (after a field change, say), at the same address: the view
must be shareable now, and it must be the newest link made for the view:
a link a member switched off stays off, and so does one a newer link
replaced, even once that one is off. The answer then has no `url`, since the link was
shown once when it was made: `{"data": {"id": 20, "public_link": true,
"restored": true}}`.

```sh
curl -s -X POST "$DATUM/api/v1/views/$VIEW/public_link" -H "Authorization: Bearer $TOKEN"
```

`201`
```json
{
  "data": {
    "id": 20,
    "public_link": true,
    "url": "https://datum.example.com/public/views/20?token=Qm4vT9..."
  }
}
```

### DELETE /api/v1/views/:view_id/public_link

Switches a view's public link off; it opens nothing from then on.

```sh
curl -s -X DELETE "$DATUM/api/v1/views/$VIEW/public_link" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 20,
    "public_link": false
  }
}
```

## Search

### GET /api/v1/search

Searches the page titles, page bodies and row values the agent may see for
the words in `q` (at most 500 characters): every word must match, the last
as the start of a word, ignoring capitals and accents. It is the web's
search (M13): what the agent may not see is neither listed nor counted.
The list holds the pages and tables found, title matches first, then the
rows, each with its table; `group` (`pages` or `rows`) lists one of them.
`offset` and `limit` page through the list as everywhere, but `limit` is at
most 50 (50 when not given). Each item's `snippet` is plain text around the
first word found (`field` names the row value it came from), or null when
only the title matched. A row's linked, looked-up, rolled-up and formula
values are not searched.

```sh
curl -s -G "$DATUM/api/v1/search" -H "Authorization: Bearer $TOKEN" --data-urlencode "q=website"
```

`200`
```json
{
  "data": [
    {
      "kind": "row",
      "id": 21,
      "title": "Website",
      "table": { "id": 20, "title": "Orders" },
      "field": null,
      "snippet": null
    }
  ],
  "total": 1,
  "offset": 0,
  "limit": 50
}
```

## MCP

datum is an MCP server at `POST /mcp`: the Model Context Protocol's
streamable HTTP transport, one JSON-RPC 2.0 message per request, answered
as `application/json` (protocol versions 2025-06-18, 2025-03-26 and
2024-11-05). It keeps no session and sends nothing unasked, so `GET` and
`DELETE` answer 405. It signs in with the same agent tokens as the API, and
counts against the same rate limit; a request carrying an `Origin` of
another site is refused (403). An MCP client is set up with the URL and
the header:

```json
{ "url": "https://datum.example.com/mcp", "headers": { "Authorization": "Bearer datum_…" } }
```

`initialize`, `notifications/initialized` (202, no body), `ping`,
`tools/list`, `tools/call`, `resources/list`, `resources/templates/list`,
`resources/read`, `prompts/list` and `prompts/get` are answered. The tools
call the same objects as the API, so each does what its endpoint does, with
the same access and the same sentences. A person field's `"me"` in a
filter is the person the agent works for (`read_me` says who). This list is
written from the server's own (`bin/rails docs:mcp`), and a test fails when
the two differ:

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

`tools/list` gives each tool's input schema. A tool's answer is its
endpoint's JSON, as text and as `structuredContent`; a refusal is a tool
result with `"isError": true` and the sentence, so the model can correct
itself. An unknown method or tool is a JSON-RPC error.

### POST /mcp

Calls a tool: here, read_row. The answer is the same JSON as GET /api/v1/rows/:id.

```sh
curl -s "$DATUM/mcp" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"read_row","arguments":{"id":'"$ROW"'}}}'
```

`200`
```json
{
  "jsonrpc": "2.0",
  "id": 1,
  "result": {
    "content": [
      {
        "type": "text",
        "text": "{\"data\":{\"id\":14,\"title\":\"Website\",\"position\":0,\"values\":{\"f1\":\"Website\",\"f2\":1200,\"f3\":\"opt_2pgziz4nta\"},\"created_at\":\"2026-11-30T03:14:02Z\",\"updated_at\":\"2026-11-30T03:14:02Z\",\"table_id\":17,\"version\":\"1796008442242829\"},\"fields\":[{\"key\":\"f1\",\"name\":\"Name\",\"type\":\"text\"},{\"key\":\"f2\",\"name\":\"Price\",\"type\":\"currency\"},{\"key\":\"f3\",\"name\":\"Status\",\"type\":\"single_select\"}]}"
      }
    ],
    "structuredContent": {
      "data": {
        "id": 14,
        "title": "Website",
        "position": 0,
        "values": {
          "f1": "Website",
          "f2": 1200,
          "f3": "opt_2pgziz4nta"
        },
        "created_at": "2026-11-30T03:14:02Z",
        "updated_at": "2026-11-30T03:14:02Z",
        "table_id": 17,
        "version": "1796008442242829"
      },
      "fields": [
        {
          "key": "f1",
          "name": "Name",
          "type": "text"
        },
        {
          "key": "f2",
          "name": "Price",
          "type": "currency"
        },
        {
          "key": "f3",
          "name": "Status",
          "type": "single_select"
        }
      ]
    },
    "isError": false
  }
}
```


## Discovery, Events, Batch Rows, Rules, Members & Webhooks API

Public zero-PII discovery endpoints (toggleable via `DATUM_DISCOVERY=0`):
`GET /llms.txt` and `GET /.well-known/datum.json`.

### GET /api/v1/skill.md

Dynamic, Access-scoped workspace handbook listing visible tables, field keys, choices, filter operators, views, and copy-paste examples.

```sh
curl -s "$DATUM/api/v1/skill.md" -H "Authorization: Bearer $TOKEN"
```

`200`

### GET /api/v1/openapi.json

Generated OpenAPI 3.1.0 schema covering every `/api/v1` route.

```sh
curl -s "$DATUM/api/v1/openapi.json" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "openapi": "3.1.0",
  "info": {
    "title": "datum API",
    "version": "0.7.2"
  },
  "paths": {}
}
```

### GET /api/v1/events

Pull event feed for NAT-bound agents and poll triggers (`after`, `limit`, `kind`, `table_id`, `generation`). Events are Access-filtered and redacted at read time; retained for 30 days.

```sh
curl -s "$DATUM/api/v1/events?after=0&limit=50" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [],
  "after": 0,
  "next_after": 0,
  "has_more": false,
  "limit": 50,
  "oldest_available": null,
  "generation": "8f14e45fceea167a5a36dedd4bea2543",
  "started_over": false
}
```

Send `next_after` as `after` on the next poll. It is the last event looked
at, shown or not, so it moves past events the agent may not see or did not
ask for (`kind`, `table_id`) and a poll never reads the same events twice.
`has_more` is `true` when there is more to read now: poll again at once.
`oldest_available` is the oldest event still kept (`null` when there is
none). If `after` is below `oldest_available - 1`, events the agent never
read were removed: read the tables it keeps a copy of again, then go on
from `next_after`.

Event ids only grow while an install runs. A restore from a backup takes the
workspace back, and may give out again ids an agent has already seen, so keep
`generation` beside `next_after` and send both on the next poll. Every restore
changes it. When the `generation` sent is not the install's, `after` is
ignored: the answer starts from the oldest event kept (`after` is `0`) and
`started_over` is `true`. Read again the tables the agent keeps a copy of
(what the restore took back is not an event), then go on from `next_after`
with the new `generation`; the next answer has `started_over` `false`.
`generation` is optional. Without it only an `after` past every id the install
has given out starts over.

Each event is `{ id, kind, page_id, table_id, actor, payload, created_at, url }`.
`page_id` is the page, row or table the event is about; `actor` is who did
it (`null` for datum itself). The kinds, with their `payload`:

| kind | page_id | payload |
| --- | --- | --- |
| `row.created` | the row | `fields`: the keys it was added with |
| `row.updated` | the row | `fields`: the keys that changed; `"recalculated": true` when datum worked the values out again (below) |
| `row.deleted` | the row | none (moved to the trash) |
| `row.restored` | the row | none |
| `page.body_updated` | the page or row | `body_version` |
| `comment.created`, `comment.updated`, `comment.deleted` | the page or row | `comment_id` |
| `field.created` | the table | `field_key`, `field_name`, `field_type` |
| `field.updated` | the table | the same, and `rows_changed` when the change rewrote values |
| `field.deleted` | the table | the same, and `rows_changed`: the rows that had a value |
| `table.recalculated` | the table | `fields`: the keys worked out again; `rows`: how many rows this part of the recalculation changed |

A field in `fields` the agent may not see is left out.

- **`field.updated` and `field.deleted` mean "values in this table may have
  changed: read it again".** A choice removed blanks it in every row, a
  retype converts every value and a deleted field's values go: that is one
  field event, with `rows_changed`, never one event per row. What reads the
  field (formulas, lookups, rollups, here and on linked tables) is worked
  out again after it, and arrives as `table.recalculated`.
- **Values worked out again on rows nobody edited** are events too. When an
  edit of one row changes a lookup, rollup or formula on other rows (a
  deal's value in its customer's total), each of those rows gets a
  `row.updated` with `"recalculated": true`, which [webhooks](#webhooks)
  send as any `row.updated`.
- **Otherwise it is one or more `table.recalculated` for the table, and
  webhooks send nothing**: when more than 500 rows of one table change from
  one edit, when some of them are worked out in the background (past 300),
  and always for changes no edit caused (the daily `TODAY()` and `NOW()`, a
  field changed on a linked table, rows deleted for good after 30 days).
  A large recalculation is worked out in parts, the first during the edit
  and the rest in the background, and each part records its own
  `table.recalculated` with `rows`, how many rows that part changed: 602
  rows can arrive as three events of 300, 200 and 102. Read the table again
  on any of them; do not add up `rows` as the size of one change.
  The field's own table has its `field.*` event instead.
- So a program that keeps a copy of a table reads the feed, and reads the
  whole table again on `table.recalculated`, `field.updated` and
  `field.deleted`; webhooks alone do not carry those.
- A row's own worked-out values are not a second event: its `row.updated`
  names the fields written, and reading the row gives the rest.

### POST /api/v1/tables/:table_id/rows/batch

Changes existing rows (`rows`), adds new rows (`add`) and moves rows to the trash (`trash`, a list of row ids), up to 500 in all. A row's refused values are left out and its other values save; a new row with any refused value is not added, so a corrected retry adds it once. The rows in `trash` go to the trash after the rest, through the same write path as the grid's Delete (each sends `row.deleted`; restorable for 30 days); `trashed` lists them, a row already in the trash included. A row is not both changed and trashed in one batch (422). `saved` counts the values saved. `refused` lists each refusal: `row_id` (a row of `rows` or `trash`) or `index` (a new row's place in `add`, from 0), `field` when it is about one value, and `message`. A row id that is not a row of this table, or a row of `rows` in the trash, is refused on its own. An `Idempotency-Key` makes a retry safe, as for any POST: the retry answers the same, and trashes nothing twice.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/rows/batch" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"rows":[{"id":'"$ROW"',"values":{"Price":1350}}],"add":[{"values":{"Name":"Signage","Price":200}}],"trash":['"$OTHER_ROW"']}'
```

`200`
```json
{
  "data": {
    "rows": [
      {
        "id": 14,
        "title": "Website",
        "position": 0,
        "values": { "f1": "Website", "f2": 1350, "f3": "opt_2pgziz4nta" },
        "created_at": "2026-11-30T03:14:02Z",
        "updated_at": "2026-11-30T03:20:11Z",
        "table_id": 17,
        "version": "1796008811529371"
      }
    ],
    "added": [
      {
        "id": 16,
        "title": "Signage",
        "position": 2,
        "values": { "f1": "Signage", "f2": 200, "f3": null },
        "created_at": "2026-11-30T03:20:11Z",
        "updated_at": "2026-11-30T03:20:11Z",
        "table_id": 17,
        "version": "1796008811552904"
      }
    ],
    "trashed": [15],
    "saved": 3,
    "refused": []
  },
  "fields": [
    { "key": "f1", "name": "Name", "type": "text" },
    { "key": "f2", "name": "Price", "type": "currency" },
    { "key": "f3", "name": "Status", "type": "single_select" }
  ]
}
```

With a refusal of each kind:

```json
{
  "refused": [
    { "row_id": 147, "message": "This is not a row of this table." },
    { "row_id": 14, "field": "f2", "message": "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." },
    { "index": 0, "field": "f2", "message": "Price is not a number: write it like 1234.50, 1,234.50 or $1,234.50." }
  ]
}
```

### GET /api/v1/tables/:table_id/rules

Lists automation rules on a table. Rules are read by whoever may change
them, as in the app: to an agent that may view the table but not edit it
there are none (404), here and for one rule.

`calls_held` is true while a rule's webhook calls are held after a restore:
the rule calls nothing. It is read only. A person turns the calls
back on, on the rule's page.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/rules" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [
    {
      "id": 1,
      "table_id": 17,
      "name": "",
      "trigger": "created",
      "trigger_settings": {},
      "action": "set_field",
      "action_settings": { "field": "f3", "value": "opt_b5pagccadi" },
      "calls_held": false,
      "enabled": true,
      "disabled_reason": null,
      "runs_per_hour": 10000,
      "version": "1796008442311204",
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z"
    }
  ],
  "total": 1,
  "offset": 0,
  "limit": 100
}
```

### POST /api/v1/tables/:table_id/rules

Creates an automation rule on a table.

```sh
curl -s "$DATUM/api/v1/tables/$TABLE/rules" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"trigger":"created","action":"set_field","set_field":"Status","set_value":"Open"}'
```

`201`
```json
{
  "data": {
    "id": 2,
    "table_id": 17,
    "name": "When a row is added, set Status to Open",
    "trigger": "created",
    "action": "set_field",
    "enabled": true
  }
}
```

### GET /api/v1/rules/:id

Reads one automation rule of a table the agent may edit.

```sh
curl -s "$DATUM/api/v1/rules/$RULE" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 1,
    "table_id": 17,
    "trigger": "created",
    "action": "set_field",
    "enabled": true
  }
}
```

### PATCH /api/v1/rules/:id

Updates an automation rule's settings.

```sh
curl -s -X PATCH "$DATUM/api/v1/rules/$RULE" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"trigger":"created","action":"set_field","set_field":"Status","set_value":"Open"}'
```

`200`
```json
{
  "data": {
    "id": 1,
    "table_id": 17,
    "trigger": "created",
    "action": "set_field",
    "enabled": true
  }
}
```

### PATCH /api/v1/rules/:rule_id/switch

Switches an automation rule on (`"enabled": true`) or off (`"enabled": false`).

```sh
curl -s -X PATCH "$DATUM/api/v1/rules/$RULE/switch" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"enabled":false}'
```

`200`
```json
{
  "data": {
    "id": 1,
    "enabled": false
  }
}
```

### DELETE /api/v1/rules/:id

Deletes an automation rule.

```sh
curl -s -X DELETE "$DATUM/api/v1/rules/$RULE" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 1,
    "deleted": true
  }
}
```

### GET /api/v1/members

Lists active workspace members (`id`, `name`, `kind`, `role`, `owner`). Never exposes email addresses.

```sh
curl -s "$DATUM/api/v1/members" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [
    { "id": 1, "name": "Olive Owner", "kind": "person", "role": "owner" },
    { "id": 2, "name": "Eddie Editor", "kind": "person", "role": "editor" },
    { "id": 3, "name": "Vera Viewer", "kind": "person", "role": "viewer" },
    { "id": 9, "name": "Sync bot", "kind": "agent", "owner": { "id": 2, "name": "Eddie Editor" }, "role": "editor" }
  ],
  "total": 4,
  "offset": 0,
  "limit": 100
}
```

### GET /api/v1/me

The member the token belongs to: `id`, `name`, `kind` (`agent` or
`person`) and `role` (the one it acts with: an agent's, never above its
person's), and for an agent its `owner`, the person it works for, whom
`"me"` in a filter means. Never an email address.

```sh
curl -s "$DATUM/api/v1/me" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 9,
    "name": "Sync bot",
    "kind": "agent",
    "owner": { "id": 2, "name": "Eddie Editor" },
    "role": "editor"
  }
}
```

### GET /api/v1/webhooks

Lists webhooks (editors and owners only).

```sh
curl -s "$DATUM/api/v1/webhooks" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": [
    {
      "id": 1,
      "url": "https://example.com/hook",
      "events": ["row.created", "row.updated", "row.deleted"],
      "table_ids": null,
      "allow_private": false,
      "signing_format": "datum",
      "enabled": true,
      "disabled_reason": null,
      "created_at": "2026-11-30T03:14:02Z",
      "updated_at": "2026-11-30T03:14:02Z"
    }
  ],
  "total": 1,
  "offset": 0,
  "limit": 100
}
```

### POST /api/v1/webhooks

Creates a webhook and returns its signing `secret` once.

```sh
curl -s "$DATUM/api/v1/webhooks" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"url":"https://example.com/hook","events":["row.created"]}'
```

`201`
```json
{
  "data": {
    "id": 2,
    "url": "https://example.com/hook",
    "events": ["row.created"],
    "enabled": true,
    "secret": "whsec_..."
  }
}
```

### GET /api/v1/webhooks/:id

Reads one webhook (without its secret).

```sh
curl -s "$DATUM/api/v1/webhooks/$WEBHOOK" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 1,
    "url": "https://example.com/hook",
    "enabled": true
  }
}
```

### PATCH /api/v1/webhooks/:id

Updates a webhook's URL, events, tables, or enabled state. What a webhook sends is decided by its maker's access, so whoever changes its URL, events, tables or `allow_private` becomes its maker, and only an owner may change those on a webhook an owner made (`422` otherwise). Any editor may switch a webhook on or off with `enabled`, except one that may reach a private address: only an owner may change, delete or ping that, and an editor's agent, which can read it, gets `422` "Only an owner can change a webhook an owner made." for each.

```sh
curl -s -X PATCH "$DATUM/api/v1/webhooks/$WEBHOOK" -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d '{"events":["row.created","row.updated"]}'
```

`200`
```json
{
  "data": {
    "id": 1,
    "url": "https://example.com/hook",
    "events": ["row.created", "row.updated"],
    "enabled": true
  }
}
```

### DELETE /api/v1/webhooks/:id

Deletes a webhook.

```sh
curl -s -X DELETE "$DATUM/api/v1/webhooks/$WEBHOOK" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "id": 1,
    "deleted": true
  }
}
```

### POST /api/v1/webhooks/:webhook_id/ping

Sends a signed `webhook.ping` test event to the webhook and reports the result.

```sh
curl -s -X POST "$DATUM/api/v1/webhooks/$WEBHOOK/ping" -H "Authorization: Bearer $TOKEN"
```

`200`
```json
{
  "data": {
    "webhook_id": 1,
    "ok": false,
    "status": null,
    "error": "example.com cannot be found.",
    "duration_ms": 1
  }
}
```

## Webhooks

An owner adds a webhook under **Webhooks**: a URL, which tables (all, or a
list), and which events: `row.created`, `row.updated`, `row.deleted`.
datum makes its secret and shows it once. Each row written that matches
queues a delivery in the write's own transaction (a write rolled back sends
nothing), sent just after it commits:

```
POST https://example.com/hooks/datum
Content-Type: application/json
X-Datum-Event: row.updated
X-Datum-Delivery: 41
X-Datum-Timestamp: 1764425000
X-Datum-Signature: sha256=5d0f…
```

```json
{
  "event": "row.updated",
  "table": { "id": 17, "title": "Orders" },
  "row": { "id": 14, "title": "Website", "values": { "f1": "Website", "f2": 1300, "f3": "opt_2pgziz4nta" }, "table_id": 17, "version": "1796008442623599" },
  "changes": { "f2": { "name": "Price", "old": 1200, "new": 1300 } },
  "by": { "id": 15, "name": "Sync bot", "kind": "agent", "owner": { "id": 16, "name": "Eddie Editor" } },
  "delivery": 41,
  "sent_at": "2026-11-29T14:03:20Z"
}
```

- `row` is the row as the API reads it, for the owner who added the
  webhook (a value from a table they may not view is only a count; a table
  they may no longer view sends nothing), recalculated values included.
  `changes` are the fields the write changed, old and new. `by` is the
  member, an agent with its owner, or `{ "kind": "form", "name" }` for a
  public form. A restored row is `row.created` with `"restored": true`.
- A receiver also gets a `row.updated` it did not cause, with
  `"recalculated": true` in the [events feed](#get-apiv1events): a row
  whose lookup, rollup or formula changed because someone edited a linked
  row, with those fields in `changes` and `by` whoever made that edit.
- It gets nothing when more than 500 rows of a table change that way, when
  some are worked out in the background, or when no edit caused the change
  (the daily `TODAY()` and `NOW()`, a field changed, a choice removed). The
  feed then has a `field.updated` or `field.deleted`, or one or more
  `table.recalculated` (one for each part worked out, each with the rows
  that part changed), which webhooks do not send. A receiver that mirrors a
  table must also read the feed and read the table again on those three.
  The other side of a link sends nothing either.
- **Checking it.** `X-Datum-Signature` is `sha256=` and the hex HMAC-SHA256
  of the body with the secret. The body carries `sent_at` (the same moment
  as `X-Datum-Timestamp`), so refuse one more than a few minutes old, and
  `delivery`, to refuse one seen before:

  ```ruby
  expected = "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", secret, request.raw_post)
  ok = Rack::Utils.secure_compare(expected, request.headers["X-Datum-Signature"]) &&
       Time.iso8601(JSON.parse(request.raw_post)["sent_at"]) > 5.minutes.ago
  ```
- **Retries.** Any answer but 2xx (a redirect too: redirects are not
  followed), or none within 5 seconds, is a failure: the whole request
  (connecting, sending, the answer's headers and the part of its body read)
  has that one deadline, so an answer trickled in slowly is cut off. A failed delivery is
  tried again after 1 minute, 5, 30, 2 hours, 6 and 12, for up to a day
  after it was queued. The webhook's page lists each delivery with every
  attempt and its status, and **Send again**. A webhook whose deliveries
  have failed for a day is switched off and says so, until an owner
  switches it on. Each webhook's deliveries are sent by one job at a time,
  oldest first, at most 60 a minute; the rest wait their turn, and a slow
  receiver holds up only its own. A write by the webhook's own consumer coming back through
  the API fires as any other (loops are the consumer's to avoid).
- **Where it may send.** Only `http` and `https`. The host is resolved when
  the webhook is saved and before every send, and the request goes to the
  address checked (so a DNS answer that changes in between cannot redirect
  it). Loopback, private and shared addresses (127.0.0.0/8, 10/8,
  172.16/12, 192.168/16, 100.64/10, the benchmarking range 198.18/15, ::1,
  fc00::/7, and the IPv6 ranges that reach IPv4 hosts through translation:
  NAT64 64:ff9b::/96 and 64:ff9b:1::/48, 6to4 2002::/16, Teredo 2001::/32) are refused unless the
  owner ticks **Allow private addresses** for that webhook, off by default,
  for a service of their own on the same machine or network, or the operator
  explicitly allow-lists CIDRs via `DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS` (e.g.
  `100.64.0.0/10` for Tailscale). Link-local
  (169.254/16, where cloud servers keep their metadata; fe80::/10), the
  other addresses clouds serve metadata at (such as 100.100.100.200),
  unspecified, multicast and reserved addresses are always refused. At most
  64 KB of an answer is read.

## Remote CLI (`bin/datum`) & MCP stdio bridge

`bin/datum` runs remote commands (`auth`, `pages`, `tables`, `rows`, `views`,
`search`, `events`, `api`, `mcp`) in pure Ruby stdlib without booting Rails:

```sh
bin/datum auth login --url "$DATUM"   # asks for the token; or: < token-file
bin/datum pages list
bin/datum rows list "$TABLE" --limit 20
bin/datum events --after 0
bin/datum mcp                       # stdio <-> HTTP MCP bridge
bin/datum mcp --local --agent "Sync bot"  # in-process stdio MCP
```

`auth login` asks for the token at a prompt that does not show it, or reads
it from standard input (`--token -` says the same), so it stays out of the
shell's history and the process list.

Profiles are stored in `~/.config/datum/profiles.json` (mode `0600`) with
strict token-origin pinning.
