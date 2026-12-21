# Changelog

What changed in each version of datum. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## Unreleased

- **Board column management (#77):** editors and owners can add, rename and reorder single-select columns inline from the board header without breaking existing row values; viewers and public links remain strictly read-only.
- **Grid row height & wrapping (#77):** added a **Row height** selector (**Compact**, **Medium**, **Tall**) in the grid toolbar (persisted per view for editors, adjustable locally for viewers) with multi-line text wrapping for text and long-text cells.
- **Daily table ergonomics (#77):** added **Previous** / **Next** row navigation inside the row detail panel (buttons + `K`/`J` and arrow shortcuts), **Find in this table** (`Cmd+F` / `Ctrl+F` and toolbar Find bar with inline highlighting), and **Duplicate table…** (structure-only or with rows).

## 0.2.1 (2026-12-21)

Two fixes to 0.2.0 (#92).

- **A select's choices sent by name keep the rows' values.** Through the API
  (`PATCH /api/v1/fields/:id`) and MCP (`update_field`), a choice sent as a
  bare name that the field already has, ignoring capitals, is now that same
  choice. Before, it was made again with a new id and the field was blanked
  on every row. Names match whatever their capitals and however their accents
  are encoded, and the field form follows the same rule. A choice left out of
  the list is still removed from every row; `update_field` now says so and is
  marked destructive. One id listed twice is refused.
- **On a phone, a table's list of rows is the full width of the screen** and
  ends above "Add a row". Before, it took the right half and covered the
  button.

## 0.2.0 (2026-12-15)

AI-forward open agent connectivity (#80), private view controls (#81), and signed desktop apps.

- **Desktop apps** for macOS (signed and notarized `.dmg`), Windows (Azure Artifact Signing `.exe` NSIS installer), and Linux (`.deb` and `.AppImage`) powered by Tauri v2 with bundled portable Ruby 3.4.
- **Open agent connectivity (#80):** page body Markdown read/write API, expanded MCP tools/resources/prompts, public zero-PII discovery (`/llms.txt`, `/.well-known/datum.json`), OpenAPI 3.1.0 spec, dynamic agent skill handbook, pull event feed (`/api/v1/events`), batch row operations, rules/webhooks/members API endpoints, and remote `bin/datum` CLI + MCP stdio bridge.
- **Private view filters & sorts (#81):** viewers and editors can filter and sort views locally without mutating the shared view, with **Save for everyone** for editors.

Easier to use, and at home in Safari (#73).

- **Pages** open to read, with **Edit** and **Done** above the text; an empty
  one opens ready to write. Typing `@` in one mentions a member (#46).
- **A row** saves each field as it changes, with no Save button. Closing its
  panel or leaving its page waits for the last save.
- **The grid** fits the window, so "Add a row" is always in sight; says when a
  table is empty; keeps the first field's header in place; sets a field up
  from its header (**Edit field…**, and a select's choices as it is made);
  opens web addresses, emails and phone numbers; and offers **Undo** after a
  row is deleted. Copy and paste work in Safari. A desktop window beside
  another keeps the grid down to 600 pixels wide.
- **Times** are the workspace's, everywhere (#49). A time written with no
  offset, through the API or an import, is now one in the workspace's time
  zone; before, it was read as UTC. Write an offset (`Z`) to keep the old
  meaning.
- **Files** are at most 25 MB each, or `DATUM_MAX_UPLOAD_MB`; one never saved
  into anything is deleted after a day (#53).
- Questions are asked in datum's own dialog. Menus, filters, the sidebar,
  grouped grids and phone cards are better with a keyboard and a screen
  reader. Deactivating a member asks first.
- A backup or export has a **Download** button; Webhooks are in the account
  menu (#50); a deactivated agent can be reactivated (#52);
  `DATUM_API_RATE_LIMIT` reaches a Docker install (#45); a form's title starts
  as its view's name (#48); **URL** is in capitals (#47).

Security and reliability fixes from a full review of 0.1.0 (#72).

- **Formulas** stop at 100,000 characters of text, and at a limit on their
  work for one row, at every step: a preview can no longer use up memory.
- **Files** are sent to members as `private, no-store`, never as public.
- **Public links and embeds** leave out every field worked out from a person
  field, so no member's name shows through a formula, lookup or rollup. A
  very large page number no longer fails.
- **Backup and restore** refuse a folder inside `DATUM_DATA`, and
  `restore --replace` swaps the data only once the backup is copied in whole.
- **Webhooks** never go through a proxy named in the environment. One whose
  tables are deleted for good is switched off instead of failing. Only an
  owner can change or delete one that allows private addresses.
- **Import** refuses a file holding more than 25 million characters, keeps
  the start of long values in its preview and report, and reads a time just
  short of midnight as the next day.
- **Export** writes a table's rows in the table's order; the file being made
  is only datum's own user's to read.
- **The API** reads a body only after the token, and at most 20 MB of it. An
  `Idempotency-Key` repeat is the same request however its JSON is laid out.
- **Background tasks** are worked on by one job at a time. One whose process
  was killed outright goes on within about ten minutes.
- Signing out or changing a password closes open live connections; deleting
  for good removes files only once it is certain; saving a webhook rule no
  longer holds up other writes while its host is looked up; an IPv4 proxy seen
  over IPv6 is trusted as named; a search FTS5 refuses finds nothing.

## 0.1.0 (2026-12-05)

The first version: every feature marked v1 in `docs/PLAN.md` §3.

- **Accounts.** The first visit creates the owner; people join by invite
  link as owner, editor or viewer; reset links and deactivation; no email
  needed.
- **Pages.** A tree of pages in a sidebar, rich text bodies with images and
  files, and a trash that keeps anything deleted for 30 days.
- **Tables.** Typed fields (text, numbers, currency, dates, selects, people,
  files and more), rows that open as pages, and a change log of every edit.
- **Grid.** Thousands of rows, keyboard first, copy and paste with
  spreadsheets, live edits from other members, saved views with filters,
  sorts, grouping and hidden fields.
- **Links, lookups, rollups and formulas,** with a formula language of its
  own (`docs/FORMULAS.md`) and loops refused when saved.
- **Boards and calendars** with drag and drop; **forms** for members or the
  public by link; views embedded in page bodies.
- **Sharing:** pages restricted to named members, and read-only public links.
- **Rules:** one trigger (a row added, a field changing to a value, a date
  arriving) and one action (set a field, notify a member, call a webhook).
- **Comments** with mentions, the change log shown on every page, and
  in-app notifications.
- **For other programs:** agents as members with tokens, a REST API
  (`docs/API.md`), signed webhooks, and an MCP server.
- **Import, export and search:** CSV and Excel into a new table, any view
  to CSV, the whole workspace as files, and one search box.
- **Phone layout** and an installable web app.
- **Running it:** a sample workspace (Jobs tracker, with a rule), a Docker image and
  `compose.yml`, `bin/datum backup` and `restore`, settings for running
  behind a proxy or tunnel, the workspace's time zone as a setting, and the
  install guide (`docs/INSTALL.md`).
- **The sample workspace is a small-business hub** (2026-11-30), in place
  of the Jobs tracker: Customers across industries, Deals on a board by
  stage, Tasks on a calendar, a "New lead" form, rollups, and two rules
  (enquiries start as leads; a deal's owner hears when it is won). The
  docs' examples and screenshots follow it, and `script/screenshots` makes
  the screenshots again. A board column with more cards than fit no longer
  squeezes its cards on a phone.
- **Hardening and fixes:** oversized public form uploads are refused before
  multipart parsing writes temporary files; unrouted `/api` paths, unsupported
  methods and empty API `POST` bodies return the JSON error shape; lookup and
  rollup fields accept link and target fields by name or key; invalid
  `DATUM_TRUSTED_PROXIES`, `DATUM_URL` or read-only data folders print plain
  sentences instead of tracebacks or raw SQLite codes; `bin/datum backup`
  clears stale `backup-staging/` folders and `bin/datum restore -` stages
  under the data folder and refuses backups missing this environment's
  database; huge Excel cells give a clear refusal; viewers get 404 on the
  trash page; hidden trashed table embeds stay hidden; development code
  reloads keep `Formula` intact.
