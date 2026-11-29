# datum — Build Plan

Status: **draft**, no code yet (2026-11-29). The shape and stack below were
decided in a design interview on 2026-11-29 and tested the same day
(`RESEARCH.md`). The feature matrix and milestones are not written yet. Terms are defined in `../CONTEXT.md`; how it
looks and talks is in `DESIGN.md`.

## 1. Goal

A self-hosted web app where a small, non-technical team keeps its working data
in tables and pages: a Notion-style workspace in which tables lead and pages
wrap them. It stands alone, and other programs and agents reach it through an
API, webhooks and an MCP server. v1 is done when the Jobs tracker demo
workspace (§4) can be built end to end and `scripts/accept.sh` passes on Linux
and macOS.

## 2. Decisions

All decided on 2026-11-29.

| Area | Decision |
|---|---|
| Shape | Notion-style: one tree of pages; a table is a page, a row is a page. Tables lead, pages are the wrapper |
| First user | A non-technical small team |
| Page body | Rich text (headings, lists, checkboxes, images, links) and embedded views. No nested blocks, columns, toggles or drag-to-reorder |
| Editor | Lexxy through Action Text; an embedded view is an Action Text attachable (`RESEARCH.md` §1) |
| Fields | Text, long text, number, currency, percent, checkbox, date, single select, multi select, person, URL, email, phone, attachment, autonumber, created time, updated time, link, lookup, rollup, formula |
| Formulas | Own engine (ADR 0002). Spreadsheet style: `{Qty} * {Price}`, `IF(...)`, functions in capitals. Per row, not per cell. Recalculates only what changed |
| Views | Grid, board, calendar, form |
| Collaboration | Live updates without a refresh. Cells save one at a time; no shared cursors |
| History | Comments with mentions on any page or row; a change log of who changed which field from what to what |
| Workspaces | One per install |
| Permissions | Roles (owner, editor, viewer); any page can be restricted to named members or shared by public read-only link; children inherit |
| Agents | Agents are members with their own role and token, shown in the change log like a person |
| For other programs | REST API with tokens, webhooks on row changes, an MCP server |
| Rules | One trigger and one action each. Triggers: row created, a field changes to a value, a date field arrives. Actions: set a field, notify a member, call a webhook. Anything larger leaves through the webhook |
| Import and export | CSV or Excel into a new table with guessed field types; any view to CSV; the whole workspace as files |
| Phone | Responsive, installable web app: browse, edit fields, fill forms, move cards. Building tables and formulas is a desktop job |
| Stack | Rails 8 with Hotwire on SQLite |
| Storage | Rows are pages with field values in one JSON column of plain JSON text, keyed by field id (ADR 0001). Links also get their own table. Expression indexes are the way past 10,000 rows (`RESEARCH.md` §3) |
| Grid | Written here as a Stimulus controller: only visible rows in the page, rows fetched as JSON in blocks, sort and filter on the server, live edits over one Action Cable channel per table. No grid library, no Turbo Streams for cells (`RESEARCH.md` §2) |
| Size | Smooth to 10,000 rows per table |

## 3. Not in v1

None of these is ruled out for good.

- A full block editor; several cursors typing in one paragraph.
- Many workspaces in one install.
- A hosted service with paid extras. It is a possibility, not a plan. If it
  happens, each customer gets their own install and SQLite file, so one
  workspace per install does not block it; paid extras would live in a
  separate repo and this one stays MIT.
- Permissions on single rows or fields.
- Timeline and gallery views.
- Rules with several steps or conditions; sending email to outside addresses.
- Importers for Airtable bases and Notion exports.
- One-click restore of earlier versions.
- A native mobile or desktop app.
- Tables beyond 10,000 rows.

## 4. Demo workspace: Jobs tracker

Ships as sample data and is what the acceptance test builds. Tables: Customers,
Jobs, Tasks, Materials. It uses links and lookups between them, a rollup of
material cost onto a job, a formula for margin, a board of jobs by status, a
calendar of jobs by date, a public request form that creates a job, and a rule.

## 5. Still to settle

- Checklists in the page body: Lexxy cannot do them in an import map setup yet
  (`RESEARCH.md` §1). Write a small extension, wait for upstream, or leave them
  out of the first version.
- The formula function list and how errors are shown.
- Milestones and their order.
