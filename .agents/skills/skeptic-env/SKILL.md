---
name: skeptic-env
description: "How a skeptical reviewer builds, runs, seeds and attacks datum. Read by the skeptic-review skill; not a workflow on its own."
---

# skeptic-env — datum

A self-hosted workspace of pages and tables (typed fields, linked rows, views,
formulas, rules) on Rails 8.1 and SQLite, with a REST API, webhooks and an MCP
endpoint for agents. "Done" is every row marked v1 in `docs/PLAN.md` §3
working, with `scripts/accept.sh` ending `accept: PASS`.

## Stack and commands

```bash
# On systems where Ruby gems live in the user directory (if bundle is missing or cannot write):
# export GEM_HOME="$HOME/.local/share/gem/ruby/3.4.0" PATH="$HOME/.local/share/gem/ruby/3.4.0/bin:$PATH"
bin/setup --skip-server        # gems and databases (Ruby from .ruby-version; any 3.4 works)
bash scripts/accept.sh         # the gate (rubocop, brakeman, tests, system tests) and the live checks
bin/rails test path/to/file_test.rb
bin/rails test:system          # headless Chromium; one process
bin/rubocop && bin/brakeman --no-pager
bash scripts/docker-check.sh   # builds the image and runs docs/INSTALL.md's commands; needs Docker
uvx --with-requirements docs/requirements.txt mkdocs build --strict -d "$(mktemp -d)"   # the docs site
```

Run it by hand on a scratch workspace, never on real data:

```bash
export DATUM_DATA="$(mktemp -d "${TMPDIR:-/tmp}/datum-review.XXXXXX")" PORT=<a free port>
bin/dev -b 127.0.0.1           # prepares the databases in a new data folder itself
printf '%s\n' 'a-long-scratch-password' | bin/datum member add --name "Olive" --email olive@example.com --role owner
bin/datum demo                 # the sample workspace (Kettlewren Studio)
bin/datum agent add --name "Claude" --owner olive@example.com --role editor   # prints its API token
```

Scratch data: `DATUM_DATA` moves every SQLite database and stored file. Name
scratch folders and remove only what you made, never by glob.

## Platforms

| Platform | Ships | Review on | Notes |
|---|---|---|---|
| Linux | yes (Docker image, from source, desktop AppImage and .deb) | a Linux machine | Docker needed for `docker-check.sh` |
| macOS | yes (desktop app, arm64); from source for contributors | a Mac | not on pull requests; checked at the release gate: `accept.sh`, and the app run from the release's own `.dmg` with Homebrew hidden |
| Windows | yes (desktop app, x64) | the Parallels VM on the Mac Studio | run the release's own installer; the bundled server must start and run a job |

## What to attack

- **Who can see what.** One access check (`Access`) decides every page, table,
  row, field value, comment, notification, search hit, export, embed, webhook
  delivery and live update. Restricted pages, member shares, public links and
  public forms. A value derived from a table the member may not view (lookup,
  rollup, formula) must stay hidden everywhere, including filter, sort, group
  and export. Try every read by URL, by the grid's JSON, by `/api/v1`, by MCP,
  by the Action Cable stream and by CSV export, as owner, editor, viewer,
  agent and signed out.
- **The one write path.** `Rows::Write` and `Fields::Shape`: wrong types, huge
  values, a field changed or deleted under an open editor, two writers at
  once, paste and clear of thousands of cells, an import killed in the middle,
  link fields in both directions, a formula cycle, recalculation after a shape
  change.
- **Formulas.** `docs/FORMULAS.md` against the engine: blanks, exact decimals,
  dates and the workspace time zone, errors that must be values and never
  exceptions.
- **Tokens and the API.** Agent tokens, invite and reset links, sessions:
  hashed, shown once, dead on revoke or deactivation, never in a log or URL
  path. Every answer under `/api` in the JSON error shape, under `/mcp`
  JSON-RPC. Idempotency keys, rate limits, `docs/API.md` examples as typed.
- **Webhooks and rules.** Private and special addresses refused (redirects
  too), one deadline per delivery, a rule acting with its maker's authority as
  it is now, loops between rules.
- **Files.** Import (CSV, TSV, Excel) limits enforced while reading; uploads;
  CSV export with formula injection neutralised; workspace export; backup
  while writing, restore of a crafted archive, a full or read-only data folder.
- **Public links for one view.** A view link shows only the fields and rows its maker chose (`Access::ViewLink`, the guard in `shares.view_guard`): change fields, choices, formulas, linked tables and workspace settings by every route and look for a row or field that was not there; and for a link that dies for no reason.
- **The desktop app.** Run the installer the release built, not a dev build: first launch on a machine without the build tools (Homebrew hidden on a Mac), a background job, quit with a request in flight, a second launch, a crash, the server killed under it.
- **A real browser.** The grid (keyboard, selection, clipboard, resize), board
  and calendar, the phone layout below 960px, both colour schemes, the
  installed web app. Rails tests of the grid's JSON prove nothing about the
  grid.
- **Operations.** Every command in `README.md`, `docs/INSTALL.md`,
  `docs/getting-started/backup.md`, `docs/getting-started/updating.md` and
  `docs/DEVELOPMENT.md` as typed, in order, from a fresh shell.
- Standing list for anything that writes files: two processes writing the same
  file at once; a symlink swapped in; names with `..`, a leading dot, a
  trailing space, NFC against NFD, case-only differences; the same action
  twice at once; a kill in the middle.

## Traps

- Several system tests are timing-dependent and fail under machine load
  (phone calendar, board finger-drag, grid on a phone, accounts invite, the
  link editor in `computed_test.rb`, `AcceptTimeLimitTest`). A failure there
  is a finding only if it repeats with the file run alone on a quiet machine.
- A page someone may not see answers like one that does not exist, on purpose.
- A public link is an explicit grant and stays on under a restricted ancestor;
  the notices say so.
- Link fields are left off public forms on purpose.
- Decimal commas in numbers are refused; commas are thousands separators only.
- Pages nest at most 30 deep; a body is at most 2 MB; a stale body save is 409.
- Viewers may comment but have no agents. Any editor may rotate, switch or
  delete any webhook; private addresses are owner-only.
- `DATUM_TRUSTED_PROXIES` takes explicit addresses only.
- Open issues #45 to #53 are known; do not report them again.

## Earlier rounds

- 2026-12-03, a three-model read of `410621d` (not a run of the app): nine
  findings, seven fixed in #58 (`ad52b0f`).
- 2026-12-05, main at f151d0b, worklog/reports/datum-review-2026-12-05.md, issues #60 to #68.
- 2026-12-21, main at 1bf1d99 (before v0.3.0), Linux, macOS and the desktop app: worklog/reports/datum-review-2026-12-21-r2.md, issues #124 to #137.
