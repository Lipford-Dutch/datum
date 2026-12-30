<picture>
  <source media="(prefers-color-scheme: dark)" srcset="app/assets/images/datum-logo-on-dark.svg">
  <img src="app/assets/images/datum-logo.svg" alt="datum" width="262" height="64">
</picture>

# datum

A self-hosted, open-source database for people who think in tables: typed
fields, rows linked to rows in other tables, lookups, rollups and formulas,
and the same rows seen as a grid, a board, a calendar or a form. In the
family of Airtable, Notion databases and Microsoft Access, but you run it
yourself, on your own computer, with no per-seat fees and nobody else
holding your data. Other programs and agents reach the same data through a
REST API, webhooks and an MCP server.

![The sample workspace's deals as a board: one column per stage, from Lead to Lost, each card showing the customer, value, expected close date and owner](docs/assets/screens/deals-board.png)

![The sample workspace's open tasks in the grid, soonest due first: each task's deal, due date, assignee and priority](docs/assets/screens/open-tasks.png)

## What it does

- **Pages and tables in one tree.** A page holds writing; a table is a page
  that holds rows; every row opens as a page of its own, with its notes.
- **Typed fields** with an editor for each type, a change log of who
  changed what, and a trash that keeps anything deleted for 30 days.
- **Links, lookups, rollups and formulas**, in a spreadsheet-style
  [formula language](docs/FORMULAS.md) whose mistakes are explained in a
  sentence.
- **Views:** a fast grid with copy and paste, boards and calendars you drag
  on, and forms for members or the public.
- **Rules:** when a row is added, a field changes to a value or a date
  arrives, set a field, notify a member or call a webhook.
- **For a team:** roles, restricted pages and public links, comments with
  mentions, live updates, search, a phone layout, CSV and Excel import, and
  export of everything as plain files.
- **For other programs:** agents with their own tokens, a [REST API](docs/API.md),
  signed webhooks and MCP.

A new install offers a sample workspace to look around in and remove in one
step: the hub of a made-up small firm, with its customers, deals on a board
by stage, tasks on a calendar and a form for new leads.

## Install

With Docker:

```sh
git clone --branch "$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/datum/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p')" https://github.com/Lipford-Dutch/datum.git
cd datum
docker compose up -d --build
```

The first command asks GitHub which release is the latest and fetches that one.
Then open <http://localhost:3000>. The full documentation, including a
user guide for your team, is at <https://lipfordutch.com/datum/docs/>. The
[install guide](docs/INSTALL.md)
covers HTTPS, backups, updates and a lost password, for someone who is not a
developer. To run it from source and work on it, see
[DEVELOPMENT.md](docs/DEVELOPMENT.md).

### The desktop app

For one person on one computer, or to open a team's datum without a
browser, there is a desktop app for macOS (Apple silicon), Windows (x64)
and Linux (x64, as an AppImage or a .deb). It runs a workspace on that
computer with nothing else to install, or connects to a datum on a server.
Download it from the
[latest release](https://github.com/Lipford-Dutch/datum/releases/latest);
[docs/DESKTOP.md](docs/DESKTOP.md) says where it keeps its data, how to
back it up and move it to a server, and how to update it.

## Status

Released, and before version 1.0: each release and what changed in it is
in [CHANGELOG.md](CHANGELOG.md), and the downloads are on the
[releases page](https://github.com/Lipford-Dutch/datum/releases). Every
feature planned for v1 ([docs/PLAN.md](docs/PLAN.md) §3) is built and
passes the acceptance, `scripts/accept.sh`. Until 1.0, a new minor version
may change how an earlier one worked, so expect rough edges, and keep
backups. What is planned for later is in the same table.

## License

MIT
