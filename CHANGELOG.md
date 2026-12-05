# Changelog

What changed in each version of datum. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## 0.1.0 (unreleased)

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
