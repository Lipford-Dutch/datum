# datum

datum is a place for a small team to keep its working data: customers, deals,
tasks, stock, orders, requests. It looks like a spreadsheet and a notebook in
one. You keep notes in **pages**, and lists of things in **tables**. Each
table has **fields** (Name, Value, Stage, Due date…) and **rows** (one per
deal, one per customer). A deal can link to its customer, and the customer's
page then lists its deals.

You run datum yourself, on a computer your team owns. There is no fee per
person and nobody else holds your data. Other programs and AI agents can
read and change the same data through an API, webhooks and an MCP server.

![The sample workspace's deals as a board, one column per stage from Lead to Lost](assets/screens/deals-board.png)

## Who it is for

- **A small team** that has outgrown a shared spreadsheet, or pays per seat
  for a hosted tool.
- **Whoever looks after the computer** it runs on. You need to type a few
  commands and edit a small text file, nothing more.
- **Builders of other tools and agents** that need a shared place to read
  and write a team's data.

## Where to start

<div class="grid cards" markdown>

- **Install it**

    Put datum on a computer with Docker, open it in a browser, and create
    the owner's account.

    [Install](INSTALL.md) · [First run](getting-started/first-run.md) ·
    [Your first table](getting-started/first-table.md)

- **Or use the desktop app**

    datum as an app for macOS (Apple silicon), Windows (x64) and Linux
    (x64): a workspace on your own computer with nothing else to install,
    or a window onto your team's datum.

    [The desktop app](DESKTOP.md)

- **Use it**

    Pages, tables, fields, the grid, boards, calendars, forms, comments and
    rules, task by task, in plain words.

    [User guide](guide/index.md) · [Members and roles](members/index.md)

- **Connect agents**

    Give a program or an AI agent its own name, role and token, then use
    MCP, the REST API or webhooks.

    [Agents](agents/index.md) · [MCP](agents/mcp.md) · [REST API](API.md)

</div>

## The words datum uses

datum uses a small set of words, the same everywhere in the app and in
these pages.

| Word | Means |
|---|---|
| Workspace | Everything in one install: its members and its pages. One install holds one workspace. |
| Member | A person or an agent with a role: owner, editor or viewer. |
| Page | A titled page in the sidebar with writing in it, and maybe pages inside it. |
| Table | A page that holds rows. All its rows share one set of fields. |
| Row | One line of a table. It opens as a page of its own. |
| Field | A named, typed value every row of a table has, such as Price or Due. |
| Link | A field that points at rows of another table (or the same one). |
| Lookup | A field that shows a value from the rows a link points at. |
| Rollup | A field that sums, counts or averages the values a link reaches. |
| Formula | A field worked out from the row's other fields, like `{Qty} * {Price}`. |
| View | A saved way of showing a table: a grid, board, calendar or form, with its own filters and sorts. |
| Rule | A small automation on one table: when something happens to a row, do one thing. |
| Share | Who may see a page: named members, or anyone with a public link. |

!!! note "Status"
    datum is released but not yet at version 1.0. Every feature planned for
    the first version is built and tested; until 1.0, a new minor version
    may change how an earlier one worked. Expect rough edges, and keep
    backups. What changed in each release is in the
    [changelog](reference/changelog.md); the version you run is at the foot
    of the account menu.

## For contributors

How to work on datum, its plan, its design and the decisions behind it are
[in the repository on GitHub](https://github.com/Lipford-Dutch/datum/tree/main/docs).
