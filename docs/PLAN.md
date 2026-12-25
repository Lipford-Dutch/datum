# datum — Build Plan

Status: **v1 built** (2026-11-30): every row marked v1 in §3 is built, M0
to M15, and passes `scripts/accept.sh`. The shape and stack were decided in
a design interview on 2026-11-29 and tested the same day (`RESEARCH.md`).
Terms are defined in `../CONTEXT.md`; how it looks and talks is in `DESIGN.md`.

## 1. Goal

A self-hosted web app where a small, non-technical team keeps its working data
in tables and pages: a Notion-style workspace in which tables lead and pages
wrap them. It stands alone, and other programs and agents reach it through an
API, webhooks and an MCP server. v1 is done when every row marked **v1** in §3
works, the demo workspace (§8, a small-business hub) can be built end to end, and
`scripts/accept.sh` passes on Linux and macOS from a clean clone.

## 2. Decisions

Decided on 2026-11-29.

| Area | Decision |
|---|---|
| Shape | Notion-style: one tree of pages; a table is a page, a row is a page. Tables lead, pages are the wrapper |
| First user | A non-technical small team |
| Page body | Rich text (headings, lists, images, links, mentions) and embedded views. No nested blocks, columns, toggles or drag-to-reorder |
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
| Stack | Rails 8 with Hotwire on SQLite, kept to Rails defaults |
| Storage | Rows are pages with field values in one JSON column of plain JSON text, keyed by field id (ADR 0001). Links also get their own table. Expression indexes are the way past 10,000 rows (`RESEARCH.md` §3) |
| Grid | Written here as a Stimulus controller: only visible rows in the page, rows fetched as JSON in blocks, sort and filter on the server, live edits over one Action Cable channel per table. No grid library, no Turbo Streams for cells (`RESEARCH.md` §2) |
| Size | Smooth to 10,000 rows per table |
| Checklists in a page body | Later. Lexxy cannot do them in an import map setup yet (`RESEARCH.md` §1). Checkbox fields in tables are unaffected |
| Deleting | A deleted page, table or row goes to the trash and can be restored for 30 days |
| Search | One search box over page titles, page bodies and row values, limited to what the member may see |

## 3. Feature matrix

**v1** = in scope now. **Later** = not in v1, and not ruled out.

| # | Feature | Decision | Milestone | Notes |
|---|---|---|---|---|
| 1 | Sign-in with local accounts; first run creates the owner; people join by invite link; roles owner, editor, viewer | v1 | M1 | |
| 2 | Page tree: create, rename, move, reorder and nest pages; a sidebar that shows the tree | v1 | M2 | |
| 3 | Page body: headings, lists, links, images and files, edited with Lexxy | v1 | M2 | |
| 4 | Trash: deleted pages, tables and rows restorable for 30 days | v1 | M2 | Rows inherit it by being pages |
| 5 | Formula engine: parser, evaluator, dependency graph, the function list in §4, errors in plain words | v1 | M3 | A plain Ruby library; no Rails |
| 6 | Tables: create a table as a page; add, rename, retype, reorder and delete fields | v1 | M4 | Simple field types only; computed ones are row 10 |
| 7 | Rows: create, edit, delete; a row opens as a page with its fields and a body | v1 | M4 | |
| 8 | Change log: every write records who changed which field from what to what | v1 | M4 | Recorded from M4; shown in M10 |
| 9 | Grid view: scroll 10,000 rows, arrow keys, an editor per field type, add rows and fields, resize and reorder fields, copy and paste, frozen first field, live edits from others, multi-row bulk edit and trash, column summary totals | v1 | M5 | Bulk actions and footer/group column summaries added in #77. 0.3.0 added undo and redo, the fill handle, row height, Find that steps through matches without hiding rows (#101), and Duplicate table with its rows, links and files (#96) |
| 10 | Saved views: each view keeps its own filters, sorts, grouping and visible fields | v1 | M5 | #77 added matching any filter (`{ "any": [...] }` groups), "me" on person fields, relative dates and filtering by linked rows. 0.3.0: grouping, row height, fields, widths, frozen fields and totals are each member's own until saved for everyone, as filters and sorts were in 0.2.0 (#102); an agent's "me" is the person it works for (#98) |
| 11 | Link fields between tables, both directions visible; lookup and rollup through a link | v1 | M6 | Rollups: sum, average, min, max, count, count filled |
| 12 | Formula fields, recalculated when anything they read changes | v1 | M6 | Circular formulas refused when saved |
| 13 | Board view: cards in columns by a select field; drag to change | v1 | M7 | 0.3.0 added adding, renaming and reordering columns from the board; a rename also changes formulas that name the choice (#99) |
| 14 | Calendar view: rows on a month by a date field; drag to change the date | v1 | M7 | |
| 15 | Form view: a form that creates a row, for members or by public link | v1 | M8 | Public forms are rate limited |
| 16 | Embedded views: a view of any table placed in a page body | v1 | M8 | |
| 17 | Sharing: restrict a page to named members; public read-only link; children inherit | v1 | M9 | |
| 18 | Comments with @mentions on any page or row; the change log shown on each row; in-app notifications | v1 | M10 | |
| 19 | Agents as members with their own role and token | v1 | M11 | |
| 20 | REST API over pages, tables, fields, rows and views | v1 | M11 | Contract in §6 |
| 21 | Webhooks when rows are created, changed or deleted, signed and retried | v1 | M11 | |
| 22 | MCP server at `/mcp` | v1 | M11 | Streamable HTTP with the agent's token |
| 23 | Rules: one trigger and one action each | v1 | M12 | Uses M11's webhook delivery |
| 24 | Import a CSV or Excel file into a new table with guessed field types | v1 | M13 | 0.3.0 added importing rows into an existing table, adding the select choices it needs (#99) |
| 25 | Export any view to CSV; export the whole workspace as files | v1 | M13 | |
| 26 | Search over pages and rows | v1 | M13 | SQLite FTS5 |
| 27 | Phone layout and installable web app | v1 | M14 | 16px inputs, 44px tap targets (`DESIGN.md` §6) |
| 28 | Demo workspace (a small-business hub; a Jobs tracker until 2026-11-30, §8), Docker image and compose file, backup and restore, install guide | v1 | M15 | Deployment must set trusted proxies so `request.remote_ip` is the real client address (the sign-in rate limits key on it): `DATUM_TRUSTED_PROXIES`, nobody unless named, §4 "Running it" |
| 29 | Checklists in a page body | Later | | Waits on Lexxy or an extension of ours |
| 30 | A full block editor; several cursors typing in one paragraph | Later | | |
| 31 | Many workspaces in one install | Later | | |
| 32 | A hosted service with paid extras | Later | | A possibility, not a plan. Each customer would get their own install and SQLite file, so one workspace per install does not block it; paid extras would live in a separate repo and this one stays MIT |
| 33 | Permissions on single rows or fields | Later | | |
| 34 | Timeline and gallery views | Later | | |
| 35 | Rules with several steps or conditions; email to outside addresses | Later | | |
| 36 | Importers for Airtable bases and Notion exports | Later | | |
| 37 | One-click restore of earlier versions | Later | | The change log already holds the old values |
| 38 | A native mobile app | Later | | A desktop app for macOS, Windows and Linux ships with each release since 0.2.0 (`docs/DESKTOP.md`); 0.3.0 added switching it to a remote server |
| 39 | Tables beyond 10,000 rows | Later | | Expression indexes first (`RESEARCH.md` §3) |

## 4. Architecture

Rails 8.1 (8.1.4.1 when M0 generated the app) the way it ships: Hotwire with
import maps and Propshaft (no Node), SQLite for the database, queue, cache and
cable, Minitest, the built-in authentication generator, Action Text with Lexxy, Active Storage on local disk.
Prefer the Rails convention over a cleverer structure.

```
app/models            Page (and its kinds), Field, View, Link, Change, Comment, Share, Rule, Member, Token
app/models/rows       reading and writing rows: the one place values change (validates, logs, recalculates, broadcasts)
app/controllers       server-rendered pages; app/controllers/api for JSON
app/javascript        Stimulus controllers; grid_controller.js is the grid
lib/formula           the formula engine: plain Ruby, no Rails, no models
lib/datum             the command-line entry point (bin/datum)
```

Rules that hold the design together:

- **One write path.** The web UI, the API, MCP, forms, rules and import all
  change a row through the same object. It checks access, validates by field
  type, writes the JSON, records the change, recalculates what depends on it,
  and broadcasts. Nothing writes `vals` directly.
- **One access check.** A single method answers "may this member see or edit
  this page", walking up the tree to the nearest share. Every controller and
  every API action calls it; public links and forms go through it too.
- **The grid speaks JSON; everything else is HTML.** The grid reads blocks of
  rows and writes cells through JSON endpoints and hears changes on one Action
  Cable channel per table. The page tree, dialogs, row pages, forms and
  settings are server-rendered with Turbo.
- **Sort and filter on the server**, translated to SQL over the JSON column
  from a small, fixed set of operators per field type. Field ids in SQL come
  from the table's own field list, never from the request.
- **The formula engine takes data and returns data.** Datum hands it a row's
  values and the field definitions; it returns values or errors. It never
  touches the database.

### Accounts (settled in M1)

- The Rails 8 authentication generator, with `User` renamed `Member`.
  `Current.member` is the signed-in member; `Member` holds every rule
  (sign-in, roles, the last owner, deactivation, password changes) so the web
  UI, `bin/datum` and later the API share them.
- `owner?`, `editor?` and `viewer?` mean "at least": an owner is also an
  editor and a viewer. All three are false for a deactivated member.
  `require_role :owner` in a controller answers 404 to anyone below it.
- The workspace always keeps one active owner, and first-run setup makes
  only one. Both checks run inside a transaction, which SQLite begins
  `IMMEDIATE`, and read uncached: the request's query cache could otherwise
  answer from before the transaction, and two requests at once would both
  pass.
- Sessions end after 30 days without use (`last_active_at`, touched at most
  hourly) and at once when the member is deactivated. The cookie is signed,
  HttpOnly, SameSite=Lax, and Secure over HTTPS.
- Sign-in is rate limited to 10 tries in 3 minutes from one address and,
  separately, 10 tries in 3 minutes for one email, so a forged
  `X-Forwarded-For` does not get round it; joining and resetting are limited
  the same way per address and per link. The per-email limit can hold off a
  real member for 3 minutes; that is accepted. A wrong email, a wrong
  password and a deactivated member get the same message.
- Invite and reset links carry their token as `?token=`, never in the path,
  so the log's filtered path masks it.
- A request with a null byte in any parameter gets 400 before anything else
  runs.
- Invite links (7 days) and password reset links (24 hours, made by an owner
  on the members page) work once. Only a SHA-256 digest of the token is
  stored, so a link is shown once, when it is made; a member's new reset link
  revokes the earlier one, and so does deactivating the member. A used, expired or revoked link answers 410 with
  a plain page. Nothing sends email; there is no self-service reset.
- Passwords are at least 12 characters.

### Pages, the tree and the trash (settled in M2)

- **The access check** is `Access.new(member)` (`app/models/access.rb`).
  Its one question is `allow?(:view | :edit, page)`; `page` nil means the top
  level (editing it means adding a page there), and `trashed: true` asks
  about a page in the trash itself (restore, delete for good). It walks the
  page and its ancestors (`Page#path`, one recursive query), which is where
  M9 reads shares and public links; a walk that stops before the top level
  is refused. It also answers the lists: `visible` (pages outside the
  trash), `children_of(parent)` (one sidebar branch) and `trashed` (what the
  trash screen lists). In M2 the role decides: a viewer may view, an editor
  or owner may view and edit, a deactivated member nothing; a page in the
  trash or under one is visible only in the trash.
- Page controllers include `PageAccess`: `find_page(level, id)` answers 404
  when Access says no, never 403, and an action that finishes without asking
  Access raises. `test/integration/page_routes_access_test.rb` reads the
  route list, so a new page route is covered without editing it.
- **Depth.** Pages nest at most 30 levels (`Page::Tree::MAX_DEPTH`; a
  top-level page is level 1). Adding or moving past it is refused with a
  sentence, and a move counts everything under the page, trashed pages
  included. The recursive walks stop at 100 levels (`WALK_LIMIT`), well
  above the limit, only as a guard against bad data.
- **Order among siblings** is `position`, then `id`, so two pages added at
  once with the same position still sort one way. A move names the sibling
  to land before (`before_id`; none means last; `first` means first) rather
  than an index, and renumbers the siblings it lands among, inside an
  IMMEDIATE transaction that reads uncached, so two moves at once apply one
  after the other. A refused move raises `Page::Tree::InvalidMove`, shown to
  the member as a sentence.
- **Which pages are live** is found by walking down from the trashed pages
  (`Page.live` excludes them), so it costs what is in the trash, not the
  size of the workspace: 6,000 pages count in about a millisecond.
- **Trash.** `trashed_at` is set on the page deleted only. A restore puts it
  back under its parent, or last at the top level when the parent is gone or
  in the trash. Deleting for good takes the page and everything under it
  with their files, in a savepoint of its own; a descendant that was trashed
  on its own stays in the trash at the top level until its own 30 days are
  up. The daily `PurgeTrashJob` (3am, `config/recurring.yml`, production)
  and "Empty the trash" delete each page on its own: one that fails is
  logged, stays in the trash and is counted, and the rest go. Editors
  restore and delete single pages for good; owners empty the trash, and
  (since #54) editors empty what they could delete one by one.
- **The body** saves on its own, apart from the title, and each save names
  the `body_version` it started from. A save from an older version gets 409:
  the member's text stays in the editor, saving stops, and they choose
  "Load their version" or "Keep mine" (which saves over it knowingly). A
  save to a page that went to the trash, or a session that ended, is said
  so and not retried. A body over 2 MB of HTML is refused with a sentence.
  The title saves last-write-wins.
- **Files** in a page body are streamed through the app
  (`resolve_model_to_route = :rails_storage_proxy`), and every Active
  Storage controller runs `FileAccess` first: signed in, and allowed to view
  a page whose body holds the file. A file uploaded but not yet saved in a
  body is served only to members who may add pages; only they may upload.
- **Sidebar.** The sidebar is `data-turbo-permanent`; each branch (the top
  level included) is a Turbo Frame loaded the first time it is expanded,
  200 pages at a time with "Show more pages" for the next 200. Every page
  can expand (an empty one says so), which keeps the markup the same whether
  a page has children or not. It follows the ARIA tree pattern with each
  page link as a treeitem. Expanded branches are kept in `localStorage`.
  The per-row "add a page inside" button and dragging are pointer shortcuts
  outside the tab order; from the keyboard the same things are on the page
  screen: "Add a page inside" and the "Move to…" dialog.
- **The "Move to…" dialog** browses one branch at a time, 200 pages per
  batch, starting from the page's parent: open a page to go inside it, then
  "Move here, first" or "last". It also has "Move up" and "Move down".
- **Live updates.** A page added, moved, trashed or restored sends one
  small signal per branch it left or joined (`reload_branch`, naming the
  branch, no content) on a stream every signed-in member hears. A sidebar
  with that branch open reloads it through the normal endpoint, which asks
  Access for that member, so nothing is rendered per member in the request
  that made the change (from M9 a branch under a restricted page goes only
  to the members who may view it; see Sharing below). A rename goes
  per member, only to members who may view the page, and updates every
  element marked `data-page-name` with its id. Deactivating a member closes
  their open cable connections. Development keeps the async cable adapter
  (one process); production uses Solid Cable.
- **Home** lists the ten pages the member may see that were edited most
  recently (`updated_at`: a title, body or move counts), or a first-page
  prompt when the workspace is empty.
- **Lexxy** 1.0.4 runs under import maps and Propshaft with no build: pin
  `lexxy` to the gem's `lexxy.min.js` and `@rails/activestorage` to
  `activestorage.esm.js` (Lexxy imports it for uploads), load its stylesheet,
  and point its `--lexxy-*` variables at the tokens (`pages.css`). Trix and
  `@rails/actiontext` are no longer loaded. Lexxy marks the editor invalid
  while a file uploads; autosave waits for that to clear. Nothing else
  needed a workaround; checklists remain unavailable as `RESEARCH.md` §1 says.

### Tables, fields and rows (settled in M4)

- **Kinds.** A table is a page (`kind` `table`) whose children are its rows
  (`kind` `row`) and nothing else; a row's parent is always a table, and a
  row holds no pages (its body is where its notes go). A table and a page sit
  at the top level or in a page. A table keeps one level free for its rows,
  so it cannot be added or moved to `MAX_DEPTH`. Rows never move out of their
  table; within it they move by position.
- **Rows stay out of the tree's lists.** `Page.live` (home's recent list)
  and `Access#children_of` (the sidebar, the move dialog) exclude rows, and
  the trash walk never steps into a table's rows, so none of them grows with
  a table's size: at 10,000 rows the sidebar answers in about 8 ms and home
  in about 30 ms. Access is asked once, for the table (`Access#rows_of`);
  rows are then read by `parent_id` with no walk per row. The trash lists a
  row only when it was trashed on its own; trashing a table writes one page.
  Deleting a table for good takes its rows (trashed ones too), their files and
  their changes in a few statements per 500 rows, not one destroy each.
- **Fields** (`Field`) belong to a table: `key`, `name` (unique in the table
  ignoring capitals), `type`, `position`, `primary`, `options` (JSON). The key
  is `f` and the field's id, set once the id is known; SQLite's AUTOINCREMENT
  never reuses an id, so a deleted field's key is never issued again. The
  primary field is created with the table ("Name"): text, first, never
  deleted, retyped or moved, and its value is the row's title, which the
  write path keeps in `pages.title`.
- **Field types** are classes in `app/models/field/types`, named in
  `Field::TYPES` (the registry). Each casts a submitted value (raising
  `Field::Type::Invalid` with a sentence that names the field), reads,
  formats, sends as JSON, describes its options, and declares its filter
  operators and whether it sorts; filter and sort SQL is built in the type
  from its own key. A new type (link, lookup, rollup, formula in M6) is a new
  class and a new name in the list.
- **Stored values.** Blank is no key at all: a blank value removes its key,
  and an empty checkbox, multi select or attachment stores nothing.
- **Numbers** are read through `BigDecimal`, rounded half up to the field's
  decimal places when it has them (currency: 2 unless set; number and
  percent: as entered), limited to 15 significant digits and below 10^15, and
  stored as a JSON integer or float, which reads back exactly at that size.
  Text is digits with an optional sign, decimal point and exponent; a comma
  only as a thousands separator in its place (`1,234,567.89`). Anything else
  (`1,5`, `1 000 000`, `12,34`) is refused with a sentence that says how to
  write it, never guessed at, and so is an exponent that would overflow or
  underflow. A currency symbol may be written once, at the start (after any
  sign) or the end, and may not hold a digit, `.`, `,`, `+`, `-` or `e`. A
  percent sign may end a percent. A float from JSON is rounded to 15
  significant digits rather than refused (`0.30000000000000004` stores 0.3).
  Percent stores the number shown (50 means 50%).
- **Dates** are `YYYY-MM-DD`; with "include a time", ISO 8601 in UTC to the
  second, and a time with no offset is one on the workspace's clock
  (`Clock`, #49). Parsing is strict: the date must exist and the time be 00:00 to
  23:59:59 before anything is built, so nothing rolls forward (`2026-02-30`
  and `24:00` are refused), and the stored UTC year must be 1 to 9999. A
  date-only field takes the date as written and ignores any time and offset.
- **Select choices** live in the options as `{ id, name }`. An id is opaque,
  `opt_` and 10 random characters, never reused, and no choice may be named
  in that shape. A submitted value is an id only when it has that shape and
  the field has it; otherwise it is a name, ignoring capitals. Retyping (and
  later import and paste) resolves names only, never ids.
- **People.** A person is a member id. A new value must be an active member;
  a value stored before its member was deactivated stays, and shows as their
  name marked "(deactivated)".
- **Other types.** An attachment is a list of signed blob ids for files attached
  to the row (`Page#files`); a value may name a file just uploaded or already
  on that row, never one that belongs to something else. Autonumber keeps its
  last number in its options; created time and updated time are the row's own
  `created_at` and `updated_at` (a value, the title or the body counts as an
  update). Text is one line (10,000 characters; the primary field 255), long
  text keeps line breaks; a URL without a scheme gets `https://`, and any
  scheme but http and https is refused.
- **The one write path** is `Rows::Write` (`app/models/rows/write.rb`):
  `create`, `update`, `trash`, `restore`, `move`, and for `Fields::Shape` the
  bulk `remove_field` and `replace_field`. Its parts, called only from it,
  are in `app/models/rows/write/`: `Cast` (values through their types),
  `Bulk` (one field in every row), `Files`, `Log` and `Signal`. Each runs in one IMMEDIATE
  transaction, reads uncached, asks Access about the page as it is inside the
  transaction, merges only the changed keys with `json_patch` in SQL, logs one
  change per changed field, and calls `after_write`, the one hook where M6
  recalculates and M11 queues webhooks. After commit it broadcasts
  `{ event, row, changed: { key: value }, by }` on the table's stream
  (`TableChannel`, which only members who may view the table can join).
  `Page::Row` has no writer for `vals`, and
  `test/integration/one_write_path_test.rb` fails if any other file assigns
  it. A row's title and trash go through it from the page screens too.
- **Stale forms.** A write may name the values the member saw (`expected`).
  Then a field whose submitted value is what the form showed (the type's
  input of the expected value) is dropped before it is cast, so a value that
  would not read back exactly (a price shown at fewer places, say) is never
  written as the member's change. A field they did not change is left alone, so a row form left open
  never undoes someone else's change to another field, and a field they
  changed that someone else changed first answers 409 and says so. The grid
  sends only the cells it changes.
- **Changes** (`changes`): page, field key, old and new value (JSON; nil is
  blank), member, time. On a row they are values; on a table they are field
  definitions (`{ name, type, options }`, or `position` for a move), so
  adding, renaming, moving, retyping and deleting a field are logged too.
- **Changing a table's shape** goes through `Fields::Shape`: add, rename,
  move (the primary field stays first), delete (the key is removed from every
  row, trashed rows too, each value logged), edit a select's choices
  (renaming touches no row; a removed choice is taken out of every row) and
  retype. `preview_retype` counts the values that will not convert and
  changes nothing; the screen shows it before the member confirms. A retype
  converts each value through the old type's text, blanks what will not
  convert, and logs every value it changes. Retyping to a select with no
  choices given keeps a select's choices or makes one per distinct value; to
  autonumber numbers the rows in table order; to created or updated time
  removes the stored values.
- **Reading rows** is `Rows::Query`: filters, sorts, offset and limit (1 to
  500), and the total. A filter or sort names a field of this table and an
  operator its type declares, or it is refused with a sentence; values are
  bound. Blanks sort last either way, and ties fall back to position, then id.
  Text compares ignoring capitals (ASCII); a single select sorts in the order
  of its choices; a person by name. Multi select and attachment do not sort.
  10,000 rows of 30 fields filter, sort and count in about 30 ms
  (`test/integration/rows_scale_test.rb`).
  #77: the filters in the list all hold; an item may instead be a group,
  `{ "any": [filters] }`, which holds when one of its filters does (one
  level deep, every filter in it counting towards the 20), so a plain list
  means what it always has and appending a filter (a board's column, a
  calendar's undated rows, the API's filters after a view's) still narrows.
  A person filter's `"me"` is the member reading, resolved in `Rows::Query`
  when the rows are read (no member: it matches no row). `within` on a
  date, created time or updated time (and a formula giving a date) takes a
  `Field::RelativeDate` preset (`today`, `yesterday`, `tomorrow`,
  `this_week`, `past_7_days`, `next_7_days`, `this_month`, `overdue`),
  worked out on the workspace's clock and week start. A link takes
  `has_any_of` and `has_none_of` with row ids, only for a reader who may
  view the linked table (`Computed::Sources`); the refusal names neither
  the table nor whether a row exists. Rules keep to `rule_operators`: no
  relative dates and no linked rows.
- **The grid's JSON** (session cookie, CSRF token, Access; 401 signed out,
  404 without access, 422 with `errors` sentences, 409 for a conflict):
  `GET /pages/:table/rows.json` (`fields`, `rows`, `total`; `filters` and
  `sorts` as JSON text), `POST /pages/:table/rows`,
  `PATCH /pages/:row/values` (one or several cells), `DELETE /pages/:row`,
  `PATCH /pages/:row/move` (`before_id`), and the fields under
  `/pages/:table/fields`. A body of the wrong shape (values or options that
  are not an object, a choice that is neither a name nor an id and a name) is
  422 with a sentence, and the offset is at most 10,000,000. A row's title
  saves only when `page[title]` is sent. A row is `{ id, title, position, values: { key:
  value }, created_at, updated_at }`.
- **Screens** are plain HTML until the grid: "Add a table" in the sidebar and
  "Add a table inside" on a page; the table page lists its fields, one line
  each, whose controls (rename, change type with the preview, move up and
  down, delete, edit choices) load when the line is opened, so a table of
  500 fields stays a small page; and
  its rows 50 at a time with an "Add row" form; the row page has an input per
  type and the body below. Field type icons wait for the grid.

### Sharing (settled in M9)

- **Restricted pages.** A page is open (the default: every member by role)
  or restricted (`pages.restricted`). The nearest restricted page on the way
  up from a page, the page itself included, decides who gets in: members
  with a share on it (`shares`: page, member, `view` or `edit`, one per
  member per page), at the share's level capped by their role, so a viewer
  given `edit` still only views. Owners always get in. A child restricted
  with its own list replaces its parent's list below it: someone on the
  child's list but not the parent's gets into the child only. Rows cannot be
  restricted or linked (permissions on rows are Later); a table's rows,
  fields and views follow the table.
- **The access check** stays `Access` and its callers are unchanged. `allow?`
  reads the nearest restricted page from `Page#path`, the walk it already
  made, and asks for one share: one query more, only on a restricted path.
  The lists (`visible` for home, `children_of` for the sidebar and the move
  dialog, `trashed`, `rows_of`) take what the member cannot see out in SQL.
  `children_of` only checks each child's own flag against the member's
  shares, since the parent is already allowed. `visible` and `trashed` use
  `Access::HIDDEN_IDS`, one recursive query that starts from the restricted
  pages the member has no share on (the partial index `index_pages_restricted`)
  and walks down through open pages by `(parent_id, position)`. It never
  steps into a table's rows and goes at most as deep as pages nest
  (`MAX_DEPTH`; `WALK_LIMIT` only guards bad data), so it costs what the
  hidden pages hold, not the workspace. `EXPLAIN QUERY PLAN` at 5,100 pages
  shows only the partial index and the parent index. With 5,100 pages 29
  levels deep, home answers in about 6 ms and a branch 14 levels down in
  about 11 ms, each list in one query (`test/integration/sharing_scale_test.rb`).
  - *Why a recursive query and not a stored "access root" per page:* nothing
    has to be kept current. A stored root would have to change on every add,
    move, restore, restriction and delete for good, for every page and row
    beneath, and one missed path would show a private page. The query is
    already as cheap as the trash walk M2 settled on.
- **Live updates.** A branch open to every member is still signalled on the
  shared tree stream; a branch under a restricted page goes to each member
  who may view it, on their own stream (`Access.members_who_may_view`, one
  query), and so do renames. A change of sharing reloads the page's branch.
  When who may see a table can change (its sharing, a move, the trash), its
  table stream gets `{ event: "access" }`: each subscription asks Access
  again and stops streaming if the answer is no, and the message is not
  passed on to the grid. A change to a member's role or activation sends the
  same on that member's own stream (`Member#access_stream`), which every one
  of their table subscriptions also hears, so a demoted owner stops hearing
  a table restricted away from them. The member's next request is a 404.
- **Changing sharing** goes through `Sharing` (`app/models/sharing.rb`),
  for members who may edit the page, in an IMMEDIATE transaction that reads
  uncached. Restricting adds the member who restricts with `edit` (an owner
  needs no share), and a child's own list starts as a copy of the list it
  inherited. Members are added only to a page's own list; a page that
  follows another says so and links to it. No one but an owner can change
  their own share. Opening a page removes its list. A deactivated member's
  share is listed, marked, and removable: it lets nobody in, but would again
  on reactivation, and a child's own list copies it like any other.
- **"Shared with you."** A member on a page's list but not on its parent's
  cannot reach it through the tree. The sidebar lists such pages under
  "Shared with you" (`Access#outside_tree`: restricted pages with a share
  for them whose parent is in the hidden set; one query, 200 at most), and
  the "Move to…" dialog starts from the nearest page above it they may see,
  or the top level. Breadcrumbs, the move dialog and the trash name only
  ancestors the member may see (`Access#visible_ancestors`).
- **Removing a page.** A member may move a page to the trash, or delete it
  for good, only if they may edit every page under it (rows follow their
  table and are not checked one by one): `Access#allow_below?`, one query
  walked down from the page, read inside the transaction that removes it.
  Otherwise: "This page holds pages you cannot change. Ask an owner to
  delete it." The trade: that sentence admits that some page the member
  cannot see exists under a page they edit, and nothing more (not its name,
  how many, or where); without it, an editor could take a page away from
  the members it was restricted to without ever seeing it. Owners are never
  refused, and neither is the 30-day purge.
- **Moves.** A move that changes who can see a page (it starts or stops
  following a restricted page, or comes under a public link) is said in the
  "Move to…" dialog before the member confirms; a drag in the sidebar is
  refused with that sentence, pointing to the dialog. The model refuses it
  without `sharing_confirmed`, the one change to a page controller
  (`Pages::MovesController` passes it). Moving needs edit on the page and
  on the destination, as in M2. A page that reaches the top level by itself
  (restored after its parent went, or left when its parent is deleted for
  good) becomes restricted with the list it followed, so it never opens up
  on its own.
- **Public links.** One switched-on link per page (`shares` with
  `token_digest`, `revoked_at`); making a new one switches the old one off.
  A link is an explicit grant on its own page, like a member share below a
  restricted parent: restricting its page, or moving it (or a page above
  it) under a restricted page, leaves it on until someone switches it off.
  So every notice says so: restricting a page, or a move under a restricted
  page, with links at or under it names the linked pages the member may see,
  counts the rest, and offers to switch them off in the same step (those on
  pages the member may edit; the others stay on). The share page of a
  restricted page with a live link says so at the top.
  The token is `?token=` (masked in the log), shown once with "Copy link",
  and only its SHA-256 digest is kept. `Access.new(nil, link:)` views the
  linked page and everything under it up to the first restricted page below
  it, never edits, and nothing in the trash. `/public?token=` is the linked
  page, `/public/pages/:id?token=` a page, table or row under it, and
  `/public/files/:signed_id?token=` a file held by a page the link reaches,
  streamed through the app. Public pages answer HTML only; any other format
  is 404. They show no sidebar, no member names (person
  fields are left out), no forms and no scripts; they send
  `X-Robots-Tag: noindex, nofollow`, a robots meta tag and
  `Referrer-Policy: no-referrer`. Requests are limited to 300 a minute per
  address and 600 a minute per link, and answer 429 past that. A
  switched-off or unknown link answers 404.
- **Files in a body.** A file is viewable by whoever may view a page that
  holds it. A body save may refer only to files uploaded in the member's own
  session (each direct upload is marked with its session, whatever the
  browser sent) or held by a page they may view; otherwise it is refused
  with a sentence, so a copied reference cannot move a file from a page a
  member cannot see into one everyone can.

### Comments, the change log shown, notifications (settled in M10)

- **Comments** (`comments`: page, member, Action Text body, `edited_at`,
  `deleted_at`) are a flat list on any page, row or table, oldest first, never
  threaded. They are written only through `Comments::Write`
  (`app/models/comments/write.rb`), in an IMMEDIATE transaction that reads
  uncached and asks Access about the page as it is now. Any member who may
  view a page may comment (a viewer too: commenting is not editing); only the
  author edits; the author or an owner deletes. A deleted comment keeps its
  place, loses its body and reads "This comment was deleted". Anyone else
  gets 404, as for any refusal. The editor is Lexxy with a small toolbar
  (bold, italic, lists, links, code; the rest hidden by CSS) and
  `permitted-attachment-types` set to mentions only; the server refuses any
  other attachment or image in a comment, so no file can come in by paste.
- **Mentions** (`Mentions`) are Action Text attachments that name the member
  by signed global id (`Member` is attachable; `members/_mention` renders it),
  so a mention reads as the member's name now and survives a rename. Typing
  @ in a comment or a page body asks `GET /pages/:id/mentions?filter=`, which
  lists the members who may view the page (`Access.members_who_may_view`, 20
  at most) as Lexxy prompt items. A save that mentions a member who may not
  view the page, or a deactivated one, is refused with a sentence, in a
  comment and in a body, so a copied mention cannot be forged in. A public
  page shows a mention as "@member", never the name.
- **The activity panel** sits below every page, row and table (a table's
  through the layout, since `tables/show` belongs to the grid): the comment
  box, then the page's comments and its change log merged in time order, 50 at
  a time (`Activity`). "All activity" is newest first, like the log; "Comments
  only" is oldest first, as a thread reads. Paging is by a cursor (time, kind,
  id of the last entry shown) over the `(page_id, created_at)` indexes, so a
  batch costs the same queries at the 5,000th change as at the first
  (`test/integration/activity_scale_test.rb`). A notification opens its page
  at the comment's anchor; a comment older than the first batch is reached by
  "Show earlier activity".
- **The change log as sentences** (`Activity::Sentences`): "Sam changed Status
  from Quoted to Scheduled", "set … to …", "cleared … (it was …)", "ticked" and
  "unticked". A value is read with the field as it was defined when the change
  was made, from the table's own log of definitions, so a select choice reads
  by its name then, with "(now …)" when it was renamed since; a value changed
  by a retype reads its old value with the old type and its new value with
  the new. A field deleted since reads by its last name; a member by name,
  marked "(deactivated)" as in a cell; the author by name whatever their state.
  A date reads in the member's locale (`I18n.l`, `:long`; members have no
  locale of their own yet, so it is the app's, English), a date and time in
  UTC; long text as at most 60 characters before and after. A table's log
  says a field was added, renamed, moved, retyped, its choices or options
  changed, or deleted. Who made a change is named in one place,
  `Activity::Sentences.actor_name`: a member by name, a public form as
  "Public form: <name>" (M8), and a change with none as "Someone"; a rule (M12)
  as "Rule: <name>". Times in the panel are absolute (`2026-11-29 14:02`, on
  the workspace's clock, like every time a member reads: `Clock`, #49;
  `DESIGN.md` §2).
- **Live.** After a comment, a change to a row or a change to a table's
  fields commits, `Activity::Signal` sends a small `reload_frame` signal
  naming the panel's list, no content: on the page's own stream when the page
  is open to every member, or to each member who may view it on their own
  stream when it is under a restricted page (as the sidebar's branches do). A
  panel that shows the list reloads it through `GET /pages/:id/activity`,
  which asks Access.
- **Notifications** (`notifications`: member, kind, page, actor, comment or
  change, `message`, `read_at`) are made only through `Notifier`: `mention`
  (in a comment, or newly in a page body), `comment` (someone commented on a
  page the member commented on or created), `person` (a person field set to
  them, from `Rows::Write` with the logged change) and `rule`. Never for the
  actor, a deactivated member, or a member who cannot view the page when it is
  made; `Notifications::Inbox` asks again, in one query over `Access#visible`,
  whenever the list or the bell's count is read, so one about a page hidden
  since is neither listed nor counted, nor marked by "mark all read". A bulk
  retype into a person field does not notify.
- **Floods collapse.** While a member has an unread notification of a kind
  about a page, a new one of that kind replaces it and counts the times
  (`times`: "Sam mentioned you 12 times on Roof"), so it moves to the top and
  stays one row; once read, the next starts again. A mention in a page body
  notifies a member at most once a day for that page, so taking a mention out
  and putting it back does not notify again. The bell in the header shows the unread count and reloads on a
  signal on the member's own stream; the list shows 50 at a time, with mark
  read, mark all read, and a link (`GET /notifications/:id`) that marks it
  read and opens the page at the comment, or the row. `RemoveOldNotificationsJob`
  removes notifications older than 90 days, one at a time, daily at 3:30am
  (`config/recurring.yml`). There is no email and no push:
  `Notifier::Delivery.deliver` is the one marked hook every committed
  notification passes through, where a later milestone adds delivery.
- **Rules (M12) reuse it**: the "notify a member" action calls
  `Notifier.new(nil).rule_message(member, page: row, message: text, run:)`,
  which makes a `rule` notification with the message (500 characters at
  most) under the same checks, so the member sees it in the bell and the
  list; once per run, collapsing only with the same rule's (see Rules).
- **Phone.** The panel and the bell work at 360px; the header wraps onto a
  second line there when an owner's links and the bell do not fit on one.

### The grid and views (settled in M5)

- **Views** (`View`, `views`): `table_id`, `name`, `layout` (`grid`; M7 and
  M8 add theirs to `View::LAYOUTS`), `position`, and JSON text for
  `filters` and `sorts` (Rows::Query's shape), `group_by` (one
  `{ field, direction }` or null), `hidden_fields`, `field_order` and
  `field_widths`. One more column the brief did not list: `frozen_fields`,
  how many visible fields from the left stay put (1 to 10; the header menu's
  "Freeze up to here"). A new table gets a grid called "All rows"; a table
  made before views gets it when first shown (`Page::Table#default_view`).
  A table keeps at least one view and at most 100.
- **Changing views** goes through `Views::Edit` (create, update, duplicate,
  move, delete): Access for `:edit` on the table inside an IMMEDIATE
  transaction read uncached, like `Fields::Shape`. Everyone shares a view's
  settings; a viewer changes none. Each change sends `{ event: "view", view }`
  on the table's stream so other open grids of that view reload it.
  `View#apply` takes only what changed and merges it with the view as it is:
  `field_widths` merges (null removes a width), and `hide`, `show` and
  `move_field: { field, before }` change one field each; `add_sorts`
  (`{ field, direction, before | first }`), `remove_sorts` (field keys),
  `add_filters` and `remove_filters` (whole filters, matched by field,
  operator and value, or a whole group by its filters in order) change one sort or filter each, removals first; the
  other settings replace what was there. The grid sends nothing else, so one
  member hiding a field never undoes another's resize, and two members
  adding a sort at once both keep theirs.
- **Checked when saved, never built here.** `Rows::Query#problems` answers
  the sentences a view's filters, sorts and grouping would be refused with,
  without reading a row, so a view holds only what the query can answer. The
  field lists are cosmetic: unknown keys are dropped rather than refused, the
  primary field is never hidden, widths are clamped to 60 to 800 pixels.
- **Views follow the fields.** Deleting or retyping a field, or removing a
  choice, calls `Page::Table#fit_views!`: each view keeps every filter, sort
  and grouping that still passes `Rows::Query#problems` on its own and drops
  the rest, and drops the field from its lists. No view is ever invalid.
- **Grouping** is part of `Rows::Query` (`group_by:`): rows come ordered by
  the group field first, blanks last, then the value itself (so `Roof` and
  `roof`, which sort alike, still form groups of their own), then the view's
  sorts. The result carries `groups`, `{ value, count, start }` in order,
  each value read from one row of the group through its type, as cells are.
  At most 1,000 groups are listed; the rest count as one `{ more: true }`.
  A field groups when it sorts. Collapsing a group is the member's own and is
  not saved.
- **Reading through a view.** `GET /pages/:table/rows.json?view=:id` uses
  that view's filters, sorts and grouping (`filters`, `sorts` and `group_by`
  as JSON text still work without one) and answers `groups` when grouped.
  Each field in the JSON also says its `id`, `cell` (the grid's cell type,
  `Field::Type.cell`), `system`, `operators` and `sortable`. A row of a table
  with attachment fields carries `files`: its files by signed id, with name,
  type, URL and a 64px thumbnail for images. The table page sends no field
  list, so a table of 500 fields stays a small page; the grid takes the
  fields from its first block of rows.
- **Pasting** is `PATCH /pages/:table/cells` (`rows: [{ id, values }]`,
  `add: [{ values }]`, at most 500 rows): `Rows::Batch` sends each row
  through `Rows::Write` in its own transaction, partially
  (`update(..., partial: true)`, `create_partial`): a value its field refuses
  is reported as `{ row, field, message }` and the row's other values still
  save. The answer has the rows as written, the rows added, `refused` and
  `saved` (values accepted). Existing rows are updated one transaction per
  row; new rows are added by `Rows::Write#create_rows` (below).
- **Many rows at once, still one write path.** `Rows::Write#create_rows`
  adds rows 200 to a transaction (`CHUNK`): Access, the fields and the
  positions once per chunk, the rows in one `INSERT` (`Rows::Write::Insert`)
  and their changes in another, one signal naming them all. `create` is a
  list of one. Measured: 2,000 rows one at a time took 7.4 s here (17.4 s
  with development's debug logging, which is most of the 21 s reported):
  about 3.7 ms each, of which 1.8 ms was SQL (12 statements) and the rest
  Active Record building the page, re-reading the table and fields, and
  inserting the change log row by row. `create_rows` adds the same 2,000 in
  1.3 s. `Rows::Write#clear` blanks fields in many rows the same way (one
  `json_remove` per chunk, every old value logged), for clearing a selection.
- **A page, a table, a row: one way each.** `Page.add` adds plain pages
  only; a table comes from `Page.add_table` (with its primary field and its
  first view) and a row from `Rows::Write`. Creating a table or a row with
  Active Record any other way is refused by a validation, and a page's kind
  never changes once it exists (`attr_readonly`: assigning it raises).
- **Clearing a selection** is `POST /pages/:table/clear` (`row_ids` for
  the rows the grid has loaded; `view` and `ranges` of `[first, last,
  first_id, last_id]` places for the rest, read with the grid's filters
  and sorts; `fields`), and the bulk actions name rows the same
  way (#94). `Rows::Selection` works out the ids when the member confirms
  and refuses with 409 when other rows are now at a range's ends, so the
  selection counts, not what the browser has loaded, and those ids are the
  rows cleared even if the view changes later. Up to 500 rows are cleared in the request; more in a
  `BulkTask`. The grid asks first above 1,000 cells.
- **Background tasks** (`BulkTask`, `bulk_tasks`, run by `BulkTaskJob`) are
  the shape for any work too big for a request; M13's import is meant to be
  the next kind. A task keeps what it was asked to do, captured at the start
  (`items` in order, `options`), how far it got (`done` of `total`) and what
  came of it (`count`, a `message`). It works a chunk of 200 at a time
  through its kind's class (`KINDS`; `Rows::Clear` for "clear") and saves
  its progress after each, so a retry, a restart or a member asking carries
  on from there; a kind's chunk must be safe to do twice. A failure is
  retried (5 attempts, waiting longer each time); after that, or at once
  when its member may no longer change the table, it stops with a sentence
  in its kind's words ("Clearing stopped after 3,200 of 10,003 rows. The rest
  were not changed."). Every change goes out as `{ event: "task", task }` on
  the table's stream. `GET /pages/:table/tasks/:id` answers where it is and
  starts again a task left queued or running for a minute with no progress
  (its process ended); `POST …/tasks/:id/resumption` lets an editor do the
  rest of a stopped one. `GET /api/v1/tasks/:id` and MCP's `read_task` read any
  task the same way (`Api::Tasks`). The grid shows the progress, asks for the task
  after 10 quiet seconds and on reconnecting, and offers "Clear the rest"
  when it stopped. Solid Queue runs the job in production (it needs its
  worker, M15); development uses Rails' in-process queue.
- **Choices** are added one at a time: `POST
  /pages/:table/fields/:field/choices` (`Fields::Shape#add_choice`) appends
  inside the transaction, or answers the choice already there, so two
  members adding at once both keep theirs; the grid never sends a list of
  choices. A blank, missing or non-text name is refused with a sentence.
  The field form's choice list names the choices it showed
  (`choices_shown`), and only those it showed and left out are removed.
- **The grid** is `grid_controller.js` and the modules in
  `app/javascript/grid` (pinned under `grid/`): `grid.js` wires it (page
  structure, row source, columns, saving the view) and mixes in one module
  per job: `render`, `selection`, `keys`, `groups`, `footer`, `editing`,
  `clipboard`, `header`, `row_actions` and `changes`;
  `rows.js` caches blocks of 200; `columns.js` lays fields out; `toolbar.js`,
  `menu.js`, `live.js`. Lines are 32px; 8 lines either side of the screen
  are drawn; with more than 40 fields only the fields on screen (and two
  either side) are. How a type is drawn, copied and edited is a cell type in
  `grid/cells` and an editor in `grid/editors`, registered by name; M6's
  computed fields are new entries there, not changes to the core.
- **Keys** follow the ARIA grid pattern with roving focus. The header is a
  line of its own (Up from the first row), so every header menu and "+" (add
  a field, counted in `aria-colcount` for editors) is reachable; a group
  heading is a line too, and Enter or Space folds it. Beyond the brief's
  list: Ctrl/Cmd+Enter opens the row beside the grid, Shift+F10 or the menu
  key opens the row or header menu, and Tab wraps to the next row and leaves
  the grid at either end. The header menu also has Move left and right, and
  Wider and Narrower, the keyboard's way to reorder and resize.
- **Saving a cell** sends what was typed (a number stays text; the server's
  cast decides) and `expected`, the value the edit began from, so a value
  someone else changed first answers 409: the cell goes back to theirs and
  offers "Keep mine". The cell shows the new value at once and goes back,
  with the server's sentence beside it, when refused. A value heard for a
  cell being edited is held, never drawn under the cursor, and shown when
  the edit is cancelled. An open editor owns the row's id, the field and the
  value it began from, so it saves even when the row cache is dropped or
  read again under it (a new sort, a refresh); a row trashed meanwhile is
  said so, with the member's text to copy. Afterwards the active cell follows
  the row it edited, and Enter moves down only while the next line is still
  the row that was below it. An edit that cannot be saved (its row trashed,
  its field deleted or hidden, the table out of reach) says why, naming the
  field, and gives the typed text back with a Copy button; when the columns
  move, the open editor moves with its field. A typed key is checked before
  any editor opens, so it is typed once: into the editor as its first
  character, or, for the date input (which takes no text from a script), by
  the browser once the input has focus. Text that comes with no usable key
  (an input method's composition, text inserted by the browser or an
  assistive tool) reaches the active cell, which is `contenteditable` (with
  no caret) while it can take text, and opens the editor holding it; focus
  stays on the cell, as the grid pattern wants.
- **Live.** A changed value updates the cached row and the cell on screen,
  highlighted when someone else made it; one that matches what the grid
  already shows (its own edit coming back) changes nothing. Rows added,
  removed or moved read the lines on screen again, and so does a
  reconnection. A change to a field the view filters, sorts or groups by
  shows "Rows have changed" with a Refresh button instead of moving rows.
  When `TableChannel`'s recheck finds the member may no longer see the
  table (M9), it sends one `{ event: "closed" }` before it stops streaming;
  the grid, and any 404 for its rows, empties the grid, stops editing and
  says the table is no longer available, once, with no retries.
- **Copying** gives text that pastes back as the same value: numbers as plain
  digits (currency without its symbol, so a spreadsheet reads a number),
  dates as `2026-11-29` or `2026-11-29 14:02:05`, choices and people by
  name. A selection reaching rows not loaded loads them first (up to 10,000
  rows, said when it stops there) and copies through the Clipboard API; a
  browser without it (plain HTTP) is asked to copy again. Pasting one value,
  or a block that fits the selection a whole number of times, fills the
  selection; any other block goes once, from its top left, and the pasted
  area is then selected from its top. Pasting more than 20 new rows asks
  first. A checkbox groups as "Ticked" and "Not ticked".
- **Reading rows that fail.** Each block's state is kept in one place
  (`RowSource#blocks`: absent, loading with its request, loaded, or failed
  with its retry), and an answer fills a block only while its own request
  still owns it; a reset or a refresh drops what it makes stale, retries
  included. So no block is ever left loading with nothing on its way. A
  block that does not load, whether on scrolling, a live signal's refresh or
  a reconnection, keeps what it showed (or placeholders) and is asked for
  again after 1 s, then 2, 4 and on to 30 s, with "Could not load these
  rows. Trying again…" and a Try now button until it loads.
- **Opening a row** shows the row page in a Turbo Frame (`row_panel`) beside
  the grid; its form saves inside the panel and its links leave for the whole
  page. The table page lost M4's paged list of rows; its field list stays,
  folded under the grid, as the full form for each field.

### Forms and embedded views (settled in M8)

- **Layouts are a registry.** `View::Layouts` (`app/models/view/layouts.rb`)
  has one line per layout: its name, label, the partial that draws it on the
  table page and the partial that draws it embedded in a body (none: the
  embed is a link to open the view). `View::LAYOUTS` is read from it, the
  table page renders the layout's partial, and the view tabs offer "Add a
  …" for each layout after the grid. M7 adds board and calendar with one
  line each. A view's layout is fixed when it is made (`Views::Edit#create`
  takes `layout`).
- **A form** is a view with layout `form`; its settings are JSON in
  `views.form_settings` (`View::Form`): title, introduction and the message
  after sending (plain text), and the fields shown, in order, each with its
  own label, help text and required flag. Until a member changes the list,
  every field a member fills in appears, in table order. System fields and
  computed fields (a type answering `computed?`, M6) never appear. Each part
  changes on its own through `Views::Edit#update` (`form: { title… }`,
  `form: { field: { key, shown, label, help, required } }`,
  `form: { move: { field, direction } }`), so two members changing different
  fields both keep theirs. A change of the wrong shape (a list or object
  where text goes, anything but true or false for a flag, a move that is
  not up or down) is refused whole with a sentence (422) and stores nothing.
  The title falls back to the view's name, never the table's, and the
  settings show, beside the public link's switch, the public form exactly as
  a stranger sees it. A duplicate keeps the settings, never the link.
- **Sending** is `Forms::Submission`: only the fields on the form are taken,
  the form's own checks run first (required, 200 KB of text), then one row is
  created through `Rows::Write`, so casting and validation are the field
  types'. Problems come back by field key as sentences (`Rows::Write`'s
  refused result now carries `refused` by key, as a partial write's does) and
  the form shows them beside their fields, with what was typed (files are
  never kept: the form says to choose them again). Each field uses the row
  page's input (`rows/_input`, which now takes a label, a required marker, an
  id prefix and `aria-describedby`), so a new type's input appears on forms
  without changes here.
- **Members** who may edit the table send it from its tab or from a page
  that embeds it (`POST /pages/:table/views/:view/submission`); the row is
  theirs in the log. A viewer sees the form disabled. The form sits in a
  Turbo Frame (`form_<id>`): sent, it shows its message in place; refused,
  the server answers 422 with the form page, whose frame Turbo takes.
- **Public forms.** `POST|DELETE /pages/:table/views/:view/form_link`
  switches a link on (a new one replaces the old) or off; the token is
  `?token=` (masked in the log), shown once with "Copy link", and only its
  SHA-256 digest is kept (`views.form_token_digest`). `/public/form?token=`
  shows the form and nothing else, signed out, in the public layout (no
  sidebar, no scripts, `noindex`): a public form offers only the types in
  `View::Form::PUBLIC_TYPES`, so never a person field (it would list the
  members) nor a link field (another table's rows), and files only when the
  form's settings allow them. Select fields show their choices.
- **The form actor.** A public form acts as itself, never as a member:
  `Access.new(nil, form: view)` may edit the form's table only (adding a row
  is editing it) and nothing else, never views anything, and only while the
  link is on and neither the table nor any page above it is restricted; a
  trashed table is refused as for anyone. `Rows::Write.new(nil, form: view)`
  re-reads the form inside its transaction (a link switched off a moment ago
  is off) and refuses every write but adding rows. A switched-off,
  regenerated or unknown link answers 404, as does a form whose table is
  trashed or restricted. How it is recorded is in §5.
- **Abuse limits on a public form.** Besides the public link limits (300 a
  minute per address, 600 per link), every attempt to send counts against
  its address, 10 in 10 minutes; only rows actually added count against the
  form, 100 in 10 minutes (both 429). So junk, refused values and honeypot
  hits from many addresses cannot lock a form. The trade, accepted: real
  rows sent from many addresses can use a form's limit up for the rest of
  the window, which is what the limit is for (it stops a flood of rows), and
  two sends at the very end of a window can both pass the check. A request
  over 1 MB, plus the files the form takes, is refused with a sentence (413)
  by `Datum::PublicFormLimit`, a Rack middleware for that one path, before
  Rails reads or parses it: on its Content-Length, or for a body sent in
  chunks by reading it only up to the limit. A honeypot input hidden from
  people makes a robot's submission look sent while nothing is written. Files are off by default; when allowed, at most 3 per submission,
  10 MB each, of PNG, JPEG, GIF, WebP, PDF, plain text or CSV as read from
  the file's own bytes (Marcel), never the type the browser claims; only new
  files are taken, never a signed id of a stored one. A file sent is
  attached to the row and served only to members who may view the table;
  nothing about it is shown back to the public.
- **CSRF.** The public form must work without a session, so
  `Public::FormsController#create` alone skips Rails' token check
  (`skip_forgery_protection only: :create`); the form is rendered without a
  token and without starting a session or cookie. It is safe because the
  request is acted on as the form: no session or cookie is read, the token in
  the URL is what grants anything, and a forged post from another site can do
  only what anyone holding the link can do by posting it. Every other write
  keeps its check: `test/integration/csrf_test.rb` reads the route list and
  sends a forged request to every non-GET route.
- **Embedded views** are Action Text attachments: `View` is attachable
  (content type `application/vnd.datum.view`), so the body stores
  `<action-text-attachment sgid content-type>` and nothing else (a few
  hundred bytes; the editor's `content` copy is dropped when the body is
  saved, so no table name is stored). A member who may edit a page
  adds one with "Insert a view" below the editor: a dialog lists the tables
  they may view (200 at a time, found by name), then a table's views, and
  puts the attachment at the caret (`embed_picker_controller.js`, Lexxy's
  `contents.insertHtml`). Saving a body that adds an embed of a table the
  member may not view is refused with a sentence, as a forged mention is.
- **What a body may hold** is decided when it is saved, by what each
  attachment's signed id resolves to, never by an attribute the browser
  sent (`Page::Body::Attachments`): a stored file (M2/M9's rule), a mention
  of a member (M10's) or a view (this one's), each new one checked by its
  rule. Anything else (an image from another site, HTML pasted as an
  attachment, a forged or unknown reference, a row) is refused with a
  sentence; a reference already stored whose thing was deleted since stays,
  so the page can still be edited. Every stored tag is normalised to carry
  the content type of what it refers to. Rendering finds embeds by what
  Action Text drew for them (the view's card), not by the tag, and an
  attachment's content type falls back to what it refers to
  (`config/initializers/action_text_attachments.rb`), so no stored tag can
  make a page fail to open.
- **Drawn live, after the sanitiser.** Action Text sanitises a body after
  rendering its attachments, which would strip a live grid or form; so
  `action_text/contents/_content` renders the body as usual with each embed
  as a small card, and `EmbedsHelper` then replaces each embed with
  `embeds/_embed`, drawn for whoever is looking through the request's own
  Access (`Embeds.state`): a member who may view the table gets the layout's
  embed partial (a grid is M5's grid with no side panel, in a 400px frame of
  its own scroll, opening a row as its page; a form is the form); a layout
  without one (M7's, until it adds one) is a link to open the view; a reader
  who may not view the table sees "A table you cannot see" and nothing of its
  name; a deleted view or trashed table, "This view is no longer available".
  The signed id is not sent back. In the editor an embed is the card, for
  that member, so the editor never runs a grid inside Lexical; a body with
  embeds therefore opens shown, with "Edit the body" (`?edit=body`) for the
  editor and "Done editing" back. Several embeds on a page, and a table's
  own grid in one of its rows, work like any other. A grid, embedded or on
  its tab, that hears of rows someone else added outside the lines on screen
  says "1 new row" under it, with Show to go there, and counts them.
- **HTML only.** A page (`GET /pages/:id`) and its activity answer 406 to a
  request that does not take HTML (`HtmlOnly`), rather than failing on a
  missing template; a Turbo request that also takes a stream takes HTML.
- **Through a public page link** the page renders through the link's Access,
  with `public/overrides/embeds/_embed`: an embed of a table under the same
  link is a plain list of its first 20 rows (the view's filters and sorts, no
  person fields, no forms, no scripts); any other is the placeholder.
- **Bounded.** The page sends a grid's frame, not its rows: the grid reads a
  block of 200 as JSON, as on its tab. Five embeds of a 10,000 row table
  read no rows with the page, and one block each after
  (`test/integration/embeds_test.rb`); through a public link, 20 each.

### Links, lookups, rollups and formulas (settled in M6)

- **Four field types, registered.** `link`, `lookup`, `rollup` and
  `formula` are classes in `app/models/field/types` named in `Field::TYPES`;
  lookups, rollups and formulas are `Field::COMPUTED` (read only, shown with
  `--accent` on their icon). The grid draws them through new entries in its
  cell registry (`grid/cells/link.js`, `grid/cells/computed.js`) and edits a
  link with a new editor (`grid/editors/link.js`). The grid's core changed in
  four small, marked places: the header adds the accent class for a
  computed field, `editing.js` has `saveLinks` beside `saveFiles` (and says
  "worked out" rather than "set" for a computed field), `grid.js` passes
  `saveLinks` and the table id in the editors' `ctx`, and `menu.js` exports
  `reposition` for a panel that grows. Computed types cannot be retyped to or
  from, nor can a link: a new field does it plainly.
- **Links.** The `links` table (field, from row, to row, position) is the
  source of truth, with one line per side: a link from a job to a customer
  is a line for the job's link field and a line back for its partner. Every
  link field has a partner on the other table (options `table`, `partner`,
  `many`), made with it and named after this table (`Jobs`, or `Jobs 2`; a
  link to the same table names its partner "… (from)"). Where some member who
  may view the other table may not view this one (`Access.as_open_as?`), the
  partner is named "Linked rows" instead, since a field has one
  name for all its readers (#144); a field already made is never renamed when
  sharing changes. Renaming one leaves
  the other alone; deleting one deletes both, and needs edit on both tables.
  A row's `vals` mirror its lines (a list of row ids in order), so a block
  of rows reads without a join. `many: false` takes one row; when the
  partner takes one row, linking a row there moves it (the row it left loses
  it too). Changing to one row is refused while some row links to several.
- **Writing a link** goes through `Rows::Write` like any value: a list of ids
  (replacing it), `{ add: [ids] }` or `{ remove: [ids] }` (what the grid
  sends, one at a time, so two members never overwrite each other's list), or
  text (a paste: rows by title, then titles separated by commas). Its cast
  takes the writer's `Access` (`Cast` passes it to a type that
  `takes_access?`): only live rows of a table the member may view. In the
  same transaction `Rows::Write::Links` writes the row's lines again, adds or
  removes the lines back, sets each row on the other side from its lines
  (read from the database, never from a list read earlier) and logs that
  change too, since a link is an edit of both rows. The change log reads
  "Sam linked Maple Street deck to Acme Builders" (and "unlinked … from …"),
  titles read now, rows of a table the reader may not view counted. Rows
  added in one chunk have their links written in a few statements for all
  of them (`Links#created`), and the rows on the other side are mirrored
  once per chunk: 2,000 jobs linked to one customer are added in about
  2.6 s here, against 10.8 s one link at a time.
- **The trash and deleting for good.** A row in the trash keeps its lines and
  drops out of what links, lookups and rollups show; restored, it comes back
  (the rows linked to it are worked out again either way). A row deleted for
  good takes its lines with it (foreign keys cascade) and
  `Rows::Write#deleting_rows`, called by `Page::Trash`, sets the lists of
  the rows that linked to it, unlogged. A table deleted for good leaves its
  partners' link fields on the other tables, linking to nothing; an editor
  deletes them.
- **Lookups and rollups** read one field of the linked rows through one link
  field of their own table (options `link` and `field`; a rollup also
  `function`: sum, average, min, max, count, count filled, and `decimals` and
  `format`). A lookup shows plain values: not a link, another lookup or files
  (two links in one field is not in v1; a formula can read a lookup). Sum and
  average take numbers (a rollup or a number formula too), min and max also
  dates. No linked rows gives blank, except the counts (0).
- **Formulas.** The options hold `formula` in canonical form (field keys,
  `Formula.compile(...).canonical`), `result_type` from the engine, and
  `decimals` and `format` (number, currency or percent). A formula is
  compiled from its display text (current names) by `Computed::Formulas`,
  cached per process by formula and field list; names are unique in a table
  ignoring capitals, so the display text always resolves to the same fields.
  The result type decides the cell (`formula_number` lines up as a number),
  the filter operators and sorting, through a stand-in field of that type
  (`Field::Types::Computed#shown_as`). `Computed::Values` is the one place
  datum's types meet the engine's value types: a checkbox is TRUE or FALSE,
  never blank; a select gives its choice's name, a person their name, a
  link its rows' titles, a lookup its list, a percent the number shown.
  Results are stored as JSON: numbers to 15 significant digits, dates as
  ISO text, FALSE as false, and an error as `{ error, kind, root }`, so a
  formula reading it gets the same error, naming the field.
- **Loops** are refused when saved, across tables: `Computed::Graph` puts
  every lookup, rollup and formula of the workspace (keys are unique across
  tables) into `Formula::Graph`, a lookup or rollup reading the linked
  table's field, so a loop through a lookup and a rollup on two tables is
  refused like one between two formulas, with the engine's sentence (fields
  on another table are named "Total (in Customers)").
- **Recalculation** is in `after_write`, the write path's hook, inside the
  write's transaction (`Rows::Write::Recalc`): a queue of items, each some
  rows of one table and the keys that changed. Each works out the lookups
  and rollups reading through a changed link, then the formulas the change
  reaches in the graph's order (with those that read the time, for rows a
  member wrote), writes what changed in one statement per batch, and follows
  the links: rows on the other side whose lookups or rollups read a changed
  field (or whose formulas read the link's titles, when a title changed)
  become the next items. Worked-out values are not logged. The written row's
  own signal carries its new values; other rows' go in one
  `{ event: "recalculated", values, reread }` signal per table. A value that
  comes from another table (a link's titles, a lookup, a rollup, a formula
  reading them) is never in a signal, since not every member who hears it may
  see that table: the grid reads those rows again through Access.
- **Bounded.** A write works out at most `Recalc::FANOUT` (300) rows beyond
  the rows written; the rest of an item go to a `BulkTask` of kind
  `recalculate` (`Rows::Recalculation`), done in chunks after commit. Until a
  task reaches a row, its JSON carries `recalculating: true` and its computed
  cells read "Recalculating…". Renaming a customer with 2,000 jobs returns in
  well under a second and ends with every value right
  (`test/integration/recalc_fanout_test.rb`). Adding a computed field,
  changing what it reads, or deleting or retyping a field it reads works the
  whole table out again: at once up to 500 rows, otherwise in a task whose
  progress the grid that made the change shows.
- **Deleting what a formula reads.** Deleting a field marks each reader
  `broken` with a sentence naming it ("Qty was deleted, and this formula reads
  it. Change the formula to take it out."), which every row then shows; the
  delete warning names the readers first (`Fields::Shape#readers`, also in
  the retype preview). Saving the formula again clears it. A broken formula
  stays a node of the graph whose value is its error (`Computed::Plan::Broken`),
  so what reads it, here and through lookups and rollups on other tables,
  becomes an error naming it ("Margin has an error: …") and is worked out
  again once it is fixed. A lookup or rollup reading an error is that error.
  A formula reads another formula's value as stored and read back (an error
  stays one, a number has its 15 digits), never the engine's raw result, so
  a value is the same whether the row was worked out by a new field, a row
  write or the whole table; the oracle test checks all three.
- **Values that cannot be stored never stop a write.** A number is stored to
  15 significant digits below 10^15; anything else a formula or rollup gives
  (too large, not finite) is an error value, "The result is too large to
  store"; text past 100,000 characters (a long text's limit) is "The result
  is too long". Each row is worked out on its own: one that raises shows "datum
  could not work this value out" in those fields, and the rest of the
  write, the member's edit included, goes on.
- **Errors in queries.** A computed field's SQL reads an error as blank and
  its sort puts errors after the blanks, so errors sort last either way; a
  comparison never matches an error; "is an error" (`is_error`) and "is not
  empty" do. Grouped (`Field::Type#group_sql`), blanks are one group and
  errors another, after it.
- **A linked table deleted.** In the trash, its links show "Clients is in the
  trash" (to a member who could restore it). Deleted for good, the link fields
  on other tables that link to it go too (`Fields::Unlink`): their values are
  removed and logged by the member deleting, the deletion is logged on each
  table, and their readers show "The table Customer linked to was deleted." (naming the link, never the table, since the sentence is stored for every reader). The trash's
  confirmation names those fields first. The 30-day purge does the same,
  unlogged.
- **Large link writes.** Link sync is set-based (a few statements however
  many rows a list names). One write changes at most 500 links in a cell
  (`Rows::Write::LinkChanges::LIMIT`); the rest go to a `BulkTask` of kind
  `link` (`Rows::LinkChanges`) that makes them through the write path in
  chunks with progress. A paste is at most 500 rows (`Rows::Batch`), each its
  own short transaction. A write that meets a busy database is tried once
  more, then answers 503 "The workspace is busy. Try again in a moment."
  (`BusyWorkspace`), which the grid asks again after 1 s and 2 s.
- **A paste's linked work, once.** `Rows::Batch` writes each row in its own
  transaction with its own computed values and its links' other side, and
  collects what those rows reach on other tables to work out once at the end
  (`Rows::Write#deferring_linked`, `Computed::Later`). Plans are kept for the
  writer's life, checked against each table's fields with one small query
  (`Computed::Plans`). Profile of 500 updated rows in a table feeding two
  levels of rollups (Materials -> Jobs -> Customers), on a loaded machine:
  16.5 s before, 7.2 s after; the same paste into a plain table with no links
  or formulas takes 6.25 s, so M6 adds about 1 s and the rest is M5's
  per-row write (an IMMEDIATE transaction, the access walk, reloading the
  fields, casting, logging and the signal). The cost before was rebuilding
  three plans and looking partners up one query at a time per row, and
  working out the job's and customer's rollups once per row.
- **Restarts.** `ResumeTasksJob` starts again tasks whose process ended,
  whatever started them: once when the app server boots (all unfinished
  tasks where jobs run inside the app's process, as in development; the
  stale ones where Solid Queue runs them) and every minute wherever Solid
  Queue runs recurring tasks (`config/recurring.yml`, development and
  production).
- **A wrong time zone stops the boot.** `config/initializers/time_zone.rb`
  refuses to start with a `DATUM_TIME_ZONE` that is not a zone, naming the
  variable and its value.
- **One way out.** A row's values and a table's definitions leave the
  server for a member only through `Computed::Shown` and `Computed::Reading`,
  which apply the rule below: the grid's rows, fields and views JSON, the
  row page, its form's `expected` (only values the member may write: no
  computed value, no link to a table they may not view) and the side panel;
  the paste and clear answers; the live signal leaves out values from other
  tables altogether. A saved view's filters, sorts and grouping on a field
  hidden from the member are left out of the view sent to them.
  `test/integration/hidden_values_test.rb` reads every page and answer an
  editor can reach for such a row and finds none of the hidden values,
  titles or the table's name. With M8: forms never take a lookup, rollup or
  formula (`View::Form` leaves out every field datum sets), a public form
  never offers a link (it would show another table's rows; the form settings
  say so), and a member's form offers no rows of a linked table they may not
  view ("Links to rows you cannot see."); an embedded grid reads through the
  same JSON; through a public link an embed's cells read through
  `Computed::Reading` with the link's access, and a view filtered or sorted
  by a field the link may not use shows its placeholder. M7's board and
  calendar follow the same rule (their section says how).
- **Who sees what: one rule.** A member may see or use a field's value only
  if they may view every table it is derived from (`Computed::Sources`: a
  link's table; a lookup's or rollup's table and whatever the field it reads
  is derived from; for a formula, everything it reads, transitively across
  tables), worked out once per field definition. For anyone else the cell
  shows only a count (`Computed::Reading`: `{ hidden: n }`, "2 rows you cannot
  see", or "Clients is in the trash" for a member who could restore it), and
  the field cannot be filtered, sorted or grouped by (`Rows::Query`), shown in
  the formula editor's preview (`Computed::Check`), nor read by a link,
  lookup, rollup or formula they make or change (`Fields::Shape`). The
  refusal names the field, never the other table: "You cannot filter by Cust
  phone: it shows data you do not have access to." A saved view that
  filters, sorts or groups by such a field answers that sentence in place of
  rows for that member; `Views::Edit` refuses only what a change adds, so they
  can still rename it. Titles are read in one query per block, at most 20
  per cell with how many more. The link editor's search
  (`GET …/fields/:id/link_rows`, 20 rows, recent first with nothing typed)
  answers 404 to anyone else, and linking by title or id asks Access before
  looking anything up, with one sentence either way ("Customer links to rows
  you cannot see."). Every write to a link, by any path (a cell, a paste,
  clearing a selection), makes the same check
  (`Field::Types::Link#writable_by?`); clearing refuses such a link, and a
  computed field, by name, as a paste refuses a cell. Deleting or trashing a
  row is not a write to its links: the member may delete their row, and its
  links go with it. A table is named to a member only if they may view it,
  otherwise "a table you cannot see" (`Computed::Sources#table_name`): in
  the field list, the field controls, the delete warnings and a link to a
  table id that is hidden or missing ("Peek needs a table you can change to
  link to.", the same either way).
- **`TODAY()` and `NOW()`** are worked out when the row is written and by
  `RecalculateTodayJob`, daily at 12:05am in the workspace's time zone
  (`config/recurring.yml`), each table and each chunk of rows on its own.
  The zone is `Datum.time_zone`, read from `DATUM_TIME_ZONE` (UTC when
  unset): one method, so it can become a workspace setting (§9). M15 made
  it one, and the job looks every 15 minutes for the date to move on
  ("Running it").
- **The formula editor** (`grid/formula_editor.js`, in the grid's panels and,
  through `formula_editor_controller.js`, in the field form) checks the text
  on the server as the member types (`GET /pages/:table/formula`,
  `Computed::Check`): the engine's sentence with its position marked, the
  result type, the first five rows' results, and with `catalog=1` the
  table's fields and the functions with their one-line help, read from
  `docs/FORMULAS.md` (`Computed::Help`: the first sentence under each
  function's heading), the file the engine's docs test checks.

### Boards and calendars (settled in M7)

- **Two lines in `View::Layouts`**: `board` (`tables/board`) and `calendar`
  (`tables/calendar`), with no embed partial, so an embedded board or
  calendar is M8's link to open the view. A live embed would need the board
  and calendar JSON to answer through a public page link, ids unique across
  several embeds on a page, and no side panel; left for later. A view's
  layout never changes (`attr_readonly`); a duplicate keeps it. The view tabs
  offer "Add a view" (a grid), "Add a form", and "Add a board" and "Add a
  calendar", each a small form that chooses its field first.
- **A board** groups by `group_by`, which for a board must be a single
  select field (refused with a sentence otherwise). A new board takes the
  table's first single select; a table with none is offered to add one in
  the same form (`new_field: { name, choices }`, added through
  `Fields::Shape`). Columns are the field's choices in order, then
  `View::NO_VALUE` ("No value"). Deleting or retyping the field drops
  `group_by` (`fit_to_fields!`), so the board stays valid and asks for
  another field. `hidden_columns` and `collapsed_columns` hold column ids;
  `card_fields` the fields on cards (at most 6, never the primary field,
  whose value is the card's title). New columns in `views` for these:
  `card_fields`, `hidden_columns`, `collapsed_columns`, `date_field`,
  `end_date_field`. Each list changes one item at a time
  (`show_on_cards`/`hide_on_cards`, `hide_columns`/`show_columns`,
  `collapse_columns`/`expand_columns`), as the grid's lists do.
- **Reading a board** is `Views::Board` over `Rows::Query`: counts from the
  query's grouping, and each column's cards with the view's filters plus one
  for the column, 50 at a time (`GET /pages/:table/views/:view/board.json`;
  `column=` and `offset=` for more). The first read sends at most 50 cards
  per shown, open column: 150 for 10,000 rows in three columns.
- **Moving a card** is one write through `Rows::Write`: to another column,
  `PATCH /pages/:row/values` with `expected` (a card someone else moved first
  answers 409) and, when the view has no sort, `before_id` (the card below it;
  empty for last), which `Rows::Write#update_and_move` does in one
  transaction, so a refused place leaves the value unsaved too. Within a
  column, `PATCH /pages/:row/move`. A row in the trash cannot be moved
  before (422 with a sentence). At the end of a fully loaded column the row
  goes last in the table, which is last in the column. The card moves at once
  and goes back, with the server's sentence, when refused. A dropped choice
  deleted meanwhile says "That choice of Status was deleted." (a choice id is
  never shown). Every parameter of the board, calendar and workspace
  endpoints that is not text is refused with a sentence.
- **A card just added** at the foot of a column whose rows are not all loaded
  (or a sorted one) may belong further down than is loaded. It stays in view,
  drawn at the column's foot below "Show more" with a note ("Just added. It
  takes its place in this view's order when you move on."), until the member
  moves on (adds or moves a card, changes the view) or its place is loaded.
  In a column that is all loaded and has no sort its place is the foot, so
  there is no note. Closing its panel brings focus back to its card.
- **Reads and writes in order.** A read of the layout's rows that a write
  overtakes (a move, an add) is dropped and made again after the write, so
  an answer from before the write never draws over it. Menus, keys and drops
  act on the columns as they are when they act, not as they were drawn.
- **The board updates in place.** Each column's section and each card are
  kept by id; a card is built again only when its row, column or note
  changed, and children are put in order without taking out the ones already
  in place. So a read after someone else's change (or the echo of the
  member's own) keeps their focused card, an open menu's anchor and each
  column's scroll. The calendar is drawn again whole (a month is at most 42
  days) and puts focus back on the day or entry that had it.
- **No back swipe.** While a board or calendar is on the page,
  `overscroll-behavior-x: none` on the page keeps a sideways swipe from
  becoming the browser's back gesture.
- **A calendar** places rows by `date_field` and, with `end_date_field`,
  spans them to it; both must be date fields. A new calendar takes the first
  date field. `Rows::Query` takes a date range (`within:`): rows whose date is
  before `to` and whose date, or end date, is `from` or later, so a row that
  starts before the month and ends in it is read. `from` and `to` are cast by
  each field's type: the browser sends its own midnights with their offset
  (`2026-11-01T00:00:00-05:00`), which a date-only field reads as the date
  and a field with a time as an instant. `GET …/calendar.json` (`from`, `to`,
  500 rows a page; `undated=1` for rows with no date, 50 a page; no range
  means this month at the workspace). An end date before the date shows the row on its
  date only.
- **Time zones.** A member's time zone was the browser's; since #49 (v0.1.1)
  it is the workspace's, everywhere (`Clock`, `app/javascript/clock.js`). A date-only value is
  a day and never shifts; a value with a time shows on the day and at the
  time it is where the member is. Dragging keeps the time of day there (a
  row dropped from the "No date" list onto a field with a time gets 9:00).
  Dragging a spanning row by any of its days moves it and its end by the same
  number of days; dragging its end moves the end only, never before its date.
- **The week start** is the workspace's one setting so far (`Workspace`, one
  row, `week_start` 0 Sunday to 6 Saturday), changed by owners on the members
  page (`PATCH /workspace`).
- **The range is in the URL**: `?month=2026-11` or `?week=2026-11-23` (the
  week's first day), replaced as the member moves, so a link opens the same
  days.
- **Keys.** Board: every card is a tab stop; arrows move between cards and
  columns, Enter opens the row beside the board, Shift+F10 or the card's
  button opens its menu (Move to each other column, Move up, Move down).
  Calendar: the days are an ARIA grid with one tab stop; arrows move by day
  and week (crossing into the next month or week), Page Up and Down by
  month, Enter opens the day's rows (each with a Move to date control and
  "Add a row on this day"), and Enter or a double click on an empty day adds
  a row there. A month day shows 3 entries before "+N more"; a week day 12.
  A day's list is a panel at most 480px tall that scrolls, showing 50 rows
  at a time (more as it scrolls to its end, or with Show more).
- **Live.** Both listen on the table's stream and read their rows again on a
  signal (a burst makes one read), keeping each column's loaded cards; while
  the member drags, or a move is being saved, the read waits for the drop.
  The member's own change coming back is already shown and reads nothing.
- **Phone width.** The board snaps one column at a time; below the phone
  breakpoint the calendar is a list of the days with rows (M14 below).
- **Touch.** Drag is pointer events, not HTML drag and drop. With a mouse a
  press becomes a drag after 5px of movement; with a finger, after a press
  held still for 400 ms, so a plain swipe still scrolls the column or the
  page. Over the board and the calendar the browser pans only up and down
  (`touch-action: pan-y`), so a sideways finger is never the browser's
  gesture and cannot become its back swipe, on any browser version (Chrome
  158 took a sideways swipe on a card as history navigation despite
  `overscroll-behavior`); the board pans its columns sideways itself
  (`Board#pan`) and settles on the nearest column, the next one after a long
  swipe. Once a touch drag has started, a non-passive `touchmove` listener
  stops the page scrolling and the long-press menu. The "Move to" menu stays
  the other way to move a card.
- **Values from tables the member may not view (M6's rule).** The board's
  and calendar's JSON send rows through `Rows::Json` with the member's access
  and the view and fields through `Computed::Shown`, so a card or entry draws
  a hidden value as the grid does (the cell registry's marker: "From a table
  you cannot see"), the day list and the "No date" list included (they are
  the same rows). A board whose view filters or sorts by such a field, and a
  calendar dated (or ended) by one, answer the rule's sentence ("You cannot
  place rows by Booked: it shows data you do not have access to.") in place
  of columns, counts or days. The live signal carries no such value; the
  layouts read their rows again through the JSON. A board's columns come
  from a single select, which is never derived, so grouping itself is never
  hidden. Link fields on a card draw through the cell registry.
- **A calendar dated by a formula** that works out a date (or a time:
  `View.dated_by?`) shows its rows like any other, but its dates are worked
  out, so entries cannot be dragged or moved, no row can be added on a day,
  and the calendar says why ("Next visit is a formula, so its dates are
  worked out from other fields. Change those to move a row to another
  day."). A formula end date cannot be dragged either. The range compares the
  formula's stored value through the date type it is shown as.
- **Closing the row panel** swaps in a fresh, empty frame, so a row page
  still loading lands in the detached one rather than on the page.
### Agents, the API, webhooks and MCP (settled in M11)

- **Agents are members** (`kind` `agent`): a name, a role and an owner (the
  person who added it, `members.owner_id`); no email and no password, so
  `email` and `password_digest` became nullable and their validations (with
  `has_secure_password`'s own) apply to people only. `Member.sign_in` and
  `Session.resume` take people only, so an agent never signs in to the web.
  Any active person adds agents of their own under "Agents" (linked from
  their Account page; Webhooks from the Members page, so the header stays
  as M7's phone layout expects), changes their roles and tokens, and deactivates them; an owner sees
  and may deactivate every agent (`Member#manages?`, `#oversees?`). The
  members page lists people only. Deactivating an agent is final; a new one
  is added instead.
- **An agent's role is at most its owner's**, two ways: the role
  predicates read `effective_role`, the lower of the agent's and its
  owner's, and an agent is `active?` only while its owner is; and the
  stored role falls with the owner (`Member#change_role` lowers their
  agents in the same transaction, `#deactivate` deactivates them). The
  first holds even if the second were skipped, and each API request reads
  the agent and its owner afresh, so a demotion counts from the next
  request. Promoting the owner again does not raise the agent. Agents never
  count as the workspace's active owner.
- **Agents are named as agents** wherever others see who did something, in
  one method, `Member#label` ("Sync bot (agent of Sam)"): the change log
  (`Activity::Sentences.actor_name`), comments, notifications, the share
  list and its picker, the mention picker and the person pickers (the
  grid's member list, the row form). Shares apply to agents exactly as to
  people. Nothing assumes a member has an email (`Field::Types::Person`
  matched by email without a nil check).
- **Tokens** (`tokens`: member, name, SHA-256 `token_digest`, `last_used_at`
  and `last_used_ip`, written at most once a minute unless the address
  changes, `expires_at`, `revoked_at`). `datum_` and 32 base58 characters,
  shown once (the same flash pattern as invite links). `Token.authenticate`
  answers nil alike for unknown, revoked, expired, or an agent (or owner)
  who cannot act. `TokenAuthentication` reads only `Authorization: Bearer`
  and the API and MCP controllers are `ActionController::API`, which read no
  cookie: a session never works there and a token never works for the web.
  401 is a sentence with `WWW-Authenticate: Bearer`. The header is not
  logged by Rails and the token is never a parameter, so it is not in the
  log (tested, and checked live).
- **Rate limit** per token, not per address: `Datum.api_rate_limit`
  (`DATUM_API_RATE_LIMIT`, 600 a minute when unset; a bad value stops the
  boot), counted in the cache per minute window (`Api::RateLimit`); past it
  429 with `Retry-After`. MCP shares the count.
- **The API is `/api/v1`**, and every answer also says
  `Datum-Api-Version: 1`. The contract is §6 and `docs/API.md`, which a test
  holds to the routes both ways and whose every example it runs.
  Controllers only read the request; each action is a plain object in
  `app/models/api` (`Api::Pages`, `Api::Tables`, `Api::Rows`,
  `Api::Comments`, `Api::Search`) that the MCP tools call too, asking
  `Access` and writing through `Rows::Write`, `Fields::Shape`,
  `Comments::Write`, `Page.add`/`add_table` and `Page#move_to`/`#trash`, with
  the member passed in (never `Current`). Values go out through
  `Api::Json`, which reads rows with `Rows::Json` (so `Computed::Reading`)
  and fields and views with `Computed::Shown`.
- **Input.** The body is parsed here, not by Rails' params (no wrapping, no
  deep munging), so a type is what was sent; `Api::Input` reads each value
  by the shape it must have and refuses a name the request does not take,
  so a misspelling is never ignored. Fields are named by key or name
  (`Api::FieldRefs`; a key wins). 400 for a body that is not a JSON object
  or a null character, 404 for no access (never 403), 422 for shape or a
  refused value, one error shape `{ error: { status, message, problems } }`.
  `test/integration/api_fuzz_test.rb` sends every route, tool and field
  option wrong types and finds no 500 (each option checks its own shape in
  its type's `clean_options`). What Rails refuses before a controller runs
  (bad UTF-8, parameters it cannot parse) is answered in the same shapes by
  `Datum::ApiErrors`, a middleware just above the router, for `/api` and
  `/mcp` only. A field a reader may not see the values of lists no operators.
- **Adding rows** is one row or up to 100, all or none:
  `Rows::Write#create_rows(strict: true)` refuses the whole chunk when any
  row of it is refused, before anything is written. A refused update now
  carries `refused` by key too, so problems name their field.
- **Versions.** A row's version is its `updated_at` to the microsecond
  (`Rows::Write.version`), its ETag; `Rows::Write#update(version:)` compares
  it inside the write's transaction and answers the same conflict as the
  grid (409). Worked-out values (Recalc) do not touch `updated_at`, so they
  never make a conflict; the other side of a link does, since a link is an
  edit of both rows.
- **Idempotency** (`idempotency_keys`: member, key, fingerprint of method,
  path and body, status, `resource_ids`; unique per member and key). The key
  is claimed by inserting it before the work, so of two requests at once
  only one does it (the other gets 409). What is kept for 24 hours is the
  status and the ids of what was made, never the answer: a repeat reads
  them again through Access and `Computed::Reading` as the agent is now
  (each controller's `replay`), so a replay is not a second way out for a
  value (a thing it may no longer see is 404; `hidden_values_test.rb`). A
  different request with the key is 422; a refusal is not kept. Keys go
  after a day (`RemoveOldIdempotencyKeysJob`, hourly) and with their agent
  when it is deactivated.
- **Webhooks** (`webhooks`: creator, URL, secret sealed with a key derived
  from `secret_key_base`, since it must be read back to sign; `table_ids`
  or null for all, `events`, `allow_private`, `failing_since`, `disabled_at`
  and its reason; `deliveries`; `delivery_attempts`). Owners only. Each
  write of `Rows::Write` queues its deliveries in its own transaction once
  its values, recalculated ones too, are final (`Webhooks::Queue`, called by
  create, update, trash, restore and clear just after the hook); the job
  (`DeliverWebhooksJob`) is enqueued after commit. Only rows written fire:
  a recalculation on its own, a link's other side and a shape change do
  not. A payload is frozen when queued and read with the webhook creator's
  access, so it follows the one-way-out rule; a creator who may no longer
  view the table sends nothing. A restore is `row.created` with
  `restored: true`.
- **Sending.** Signed `X-Datum-Signature: sha256=<HMAC of the body>`; the
  body carries `delivery` and `sent_at` (= `X-Datum-Timestamp`), so the
  timestamp is under the signature and a receiver can refuse a replay.
  **One job per webhook** drains its due deliveries oldest first: a write
  starts it only if no drain holds the webhook's lease
  (`webhooks.drain_queued_at`, taken in one conditional UPDATE; a lease not
  touched for 10 minutes ended with its process), so a paste of 5,000 rows
  queues one job per webhook, not one per row. It sends at most 60 a minute
  (counted from the attempts) and comes back after a minute at the rate,
  gives its thread back every 30 seconds, and once nothing is due lets the
  lease go and comes back when the next retry is due. One-off deliveries
  (M12) get a job each. **Each try is claimed** with its own token
  (`deliveries.claim_token`) and finished only while it still holds it, so
  a try the sweep took back (left "sending" 5 minutes) and then finishing
  late changes nothing. Retried after 1, 5 and 30 minutes, 2, 6 and 12
  hours, given up a day after it was queued; a webhook failing for a day is
  switched off with a sentence. A minute's sweep (`config/recurring.yml`)
  takes back stuck tries, starts the drain of each webhook with something
  due, sends due one-offs, and removes finished deliveries after 30 days.
- **Where a webhook may send** (`Webhooks::Address`, `Webhooks::Request`):
  http and https only, no user info; the host is resolved on save and again
  before each send, every address checked, and the connection made to the
  checked address (`Net::HTTP#ipaddr=`), so a DNS answer that changes
  between check and send cannot reach the install's network. Loopback,
  private and shared addresses are refused unless the webhook's
  `allow_private` is ticked (per webhook, an owner's choice, off by
  default; chosen over a workspace setting so it needs no settings record
  and a self-hoster allows exactly the hook that needs it); link-local
  (cloud metadata), unspecified, multicast and reserved are always refused.
  The benchmarking range and the IPv6 ranges that reach IPv4 hosts through
  translation (NAT64, 6to4, Teredo) count as private. Redirects are not
  followed; one 5 s deadline covers the whole request (3 s of it to
  connect), so an answer trickled in slowly fails; 64 KB is read.
- **M12's "call a webhook"** reuses it: `Delivery.send_once(url:, secret:,
  event:, payload:, allow_private:)` queues a delivery with no webhook (its
  own sealed secret) in the caller's transaction, checked, signed, retried
  and sent after commit like any other.
- **MCP** is hand-written (`Mcp::Server`, `Mcp::Tools`, `McpController`):
  JSON-RPC 2.0 over streamable HTTP, `POST /mcp` answered as JSON, no
  session and no event stream (GET and DELETE are 405), protocol versions
  2025-06-18, 2025-03-26 and 2024-11-05. No SDK gem: the part datum needs
  (initialize, ping, tools/list, tools/call, one message per request) is a
  page of code, and a gem would bring its own transport and session model
  to fit around Rails. A refusal is a tool result with `isError` and the
  API's sentence; an `Origin` from another site is refused.
- **Screens.** "Agents" (`/account/agents`) and "Webhooks" (`/webhooks`,
  owners) are plain HTML: a token and a secret are shown once with Copy;
  the webhook page lists the last 50 deliveries, each attempt with its
  status or error, and "Send again".
- **Search** answers 501 from `Api::Search#call`, the one marked place M13
  fills.

### The phone and the installable app (settled in M14)

- **One breakpoint: 960px on a touch screen, 600px for a mouse** (by width
  alone until #73: a desktop window beside another lost the grid). Below it is
  the phone layout
  (`PHONE` in `app/javascript/phone.js`; the stylesheets' `@media
  (max-width: 960px)` rules, which replaced M0 to M10's 720px and M7's
  600px). It is that wide so a large phone in landscape (896 or 932px) gets
  the phone layout too, and a tablet in landscape (1024px and wider) gets
  the desktop one; a tablet in portrait, or a desktop window narrower than
  600px, gets the phone's. Between 600 and 960px a mouse keeps the grid, the
  sidebar behind its button and a row over the grid. No user agent is read. `phone.css` holds the
  phone rules: 16px inputs, 44px tap targets, the sheets, the safe areas and
  reduced motion; `@media (hover: none)` shows what a pointer would reveal
  by hovering (the grid's open control and grip, a card's menu, the tree's
  add button).
- **The grid on a phone is a list of rows** (`grid/list.js`, `RowList`),
  chosen by `grid_controller.js` from the width and switched when it
  changes (turning the phone). The same JSON (`rows.json?view=`), the same
  `RowSource` blocks of 200 and the same live signals; only the cards on
  screen (96px each) are in the page, so 10,000 rows scroll as the grid
  does. A card is a link to the row's page: its title and the view's first
  three visible fields, drawn by the grid's cell registry (so a value hidden
  by M6's rule draws as in the grid, and no endpoint is new); an error shows
  its sentence, since there is no tooltip. Filter, sort and group are the
  grid's `Toolbar` (no "Fields", which is the view's layout); every menu and
  panel opens as a sheet along the bottom on a phone (`grid/menu.js`).
  "Add a row" adds one through the same endpoint and opens its page.
- **A row opens full screen** on a phone, as its own page (the board's and
  calendar's side panel too), so the back gesture comes back to the view.
  The row page's form, its inputs and its save through `Rows::Write` are
  M4's; inputs say the keyboard they want (`inputmode`, `type`). Numbers,
  currencies and percents take the text keyboard (`inputmode="text"`):
  iOS's decimal keypad has no minus key and these fields can be negative,
  and `type="number"` would drop text it cannot read, silently. A form may
  autofill the sender's email, phone and URL (`autocomplete`); a row page
  never does, since its values are about someone else. A refused value is
  said beside its field (`aria-invalid`, `aria-describedby`), which gets the
  focus, every typed value is kept, and files are uploaded before the form
  is sent (Active Storage's direct upload, editors only, as M2 set), so a
  refusal elsewhere keeps them. A link field is searched and picked as in
  the grid (`link_picker_controller.js`, the same `link_rows` endpoint and
  access check; a sheet on a phone); a member who may not view the other
  table gets M6's marker and no search.
- **Nothing typed is lost across the breakpoint.** When the width crosses
  it, an open cell edit is saved first (`Grid#settle`) and the switch waits
  for the answer; refused, the grid stays and the cell says why. A row open
  in the grid's, board's or calendar's side panel opens as its page, with
  the text typed in it and not saved carried there (`carry.js`, this tab's
  `sessionStorage`; chosen files cannot be carried, and the page says so).
- **The list keeps its place.** Its scroll is kept per history entry
  (Turbo's restoration id, `sessionStorage`), so a row opened and the back
  gesture land where the member was; its first read is the block there.
- **Signed out means gone, on a shared phone too.** Everything sent to a
  signed-in member is `Cache-Control: no-store` (`Authentication`), Turbo
  keeps no snapshot of a member's page (`turbo-cache-control: no-cache`;
  going back always asks the server), and signing out is a whole page load,
  so nothing of the document survives it. Public links, public forms and
  the web app's files cache as before.
- **Building is a desktop job.** On a phone the table's field list, adding,
  renaming and arranging views, a form's settings, and the board's and
  calendar's layout settings are hidden (`.desktop-only`, and the layout
  toolbar keeps only Filter and Sort), with one line saying a larger screen
  is needed. Nothing is refused on the server: the same endpoints work
  from a narrow desktop window.
- **The board** shows one column at a time with Previous and Next buttons
  and "Open · 1 of 3" between them, besides M7's swipe; a card moves by its
  "…" menu ("Move to" each column), shown without hover. **The calendar**
  below the breakpoint is M7's list by day, under the month as a strip:
  each day with rows is a button that goes to it in the list. The list
  reads one page (500 rows, earliest first) and the next as its end comes
  into view ("Show later days"), drawing only days whose rows are all read;
  a day shows 3 entries and "+N more", which opens the day, read from the
  server 50 at a time (`calendar.json`'s `limit`, under its page of 500;
  the desktop's day list reads the same way).
- **The sidebar** on a phone holds the focus while open: the header's other
  controls and the page are `inert`, and Tab goes round the button and the
  sidebar. It closes on Escape, the button, a tap beside it, choosing a
  page and the back gesture. Opening it pushes a history entry; the back gesture takes it away
  through `history_guard.js`, imported before Turbo so its `popstate`
  listener runs first and stops the event (Turbo 8.0 would otherwise render
  the page again from its cache), and a page chosen replaces it
  (`data-turbo-action="replace"`), so one step back is the page before.
- **The page editor's toolbar.** Lexxy 1.0.4 neither wraps nor scrolls its
  toolbar: it folds the buttons that do not fit into its own "…" menu at
  the end. That works with a thumb, so it is kept rather than fought; its
  buttons are 44px and the text 16px on a phone.
- **Installable.** `PwaController` (signed out, no session) serves
  `/manifest.webmanifest` (`application/manifest+json`), `/service-worker.js`
  (`text/javascript`, `Cache-Control: no-cache`, scope `/`) and `/offline`.
  The manifest's and the `theme-color` tags' colors are read from
  `tokens.css` (`Tokens`), light and dark. The service worker caches only
  `OFFLINE_FILES`: the offline page (no session, no CSRF token), the two
  stylesheets it uses and the icon; it answers a page that cannot be reached
  with the offline page and stores nothing else, so no page, row or API
  answer is ever kept (`scripts/accept.sh` reads the list and checks it).
  Installed, the app runs without browser chrome (`display: standalone`)
  and keeps clear of notches and the home indicator (`viewport-fit=cover`
  and the `safe-area-inset` padding in `phone.css`).
- **Icons** are a placeholder until the logo is chosen (`DESIGN.md` §8): a
  lowercase "d" drawn as a ring and a stem, on the brand color. `bin/icons`
  writes `public/icon.svg`, `icon.png` (512), `icon-192.png`,
  `icon-maskable.png` and `apple-touch-icon.png` from `tokens.css`; replace
  the mark there (or those files) and run it again. It needs
  `rsvg-convert` on the machine that runs it; the app never does.
- **Accessibility.** Headings go in order on every main screen (a board's
  column names and the list's group names are `h2`, under the table's
  `h1`; a public form's title is its page's `h1`), every control has a name,
  and `prefers-reduced-motion` turns off transitions and smooth scrolling.
  A value worked out to an error says its sentence beside the cell on a
  second tap or on Enter, the tooltip's equivalent without a pointer.
  `test/system/phone_test.rb` measures all of this (tap targets wide as
  well as tall) on every main screen, M11's agents and webhooks included,
  at 360×640, 640×360, 414×896 and 896×414.

### Import, export and search (settled in M13)

- **Import rows** on an existing table uses the same file reader, preview,
  task and report. Headers match writable fields by name ignoring case.
  The preview stores field keys and types, checked at start and per chunk.
  Unmapped columns are skipped. Existing fields and select choices are
  preserved. Cancellation or failure keeps committed rows.
- **Importing a file** from the sidebar or a page makes a new table (`Import`, `app/models/import.rb`):
  "Import a file" in the sidebar and "Import a file inside" on a page,
  for a member who may add a table there. `.csv`, `.tsv` and `.xlsx`, up to
  10 MB and 10,000 rows (`Import::MAXIMUM_ROWS`) and 200 columns; more is
  refused with a sentence before anything is made. **The upload request only
  keeps the file** after cheap checks (`Import::Source.check`: its size, that
  a CSV's first 8 KB are text and not a binary file, that a workbook is a zip
  whose parts are few enough and declare at most 100 MB expanded); the file
  is read in the background (`ImportReadJob`, `Import#read!`), once, as a
  stream, with every limit enforced as it reads, before anything is
  allocated for it. The read keeps the first 15 rows and a guess per column
  (`Import::Guess`, worked out a value at a time and kept as plain data), so
  the preview and a change of header row never read the file again. A read
  lost with its process starts again when the import is looked at.
  `Import::Csv` finds the encoding (UTF-8 with or without a mark, UTF-16
  with a mark or with every other byte zero, else Windows-1252) and the
  delimiter (comma, semicolon, tab or bar, whichever splits the first rows
  most evenly), and splits rows itself (a state machine over a
  `StringScanner`), refusing a row at its 201st cell, so a line of ten
  million commas costs nothing. Quoted line breaks, stray quotes, ragged
  rows, CRLF, LF and CR mixed in one file, and blank lines (left out,
  keeping the others' line numbers; the first line is kept, so a header of
  empty names gives Field 1, Field 2…) are taken in their stride.
- **Excel** (`Import::Xlsx`) is read with rubyzip and Nokogiri's pull reader
  (libxml2), both already in the bundle, a part at a time and never as a
  whole document: the first sheet's cell values as the workbook stored them.
  No formula is worked out, no macro runs, no external link or entity is
  followed. Limits as it reads: the declared expanded size (100 MB) and
  number of parts (1,000) before a byte is inflated, rubyzip stopping an
  entry that inflates past what it declared, at most 500,000 shared strings
  and 20 million characters of them (refused before one is read when the
  part declares more in `uniqueCount`, and at the limit as they are read
  when it understates them: 0.02 s and 2.6 s here), a row stopped at its first cell past
  column 200 (read from the cell's reference: rows are never padded out to a
  far column), 200,000 characters a cell. xsv, chosen first, padded every
  row to the sheet's last column and kept every shared string, so a 7 KB
  workbook with one cell at column XFD per row took gigabytes; it was
  replaced. A workbook without styles is read, its dates staying the numbers
  Excel keeps them as, and the preview says so.
- **The preview** comes before anything is made: the first rows, a guessed
  type per column with a control to change it, which of the first five rows
  is the header (or none), the primary field, the table's name and columns to
  skip. Choices are saved with "Save choices" (no script needed); "Create the
  table" is disabled while `Import#problems` has a sentence. Guessing
  (`Import::Guess`) is conservative: a type only when every value that is not
  blank fits it. A leading zero (`02134`), more than 15 digits, a phone
  number, two currency symbols, or one value that does not fit keeps a
  column text. A date only when every value parses one way (`2026-03-04`, or
  day and month with a four-digit year); when they all read either way
  (`03/04/2026`) the preview asks month first or day first, and the import
  will not start until it is answered. A select for a column of at most 12
  different values each used twice on average; long text when a value has a
  line break; a checkbox for yes/no/true/false. A select starts with no
  choices; the import adds each as its value first comes, squished as every
  choice name is, and squishes the cells to match.
- **The rows** go in through `Rows::Write#create_rows` in a `BulkTask` of
  kind `import` (`Import::Run`), 200 a chunk, partially: a value its field
  refuses is left out (blank), and the cell goes in the report by line (its
  row in the file) and field with the type's sentence and the value; the
  row's other values are imported. The report shows on the import's page and
  downloads as CSV (neutralised like any export). A chunk's rows and the
  import's progress are saved in one transaction, so a chunk done before a
  crash is skipped on the retry, never added twice; a chunk that raises is
  written row by row, so one bad row is reported and the rest go in. The
  page polls its progress every 2 s (`poll_controller.js`); the member may
  leave, and the table page says rows are coming in.
- **Formula-looking cells.** A cell starting with `=`, `+`, `-` or `@` is
  stored as the text it is; datum never reads text as a formula (and a
  number field refuses it as text).
- **Starting** claims the import in one conditional update before anything
  else and reads no file, so of several starts at once one makes the table
  and the rest, like a start after it finished, show where it is. Every
  parameter of M13's endpoints is checked for its shape (`TextParams`,
  `Import::Choices`): a list or an object where text goes answers 422 with a
  sentence and stores nothing.
- **Whole or none.** Cancelling sets the import `cancelling`; its task does
  nothing more and, at its end, deletes the table for good as datum itself
  (`destroy_for_good(by: nil)`). A task that stops for good (5 failed
  attempts, or the member may no longer edit the table) does the same
  (`BulkTask` kinds may now answer `finish` and `self.after_stop`). The
  message says which: "You cancelled the import. The table was removed, so
  nothing was imported." While it runs the table is in the tree like any
  other; that is the accepted trade for not hiding a table from Access.
- **One event in the log.** Every change an import makes, the table's field
  definitions and every row value, carries `changes.import_id`
  (`Rows::Write.new(member, import:)`, `Fields::Shape.new(member, table,
  import:)`), so the values are still all logged; the activity panel shows
  one entry per import per page, its first change, which reads "Sam imported
  9,998 rows from jobs.csv" on the table and "Sam imported this row from
  jobs.csv" on a row (`Activity`, `Activity::Sentences`). M11's webhooks and
  M12's rules can tell an import's writes by `Rows::Write#import` in
  `after_write`, to send `row.created` per row rate limited and run rules in
  batches; neither had landed when M13 did.
- **A view to CSV** (`GET /pages/:table/views/:view/export`, "Export this
  view to CSV" below the view, for anyone who may view the table;
  `Export::View`): the view's rows in its order with its filters and
  grouping (a board (M7): by its column in the field's order, no value last,
  then its sorts, its hidden columns left out, with its column field and card
  fields; a calendar: by its date, undated rows last, with its date fields and
  entry fields; a form has no export) (`Rows::Query#ids`, so the member's access and the M6 rule
  apply: a view filtered by a field they may not use answers 422 with that
  sentence), its visible fields in its order, each value as text by its type
  (`Computed::Reading#export_text`: numbers in plain digits, currency
  without its symbol, dates as `YYYY-MM-DD`, choices and people by name, a
  link by all its rows' titles, a value from a table the member may not
  view as a count). UTF-8 with a byte order mark so Excel reads it right;
  streamed 500 rows at a time from an `Enumerator` body, so 10,000 rows never
  sit in memory. **A value that begins with `=`, `+`, `-`, `@`, a tab or a
  carriage return gets a single quote in front** (`Export::Csv.safe`), so
  opening the file in a spreadsheet cannot run it; a plain number such as
  `-12.5` is left alone, since it cannot be a formula and must stay a number.
  Every CSV datum writes (a view, a table in the workspace export, the import
  report) goes through that one writer, which neutralises every cell, field
  names and sentences too.
- **The whole workspace as files** (owners: "Export" in the header,
  `WorkspaceExport`, `Export::Workspace`), made by `WorkspaceExportJob`: a
  zip with every live page as `page.html` and `page.md` with the files its
  body holds in `files/` beside them; every table as `rows.csv` (a row id
  first, every field) and `table.json` (fields, views, links by row id,
  formulas in canonical and display form), its notes, its rows' attachments
  and row bodies; and `manifest.json` with the datum version, the tree and
  the members by name, role, kind and whether active (no emails, digests,
  tokens or secrets). Markdown is written by `Export::Markdown` for the few
  elements a body holds. The download link (`/exports/download?token=`,
  masked in the log, only its digest kept) is shown once when the export is
  asked for, waits (not used up) until the file is ready, works once for a
  signed-in owner, expires after 24 hours, and the file is removed once sent
  or once the download is cut off. `RemoveOldExportsJob` (hourly,
  `config/recurring.yml`) removes the files of exports used, expired or
  failed, ends exports with no progress for 10 minutes ("The export stopped
  before it finished"), and removes half-written zips left in `tmp/exports`.
  Zip entry names are marked UTF-8, and every file name is made safe (no
  separators, never `.` or `..`) and unique in its folder.
  **It is a way out, not a backup**: it cannot be loaded back, and the page
  says so and points to backup and restore (M15).
- **Search** is one object with one call, `Search.new(member).find(text,
  group:, offset:, limit:)`, answering the pages and the rows (each with its
  table) whose words match, with each group's total. The index is a
  contentless FTS5 table (`search_index`: `title`, `body`, `unicode61
  remove_diacritics 2`, prefixes of 2 and 3 indexed, `contentless_delete`),
  one entry per page keyed by its id, holding no copy of the text:
  `Search::Index` writes it in the same transaction as the change (a row's
  create, update, clear and a field's values removed in `Rows::Write`; a
  retype or a choice renamed in `Fields::Shape`; a page's title in its own
  save; the body save; deleting for good). A row's entry is its title, its
  text-like fields (text, long text, email, URL, phone, selects) and its
  body; never a link, lookup, rollup or formula, so whoever may view the
  table may see all of it (the M6 rule holds without a check per field). A
  body is indexed without its attachments, so a mention or an embedded view
  never puts a member's or another table's name in it. `bin/rails
  search:rebuild` builds it again. Trash stays in the index and is left out
  by the query.
- **What a member may see is in the query, before paging**: a page or table
  in `Access#visible`, a row untrashed with its table there, so totals and
  "more" count only what they may see and nothing hidden is counted, named
  or hinted at. Snippets are built in Ruby from the page itself
  (`Search::Snippet`), the first row value or the body around a word found.
  The text reaches FTS5 only as quoted words (`Search::Terms`: letters and
  digits, at most 10 words of 64 characters, the last a prefix unless it is
  one letter), so a quote, `*`, `NEAR`, `AND`, `OR`, `:` or a column filter
  is a word, never syntax. Every word must match. Ranked: title matches
  first, then `bm25` with titles weighted 10 to 1, then id. At 100,000 rows
  over ten tables, as an editor who cannot see one, a search answers in
  about 100 ms here (`test/integration/search_scale_test.rb`).
- **The search box** is in the header for every member (`searches/_box`,
  `search_controller.js`): typing asks `GET /search?q=&frame=1` after 200 ms
  for five of each group in a Turbo Frame; the arrow keys move from the box
  through the results, Escape closes them, `/` (when not typing elsewhere)
  and Ctrl/Cmd+K focus the box, Enter opens `/search`, which pages each group
  ten at a time. On a phone (M14's 960px breakpoint) the header has no room
  for the box (a second line pushed the page down), so a 44px Search button
  there opens `/search`, whose input takes the focus. `GET /api/v1/search` and the MCP `search` tool
  (`Api::Search`, `docs/API.md`) call `Search#find` for the agent: one list
  in the API's shape, pages then rows, paged across both (`limit` at most
  50), or one group with `group`.
- **M13 on a phone (M14's rules).** Every M13 screen keeps the phone rules
  at 360 and 414 wide, portrait and landscape
  (`test/system/import_export_search_phone_test.rb`): the search page and
  its results, the import's upload, preview, progress and report, the
  workspace export, and "Export this view to CSV" under a table's list of
  rows, a board and a calendar. The preview works on a phone too, its
  columns in a box that scrolls sideways on its own, so an import can be set
  up anywhere; its text saves as it is typed (`autosave`) and its selects and
  boxes send the form and draw it again, so nothing typed is lost to a
  reload or a rotation. The report's table scrolls sideways in its own box.
  M14's `Cache-Control: no-store` covers every M13 answer to a signed-in
  member, downloads included (the view's CSV, the report, the workspace
  archive and its waiting page): each downloads whole. A cut-off download is
  fetched again from the start; the archive's link works once, and a
  cut-off archive is removed (as above), so there is no resuming it: the
  owner makes a new export.
- **Agents and M13.** An agent searches through the API as its role and
  shares allow; the web's import, export and search read a session, never a
  token, so an agent reaches neither (a request with only a token is sent to
  sign in). The workspace export is for owners who are people
  (`WorkspaceExport.start` refuses an agent whatever its role); the
  manifest names agents by their label and has no emails. An import's rows
  go through the write path, so M11's webhooks get `row.created` for each,
  queued with each chunk and sent by each webhook's one drain job: a
  10,000-row import into a table two webhooks listen to queued 20,000
  deliveries and two jobs, and took 6.5 s here against about 5 s with none
  (`test/integration/import_webhooks_test.rb`).

### Rules (settled in M12)

- **A rule** (`Rule`, `rules`) belongs to a table: a name (only what a
  member typed; none otherwise), `enabled` and
  `disabled_reason`, `created_by` (its maker), `trigger` and
  `trigger_settings`, `action` and `action_settings` (JSON), a sealed
  `secret_ciphertext` for a webhook, `runs_per_hour`, `watch_from` (dates),
  `last_run_at`, `last_error`, and counters (`runs_count`, `failures_count`,
  `failures_in_a_row`, `skipped_count`, and the hour's `window_count`).
  Rules are made and changed only through `Rules::Edit`, by members who may
  edit the table (Access inside an IMMEDIATE transaction read uncached);
  settings are checked by `Rules::Settings`, every problem a sentence. A
  table has at most 100. Rules are not in the REST API or MCP in v1.
- **Triggers.** `created`; `changed` (a field, an operator its type declares
  for filters, a value); `date` (a date field and an offset in days).
  - *Becoming true.* A `changed` rule fires when a write makes its condition
    true that was not true before it. A new row counts as going from no
    values to its values, so "Status is Done" fires for a row added as Done,
    and "Due is empty" does not fire for a row added without a date. The
    condition is the filter SQL a view would use (`Field::Type#filter_sql`),
    run over the values before and after (`Rules::Condition`, one query for
    each side, through `json_each`), so a rule and a view can never read
    "Status is Done" two ways. A choice is kept by its id, so renaming it
    keeps the rule.
  - *What fires.* Only rows written fire (create, update, a paste, clearing),
    with the written row's own computed values; rows recalculated through a
    link, the other side of a link, trash, restore and moves do not, as with
    webhooks. Created time, updated time and autonumber cannot be watched.
  - *Dates.* `RuleDatesJob` checks each date rule every hour. "Already
    fired" is remembered as one `rule_dates` line per rule, row and date
    value (unique), written in the transaction that queues the run, so a
    date fires once however often the check runs, never again when the row's
    date goes back to it, and again for a new value that arrives later.
    After each check `watch_from` moves to the start of today, so the next
    check looks at today onward: a date set to a day already gone never
    fires, a rule made or switched on does not fire for every past date, and
    days missed while datum was down are still checked; a rule made today
    does not fire for dates already past. A table in the trash fires
    nothing, and a date that passes while it is there is not fired when it
    is restored (the window has moved on). Days are in the
    workspace's zone, read from `Datum.time_zone`, the one place formulas
    read it, so a rule follows it when it becomes a workspace setting; a
    date with a time counts on its day there.
- **Actions** (`Rules::Actions::*`, run by `Rules::Runner`):
  - *Set a field* of the same row to a fixed value (not a link, a file or a
    field datum sets), cast by the field's type when saved (a choice by its
    id) and again when it runs, through `Rows::Write`.
  - *Notify a member*: a chosen member (one who may view the table) or the
    member in a person field, through `Notifier#rule_message`. The message
    is kept with field keys (`{f12} is done`), shown with the names now, and
    filled in for the recipient through `Computed::Reading` (a value from a
    table they may not view reads "1 value you cannot see"). A recipient
    who may not view the row, or is deactivated, is not notified: the run is
    skipped and says why. With no message, the rule (as the recipient may
    read it) and the row. A rule's notification names its rule and run
    (`notifications.rule_id`, `rule_run_id`, unique): it collapses only with
    an unread one from the same rule about the same row, so two rules about
    one row stay two notifications, and a run notifies once however often it
    is done.
  - *Call a webhook*: `Delivery.send_once` (M11) with event `rule.fired`,
    the rule, the table and the row read with the maker's access (as a
    webhook's with its owner's). The rule has its own secret, made by datum
    and shown once; the address is checked when saved, when it runs and
    before each send. Allowing private addresses is an owner's act for one
    URL: anyone else may change the rule's other parts and keep it, but a
    save by a non-owner that changes the URL drops it (so a private URL is
    refused) and one that asks for it is refused. The run names its
    delivery, written with it in one transaction, so a run done again sends
    nothing more; the rule screen shows the delivery's state. A queued
    delivery is not yet a success: once delivered, the rule's failures in a
    row start again; once given up (a day of failed tries), the run fails
    with the sentence and counts toward the switch-off.
- **Running.** `Rules::Fire` is called by `Rows::Write` beside the
  webhooks, inside the write's transaction, once its values are final; it
  never stops the write (a condition that cannot be checked is a failure on
  the rule). `Rules::Queue` inserts the runs (`rule_runs`: rule, row,
  depth, state, message, delivery) in that transaction, 500 a statement,
  and after commit the rule's one drain job (`RunRulesJob`, holding
  `rules.drain_queued_at` like a webhook's drain) runs them oldest first,
  100 claimed at a time with their own claim token, each on its own (the
  maker's authority asked once a batch, below); it gives
  its thread back after 30 s and comes back. A minute's sweep takes back
  runs left running 5 minutes, starts drains with queued runs and removes
  finished runs after 30 days. 5,000 rows added with a rule on create queue
  5,000 runs and one job in the write; a notify run costs about 4 ms here,
  so they drain in about 20 s (`test/models/rule_limits_test.rb`).
  An import (M13) adds its rows through `create_rows`, so "a row is
  created" fires for imported rows like any other: a 10,000-row import with
  such a rule queues 10,000 runs (the default rate lets every one run) and
  one job, and the import's own time is unchanged in kind. A rule's write is
  indexed for search like any write, by the write path. A write reads its
  table's rules once (`Rules::Fire`; a chunk of added rows is one write),
  and a paste once for all its rows (`Rows::Write#deferring_linked`), so a
  table with no rules costs one small query a write or a paste. Measured
  here (medians of five, load about 4): 2,000 rows added through
  `Rows::Batch` take 0.58 s and a 500-row paste 2.59 s, against 0.59 s and
  2.55 s with the hook cut out.
  - *At least once.* A run taken back after its process ended is done
    again. Setting a field twice is the same; a notification and a webhook
    delivery are made once per run (above); nothing else is sent.
- **The rule actor.** A rule writes as itself: `Rows::Write.new(nil, rule:,
  depth:)`. The change log names it (`changes.rule_id`; the check
  constraint `changes_have_an_actor` takes it; no foreign key, so a deleted
  rule reads "Rule: a deleted rule"), `Activity::Sentences.actor_name` says
  "Rule: <name>", its live signal's `by` is null, a webhook's `by` is
  `{ kind: "rule", id, name }`, and its notifications have no actor.
  - *Its name.* A rule is named wherever it appears (its screens, the change
    log, a notification, a payload, a warning) by `Rule#label(access:)`: the
    name a member typed, as their own words, or else its sentence built for
    that reader, so a value they may not see is never in it. No name is ever
    made from the settings and stored. What is stored about runs (the run
    log's outcomes, `last_error`, `disabled_reason`) names fields, members,
    choices and this table's own plain values, never a value from another
    table; a chain's stop names the other rule only by a typed name.
  - *Whose access.* A rule is asked about with its maker's access
    (`created_by`, which becomes whoever last saves its settings), so it can
    do nothing on the table that member could not: a field datum sets, a bad
    value, a table restricted away from them or a demotion all fail the run
    with a sentence ("Sam, who made this rule, may no longer change Jobs.").
    Chosen over an access of its own because a rule needs a member's limits
    to be bounded by, and the maker is the one who chose what it does. The
    runner asks it once a batch, before any action (every action alike): the
    maker active and allowed to edit the table, as they are now.
- **It cannot run away.**
  - *Depth.* A member's write is depth 0 and the runs it sets off depth 1; a
    rule's write carries its run's depth, and the runs it sets off are one
    deeper. A run deeper than 5 is not run: it is recorded as failed on the
    rule that would have run next ("Stopped: the rule Reopen set this rule off
    in a chain of rules setting each other off, 6 deep. …") and counts as a
    failure.
  - *Failures.* A rule that fails 20 times in a row is switched off with a
    sentence naming the last error; a run that ran starts the count again.
    The runner records a batch on the rule in one statement, and switches it
    off the moment the count is reached (the rest of the batch is skipped).
  - *Rate.* At most `runs_per_hour` runs an hour per rule (1 to 100,000;
    10,000 by default, so an import of 5,000 rows runs for every row),
    counted on the rule inside the write's transaction. Past it the runs are
    recorded as skipped, counted (`skipped_count`) and shown.
- **What breaks a rule** (`Rules::Breaks`): deleting a field it names (a
  `before_destroy` on `Field`, so a link's partner and a linked table
  deleted for good count too), retyping one, removing a choice it compares
  with or sets, and deactivating a member it names anywhere (whom it
  notifies, its maker, a person it sets a field to or compares with). Each
  switches it off with a sentence, in the change's own transaction. The
  field delete warning (field form and grid) and the retype preview name
  the rules first; removing a choice and deactivating have no warning step
  to add to. Switching on is refused while the cause is still there
  (`Rule#problems_now`); saving new settings switches it on.
- **The rule screen** (`/pages/:table/rules`, linked as "Rules" from the
  table's actions): the rules in plain words (`Rules::Sentence`: "When
  Status becomes Done, notify Sam"), whether each is on and why not, and
  "Add a rule"; each rule's own screen has the sentence, switch off and on,
  delete, "Run now on a row" (the action for one row in the request,
  whatever the trigger, even while off), its last 50 runs (ran, skipped or
  failed with the sentence, the delivery's state) and its settings. The
  builder (`rule_builder_controller.js`) reads as "When … then …": it shows
  the parts for the trigger and action chosen and only the operators of the
  chosen field's type; without it every part shows and only the chosen ones
  count. Both screens keep M14's phone rules (`test/system/phone_test.rb`).
  Viewers and anyone who may not edit the table get 404. A save
  names the version its form was opened with (`Rule#version`, its
  `updated_at`, which runs and counters leave alone); an older one answers
  409 with the member's settings kept in the form, and saving again saves
  over the other change knowingly.
- **Hidden values.** A rule names only fields whose values its maker may
  see (`Computed::Sources`): "You cannot use Lead in a rule: it shows data
  you do not have access to." The sentence and the form read for another
  editor show "a value you cannot see" in place of such a field's value;
  messages are filled in for the recipient and payloads read with the
  maker's access (`test/integration/hidden_values_test.rb`).

### Running it: the sample workspace, Docker, backup (settled in M15)

- **The sample workspace** (`Demo`, `app/models/demo/`) is the hub of a
  made-up firm, Kettlewren Studio: a Welcome page with Customers, Deals and
  Tasks under it: links with their partners, the customer's industry looked
  up on Deals, Weighted value, Won value and Open formulas on Deals, won
  value and open deals rolled up onto Customers and open tasks onto Deals,
  a board of deals by stage (first on Deals, and embedded with the open
  tasks in the Welcome page), a "New lead" form (its public link off until a member switches it
  on), the open tasks by due date, a calendar of tasks, the customers
  grouped by industry, and two rules: an enquiry the form sends starts at
  Lead, and a deal's owner is told when it is won. Until 2026-11-30 it was
  a Jobs tracker for a trade business (Customers, Jobs, Tasks, Materials);
  it changed because datum is for any kind of business, and a construction
  sample told software, retail or health teams it was not for them. It is built for an owner, in one transaction, through
  `Page.add_table`, `Fields::Shape`, `Rows::Write`, `Views::Edit` and
  `Page#update_body`, so it is ordinary data logged as that owner. The rows
  come from `Demo::Sample` with a fixed seed and dates around the day it is
  built, so the board and calendar always show something; every name is
  invented (made-up company and people, 555-01xx numbers, `example.com`
  addresses and websites), and its money (Value, Weighted value, Won value)
  is shown as currency. Building claims it inside its transaction,
  read uncached, so two clicks at once build one. `workspaces.demo` keeps
  what it made: the ids of its pages, tables, rows, fields, views and rules.
  **Removing it removes that and nothing a member added** (`Demo::Removal`,
  decided in M15's review): a screen first names, by name and count, what
  members added that depends on it, and then pages they put under its pages
  are moved to the top level and kept; rows they added to its tables go
  with the tables, and link fields on their own tables that point into it
  go (through `Fields::Shape`, with the lookups and rollups reading through
  them named, as they will show an error), only when the owner ticks that
  line, otherwise nothing is removed; fields, views and rules they added to
  its tables go with the tables, and pages embedding one of its views will
  say it is gone, both named. What it made goes for good
  (`Page#destroy_for_good`, a table moved out or trashed too), leaving
  nothing behind (tested by counting every table it touches). Owners only:
  the home page of a workspace with no pages offers it, the Welcome page and
  Members → Workspace remove it, and `bin/datum demo [remove]
  [--delete-added-rows] [--delete-links]` does both from the command line. Its rule, "Tell the owner when a job is
  done" (Status becomes Done, notify the owner), is made through
  `Rules::Edit` after the rows, so building it notifies nobody, and has a
  typed name, so it reads the same to every reader; removing the sample
  takes the rule, its runs and its notifications with the tables.
- **The time zone is a workspace setting** (`workspaces.time_zone`, an IANA
  name, owners only, on Members → Workspace, chosen from Rails' list of
  zones). `Datum.time_zone` reads it, so `TODAY()`, `NOW()` and the daily
  recalculation use it; `DATUM_TIME_ZONE` (UTC when unset) is only what a
  new workspace starts with (`Datum.default_time_zone`, checked at boot). A
  change starts a `recalculate` BulkTask per table with a formula that reads
  the time (`Computed::TimeReading`). `RecalculateTodayJob` now runs every
  15 minutes and works only when the workspace's date has moved on
  (`workspaces.today_on`), so midnight arrives on time in any zone, and a
  zone changed at run time needs no new schedule. M12's "a date arrives"
  rules read `Datum.time_zone` too, so changing the setting moves when a
  date arrives (`rule_triggers_test.rb`).
- **The visitor's address** is `Datum::RemoteIp`, in place of Rails'
  `ActionDispatch::RemoteIp`, which takes `X-Forwarded-For` from anyone
  (it answered a forwarded address even from a public, untrusted peer), so
  every rate limit keyed on `request.remote_ip` (M1, M8, M9, M11) could be
  dodged by sending a new header each time. It walks back from the address
  that connected through trusted proxies only. `DATUM_TRUSTED_PROXIES`
  (`Datum::Deployment`): nobody by default, which is right for direct use on
  a home network; behind a proxy or tunnel, its address or range, or
  `loopback` without Docker. There is no preset for every private address
  (M15's review: it trusted every visitor on the network, and Docker's
  gateway, as proxies). `compose.yml` gives datum a network of its own with a
  fixed range (`DATUM_SUBNET`, 172.31.250.0/24), so a proxy on the same
  computer reaches it from one known address, the gateway 172.31.250.1,
  which the guide says to trust, with the port published on 127.0.0.1
  only. Tested in the middleware, through the sign-in rate limit (tests
  stand 192.0.2.10 in for a proxy), by booting production, and in the image
  by `docker-check.sh`, which forges the header directly, through the
  proxy, and from another container.
- **Where it is served from** is one variable, `DATUM_URL`: with `https://`
  it turns on `assume_ssl` and `force_ssl` (secure cookies, HSTS; `/up` is
  exempt), sends a request a trusted proxy marks `X-Forwarded-Proto: http`
  to the same path at `DATUM_URL` (`Datum::HttpsRedirect`: 301, or 308 for a
  form; the address is DATUM_URL's, never the request's Host), allows only its host (`config.hosts`; `/up`
  answers any host, for Docker's health check) and only its origin for
  Action Cable. Unset or `http://` is plain HTTP on any host name, which
  `docker compose up` needs and a home network wants; that is the switch
  for plain HTTP. Production logs to standard output with tokens, emails
  and passwords filtered, as before.
- **Docker.** The generated Dockerfile, corrected: libvips, the gems
  without development and test, every database and file in `/data`
  (`DATUM_DATA`, one volume), Solid Queue in Puma (`SOLID_QUEUE_IN_PUMA`,
  one process), a `HEALTHCHECK` on `/up`. Root owns the code and the gems;
  the app's user owns only `tmp`, `log` and `/data`. Puma serves on port 80
  itself: Thruster, Rails' default, is left out, as it is a proxy of its own
  that logged every query string (link tokens with them) and would have had
  to be trusted for every visitor's address. The precompile step's
  throwaway `tmp/local_secret.txt` is removed in its own layer. Starting the
  server with no `SECRET_KEY_BASE`, the entrypoint makes one in
  `/data/secret_key_base` (mode 600) and production reads it from there, so
  `docker compose exec datum bin/datum ...` uses the same key; other
  commands make none, so a restore into a new volume finds it empty. `compose.yml` has one
  service, one named volume and one published port, with the settings read
  from `.env`. `scripts/docker-check.sh` runs `docs/INSTALL.md`'s commands
  against it, and checks no layer holds a database, a key or an `.env`;
  it runs by hand and in CI's manually dispatched `docker` job.
- **Backup** (`bin/datum backup <dir>`, `Datum::Backup`, plain Ruby and the
  `sqlite3` gem, no Rails) copies each `*.sqlite3` in the data folder with
  SQLite's online backup API (one step: a consistent snapshot while the app
  writes), then the stored files twice over (what a copied database names is
  there, whichever way a file came or went meanwhile), then the secret key,
  with `manifest.json` (datum version, each file's size and SHA-256); its
  folders are 0700 and its files 0600. **In Docker a backup is a tar archive
  on standard output** (`bin/datum backup -`, read back by `bin/datum
  restore -` from standard input), which the host's own shell writes under
  `umask 077`: the file belongs to whoever ran the command, alone, whatever
  their uid and whatever user datum runs as in the container. The archive
  is written and read with RubyGems' own tar code (`Gem::Package`), never a
  tar program, so it is the same on every platform and carries no extended
  attributes (macOS's tar adds ones it then cannot restore); restore keeps
  standard input in a file first, as that reader needs to seek (decided in
  M15's review: a bind-mounted folder written by the container's uid 1000
  left a host user with another uid a backup they could not read, copy or
  delete). The guide uses no bind mount at all. Backups are named by date
  and time, so two in a day do not clash.
  **Restore** (`Datum::Restore`) checks every checksum and the version
  first and changes nothing on a problem, refuses a data folder that holds
  anything but a secret key unless `--replace` (which deletes it), copies, then runs
  `bin/rails db:prepare`, so an older backup is migrated. The live check
  backs up while a writer adds rows and reads them back from a second
  server on the restored folder.
- **Views in the API** (`Api::Views`): the walk-through had to build a
  board, a calendar and a form with a token, which M11's API could not.
  `POST /api/v1/tables/:id/views`, `GET`/`PATCH`/`DELETE /api/v1/views/:id`,
  a board's columns, a calendar's rows in a range, a view as CSV, and a
  form's public link on and off, all through `Views::Edit`,
  `Views::Board`, `Views::Calendar` and `Export::View`, fields named by key
  or name as elsewhere. No MCP tool was added for them. Rules have no API in
  v1 (M12), so the walk-through adds its rule on the rule screen with the
  owner's session, then marks a job Done through the API and reads the
  owner's notification.
- **The acceptance's time** (about 350 s on this machine before M15): the
  system tests run beside the unit tests and the live checks rather than
  after them, in a data folder of their own, and their report is printed at
  the end and decides the result; the run takes about 280 s here. Two
  system-test workers took it to about 175 s, but PR #34 had a forked worker
  hang a run for 37 minutes for a reason never found, so they run in one
  process, and `accept.sh` stops them, and everything they started, after
  900 seconds with a sentence (`with_limit`, a Ruby watchdog, as macOS has
  no `timeout`; `test/lib/accept_time_limit_test.rb`): a slower gate rather
  than one that can hang. No test was dropped. `bin/setup --skip-server`
  and `bin/dev` replace the script's own `bundle install` and `rails
  server`, so the commands in `DEVELOPMENT.md` are the ones it runs;
  `bin/dev` prepares the databases of the folder it is pointed at. M15
  added no gem.
- **`scripts/accept.sh` runs on macOS's bash 3.2 and BSD tools.** Bash 3.2
  mis-parses `\"` inside a double-quoted command substitution used as an
  argument (`expect "$(json POST p "{\"a\":1,\"b\":2}")"`): the JSON's
  braces end up unquoted and brace expansion splits one body into several
  requests. Every such call now assigns first (`got=$(...)`, which parses as
  written) and passes `"$got"`; `\|` in a basic grep pattern (GNU only, so a
  negated grep passed on macOS without checking) became `grep -E`; and
  `expect` refuses anything but three arguments with a description, so
  split arguments can never print "ok:". `test/lib/scripts_portability_test.rb`
  keeps both scripts free of these and of bash 4 syntax and GNU-only flags,
  and the live checks were run here under bash 3.2.57, the version macOS
  ships.
- **No test passes or fails by the wall clock** (M15's review: four timing
  assertions failed on a machine at load 76). The scale tests measure the
  processor time this process spends (`CLOCK_PROCESS_CPUTIME_ID`), which
  other processes' load hardly changes, against bounds several times the
  idle figure, and the embed test also counts the rows read. The
  `Regexp::TimeoutError` was Rails 8's global one-second limit on every
  regular expression, hit while the test client encoded a 5 MB form; the
  same regexp decodes large form and API bodies in the app, so a loaded
  machine could fail a request within its limits. `Regexp.timeout` is 5
  seconds (still a stop for a runaway one), and that test sends its body
  already encoded.
- **A full disk** (`DiskFull`): the bookkeeping a read does (rate-limit
  counts in the cache, a session's or token's last use) gives up quietly,
  so reading goes on and a limit that cannot be counted refuses nothing; a
  change answers 507, "The disk datum stores its data on is full. Free some
  space; nothing was lost." (web, JSON and API; a form is not redirected, so
  what was typed stays), and owners see it as a banner while it lasts.
  Tested with a database really filled (`PRAGMA max_page_count`) and, in
  the image, on a full 24 MB volume.

### Roles settled (#54, 2026-11-30)

- **Viewers comment** (and edit or delete their own comments), as before.
- **Viewers have no agents.** `Member#add_agent` and `Token` refuse a
  viewer; an agent acts only while its person is an active owner or editor
  (`Member#active?`), so a token cannot outlive a demotion even between
  requests. `Member#change_role` to viewer deactivates the person's agents
  and revokes their tokens in the same transaction, and the role notice says
  so. A migration did the same to the viewers' agents already there.
  Viewers still export a view to CSV.
- **Remove a member** (`Member#remove`, owners only, beside Deactivate).
  The row stays as a **tombstone** (`removed_at`, no email or password):
  the change log, comments, pages and person fields point at it by id and
  name it from one place (`Member#label`), so deleting it would leave
  history naming nobody. Removing deactivates first (sessions, reset links,
  rules, live connections), then removes their agents and revokes every
  token, deletes their shares and notifications, revokes invites they made
  and frees the email: an invite for it makes a new member. Never oneself,
  never the last active owner; a removed member cannot be reactivated.
- **Emptying the trash**: owners everything, editors what `Access#trashed`
  lists for them, each page through `destroy_for_good` as one by one, so a
  page holding pages they may not edit stays (`Page.empty_trash`).
- **Webhooks**: owners and editors (the screen, deliveries, Send again).
  Allowing private addresses stays an owner's choice on webhooks
  (`Webhook` refuses it from anyone else) and rules alike. An editor sees
  an owner's webhook with tables restricted away from them counted, not
  named; deliveries still carry what the webhook's maker may see.
- **Backup in the app**, owners only: a `WorkspaceExport` of kind `backup`
  runs `Datum::Backup` (the tar `bin/datum backup -` writes) in the
  background job and keeps the tar in `tmp/exports`, outside the data folder,
  for one download through a one-time link. Built in a job, not in the
  request, so a large workspace holds no request thread while it is copied;
  only the download itself streams. Restore stays `bin/datum restore`.
- **One workspace per install.** Roles apply to the whole install; access
  to one area is given by restricting its top page.

### Formula language (v1)

- Field references in braces: `{Qty}`. Text in double quotes. Numbers, `TRUE`, `FALSE`.
- Operators: `+ - * /`, `&` to join text, `= != < <= > >=`, brackets.
- Functions: `IF`, `AND`, `OR`, `NOT`, `SWITCH`, `IFERROR`, `ISBLANK`, `SUM`,
  `AVERAGE`, `MIN`, `MAX`, `COUNT`, `ROUND`, `ROUNDUP`, `ROUNDDOWN`, `ABS`,
  `CONCAT`, `LEN`, `LOWER`, `UPPER`, `TRIM`, `LEFT`, `RIGHT`, `MID`, `TODAY`,
  `NOW`, `DATEADD`, `DATEDIF`, `YEAR`, `MONTH`, `DAY`, `WEEKDAY`.
- Value types: text, number (exact decimal, never binary floating point),
  true or false, date, date and time, blank, and a list of any of those (what
  a lookup or a multi select gives).
- **Blank gives blank.** Arithmetic or a comparison with a blank input gives
  blank, so a new row shows nothing, not an error. `&` and `CONCAT` treat
  blank as empty text. `IF` treats a blank condition as false. `SUM`,
  `AVERAGE`, `MIN`, `MAX` and `COUNT` skip blanks.
- **Lists.** The aggregate functions and `CONCAT` take lists. A list of one
  value stands for that value anywhere; a longer list where one value is
  needed is an error that names the functions to use.
- **No silent type changes.** Adding text to a number, or comparing a date to
  a number, is an error, not a guess.
- **An error is a value.** The cell shows "Error"; the row page and a tooltip
  say what is wrong in a sentence ("Cannot divide by zero", "Price is text,
  not a number"). `IFERROR` catches it.
- **Refused when saved,** with the position of the problem: text that does not
  parse, a field or function that does not exist, the wrong number of
  arguments, and a formula that would loop (naming the fields in the loop).
- **Stored by field id.** A saved formula keeps field ids, and is shown with
  current field names, so renaming a field never breaks a formula.

The engine's interface, in `lib/formula` (settled in M3):

```ruby
compiled = Formula.compile("{Qty} * {Price}", fields: fields)  # raises Formula::SyntaxError
compiled.dependencies      # ids of the fields it reads
compiled.result_type       # :number, :text, :boolean, :date, :datetime, :list or :any
compiled.canonical         # the text with field ids, for storing
compiled.evaluate(values, now: Time.now)   # a value, nil for blank, or a Formula::Error
Formula.display(canonical, fields: fields) # the text with current field names
Formula::Graph.new(formulas)               # order to recalculate in; what depends on what; loops
graph.order                                # formula field ids, each after the formulas it reads
graph.affected_by(changed_ids)             # the formula fields to recalculate, in order
Formula.evaluate_row(values, formulas, changed: nil, now: Time.now)  # { formula id => value }
```

Settled in M3, where the list above left it open (the member-facing
reference is `docs/FORMULAS.md`):

- Every refusal when saved is a `Formula::SyntaxError` with a `kind`
  (`:syntax`, `:unknown_field`, `:ambiguous_field`, `:deleted_field`,
  `:unknown_function`, `:arguments`, `:too_long`, `:too_deep`) and a
  `position`. A loop is a `Formula::LoopError` from `Graph`, with the field
  ids in loop order.
- A brace in a field name is written `\{` or `\}`, a backslash `\\`; in text,
  `\"` and `\\`. Any other backslash is kept as written.
- Empty text is blank. An empty list is blank, and blanks inside a list do
  not count towards "one value".
- Text comparisons ignore capitals. TRUE and FALSE compare with `=` and `!=`
  only. A date and a date and time are different kinds and do not mix.
- `+ - * /` take numbers only; dates move with `DATEADD` and `DATEDIF`.
- `&` and `CONCAT` turn numbers, dates and TRUE or FALSE into text
  (`2026-11-29`, `2026-11-29 14:02`). `CONCAT` joins a list's values with ", ".
- `SUM` of nothing is 0; `AVERAGE`, `MIN` and `MAX` of nothing are blank.
  `COUNT` counts values that are not blank, of any kind. `MIN` and `MAX` also
  take dates. `LEN` of a blank is 0. `AND`, `OR`, `NOT` treat blank as FALSE.
  `LEFT` and `RIGHT` take one character when the count is left out.
  `DATEADD` and `DATEDIF` also accept "day", "week"... and any capitals.
- A formula that reads a formula with an error gets an error of the same kind
  that names the field: "Margin has an error: Cannot divide by zero."
- Limits: 10,000 characters, 100 levels of brackets, functions and minus
  signs, rounding to at most 100 places, dates in the years 1 to 9999.
  Division keeps 20 significant digits (`Formula::DIVISION_DIGITS`).
- `<>` and `==` are refused with a pointer to `!=` and `=`.

### Dependencies and why

Give a reason here before adding a gem.

| Dependency | Why |
|---|---|
| Lexxy | The page editor (`RESEARCH.md` §1) |
| bcrypt | `has_secure_password` hashes member passwords with it; the Rails authentication generator turns it on (M1) |
| rubyzip | Opens `.xlsx` workbooks for import a part at a time, and writes the workspace export's zip (M13). Already in the bundle for Selenium. The sheets are read with Nokogiri's pull reader, which Rails already brings. xsv was chosen first and dropped in M13's review: it padded every row to the sheet's last column and kept every shared string, so a 7 KB workbook could take gigabytes |
| csv | Ruby's own CSV library, a bundled gem rather than a default one since Ruby 3.4, so it must be named: import, export and the import report (M13) |

M11 added no gem: the MCP server is hand-written (see "Agents, the API,
webhooks and MCP"), and webhooks use Ruby's own `net/http`.

Fonts (IBM Plex, SIL Open Font License) are self-hosted in the app.

Icons are [Lucide](https://lucide.dev) (ISC; the few icons it took from
Feather are MIT), chosen in M0 because it is open source with no paid tier,
draws every icon on one 24px grid with a stroke that takes the text color,
and has an icon for every field type. Only the SVGs in use are vendored, in
`app/assets/images/icons` beside the licence, and `icon "name"`
(`IconsHelper`) inlines one; add a field type's icon from the same Lucide
release (1.83.0) when it is first shown:

| Field type | Icon | Field type | Icon |
|---|---|---|---|
| text | `type` | URL | `globe` |
| long text | `text-align-start` | email | `mail` |
| number | `hash` | phone | `phone` |
| currency | `circle-dollar-sign` | attachment | `paperclip` |
| percent | `percent` | autonumber | `list-ordered` |
| checkbox | `square-check` | created time | `calendar-plus` |
| date | `calendar` | updated time | `calendar-sync` |
| single select | `circle-chevron-down` | link | `link` |
| multi select | `list-checks` | lookup | `text-search` |
| person | `user` | rollup | `sigma` |
| | | formula | `square-function` |

## 5. Data model

A sketch; each milestone settles its own tables.

| Table | Holds |
|---|---|
| `members` | People and agents: name, email, password digest (both null for an agent), kind, role, `owner_id` (an agent's person), `deactivated_at`, `removed_at` (#54: a removed member, a tombstone with no email or password). Never deleted; the change log points at them |
| `sessions` | A signed-in browser: member, address, user agent, `last_active_at` |
| `invites`, `password_resets` | One-time links: token digest, role or member, who made it, `expires_at`, `used_at`, `revoked_at` |
| `tokens` | An agent's API tokens: name, SHA-256 digest, last used time and address, `expires_at`, `revoked_at` (M11) |
| `idempotency_keys` | The first answer to an API POST with an Idempotency-Key, per member, kept 24 hours (M11) |
| `pages` | Every page: `parent_id`, `kind` (page, table, row), `title`, `position`, `vals` (JSON, rows only), `created_by_id` (null only for a row sent through a public form), `body_version`, `trashed_at`. The body is Action Text; a row's attachment fields hold files attached to it; an embedded view is an attachment naming the view |
| `fields` | A table's fields: `table_id`, `key` (the key in `vals`), `name`, `type`, `position`, `primary`, `options` (select choices, decimals, symbol, include time; later link target, formula text) |
| `links` | One line per side of a link: field, from row, to row, position (M6). A row's vals mirror its lines |
| `views` | A table's views: name, layout, position, filters, sorts, group_by, hidden_fields, field_order, field_widths, frozen_fields (M5); a form's `form_settings` (JSON) and `form_token_digest` (its public link, null when off) (M8); card_fields, hidden_columns, collapsed_columns, date_field, end_date_field (M7) |
| `workspaces` | The workspace's settings, one row: week_start (M7); time_zone, today_on (the date the time-reading formulas were last worked out for) and demo (what the sample workspace made, M15) |
| `changes` | The change log: page, field key, old value, new value (JSON), member or form, time. On a table, field definitions |

**Who made a change (M8).** A change is made by a member (`member_id`) or by
a public form (`form_id`, the form view), never neither: `member_id` may be
null and a check constraint (`changes_have_an_actor`) requires one of the
two. `form_id` has no foreign key: a form can be deleted and its rows'
history stays, read as "Public form: a deleted form". M13: `import_id` marks
the changes an import made (no foreign key; imports are kept), so the panel
shows the import as one entry. A row sent through a
public form has no creator (`pages.created_by_id` null, allowed only for
rows: the model requires it for pages and tables). Nothing may assume a
change has a member: who made it is named only by
`Activity::Sentences.actor_name` ("Public form: Job requests"), a change's
live signal has `by: null`, and notifications from it have no actor. A
member's form is logged as that member. M12's rules added their own actor
column the same way: `rule_id`, no foreign key, and the constraint takes
any of the three.
| `imports` | M13: a file being imported: member, parent, the table made (no foreign key: a cancelled import removes it), its BulkTask, file name and format, state, the preview's choices (`settings` JSON), the first rows (`preview`), progress (`total`, `rows_done`, `imported`), the report (`report`, `refused_count`), `message`. The file is an Active Storage attachment, purged once done |
| `workspace_exports` | M13: an owner's export of the whole workspace: state, the one-time link (`token_digest`, `expires_at`, `used_at`, `revoked_at`), the zip as an attachment. `kind` (#54): `files`, or `backup`, whose tar waits in `tmp/exports` instead |
| `search_index` | M13: a contentless FTS5 virtual table, one entry per page keyed by its id: `title`, `body`. Holds no text, only the index |
| `comments` | Comments on a page: member, rich text body (mentions are attachments naming members), `edited_at`, `deleted_at` |
| `notifications` | What a member is told in the app: kind (mention, comment, person, rule), page, actor, comment or change, message, `read_at`; a rule's names its rule and run (M12); removed after 90 days |
| `shares` | A page shared with a member at a level, or a public link (token digest, `revoked_at`); `pages.restricted` says which pages the member shares decide |
| `rules` | A table's rules: trigger, action, their settings, maker, on or off and why, rate limit, last run and error, counters (M12) |
| `rule_runs` | Each time a rule was set off: row, depth, state (queued, running, ran, skipped, failed), sentence, delivery; kept 30 days (M12) |
| `rule_dates` | The date values a "date arrives" rule fired for, one per rule, row and value (M12) |
| `webhooks`, `deliveries`, `delivery_attempts` | Where to send row events (URL, sealed secret, tables, events, `allow_private`, when it began failing, when it was switched off and why); each event to send (its frozen payload, state, next try); each try with its status or error (M11) |

## 6. HTTP API and MCP contract

Agents authenticate with `Authorization: Bearer <token>`. Fields are addressed
by key or by name; answers give both. The version is in the path. Settled in
M11, with `docs/API.md` as the reference (every route there, every example
run by a test).

```
GET    /api/v1/pages                    the pages the token may see (?parent_id= for one branch)
GET    /api/v1/pages/:id                one page with its body
POST   /api/v1/pages   PATCH /api/v1/pages/:id   DELETE /api/v1/pages/:id
GET    /api/v1/pages/:id/comments   POST /api/v1/pages/:id/comments   (rows and tables are pages)
GET    /api/v1/tables/:id               a table with its fields and views
POST   /api/v1/tables/:id/fields   PATCH /api/v1/fields/:id   DELETE /api/v1/fields/:id
GET    /api/v1/tables/:id/rows          ?view= &filter= &sort= &offset= &limit=
POST   /api/v1/tables/:id/rows          one row, or up to 100, all or none
GET    /api/v1/rows/:id   PATCH /api/v1/rows/:id   DELETE /api/v1/rows/:id
GET    /api/v1/search?q=                Search#find (M13): pages and rows, filtered through Access, paged
POST   /api/v1/tables/:id/views   GET|PATCH|DELETE /api/v1/views/:id     (M15)
GET    /api/v1/views/:id/board   /calendar?from=&to=   /export          a board's columns, a calendar's rows, CSV
POST   /api/v1/views/:id/form_link   DELETE /api/v1/views/:id/form_link   a form's public link
POST   /mcp                             MCP over streamable HTTP
GET    /up
```

Comments moved from `/api/rows/:id/comments` to `/api/v1/pages/:id/comments`:
any page takes comments, and a row's id is a page id.

MCP tools: `list_pages`, `read_page`, `read_table`, `list_rows`, `read_row`,
`create_row`, `update_row`, `add_comment`, `search`.

Webhook events: `row.created`, `row.updated`, `row.deleted`, each with the
table, the row and its values, the fields that changed (old and new) and who
changed them, signed with a shared secret (`X-Datum-Signature`).

## 7. Milestones

Each milestone is one GitHub issue, one branch, one PR, one worker thread in
its own worktree. `Depends on` shows which milestones can run in parallel.

| M | Deliverable | Depends on | Done when |
|---|---|---|---|
| M0 | `rails new` on SQLite, CI on Linux (macOS by manual dispatch), `scripts/accept.sh` passing, `tokens.css` and fonts from `DESIGN.md`, an icon set chosen | – | `accept.sh` passes with `bin/datum version` |
| M1 | Accounts: sign-in, first-run owner, invites, roles | M0 | §3 row 1 |
| M2 | Pages: tree, sidebar, Lexxy body, trash, the access check | M1 | §3 rows 2–4 |
| M3 | Formula engine in `lib/formula` | M0 | §3 row 5 |
| M4 | Tables, fields and rows; the one write path; the change log recorded | M2 | §3 rows 6–8 |
| M5 | Grid view and saved views | M4 | §3 rows 9–10 |
| M6 | Links, lookups, rollups and formula fields | M3, M5 | §3 rows 11–12 |
| M7 | Board and calendar views | M5 | §3 rows 13–14 |
| M8 | Form view and embedded views | M5 | §3 rows 15–16 |
| M9 | Sharing: restricted pages and public links | M4 | §3 row 17 |
| M10 | Comments, mentions, the change log shown, notifications | M5 | §3 row 18 |
| M11 | Agents, REST API, webhooks, MCP | M6, M9, M10 | §3 rows 19–22 |
| M12 | Rules | M11 | §3 row 23 |
| M13 | Import, export and search | M6 | §3 rows 24–26 |
| M14 | Phone layout and installable web app | M7, M8 | §3 row 27 |
| M15 | Demo workspace, Docker, backup and restore, install guide | all of the above | §3 row 28 and the §8 walk-through |

M3 runs beside M1 and M2. M5 and M9 can run side by side once M4 lands; M7,
M8 and M10 once M5 lands. M6 touches the grid's cells, so it lands before M7
and M8 start changing them. Each milestone is a GitHub issue: M0 is #4
through M15 is #19.

## 8. Acceptance

`scripts/accept.sh` is the acceptance. It runs the gate (RuboCop, Brakeman,
the Minitest suite including system tests, the formula engine's own tests),
then live checks a unit test cannot express, each added by the milestone that
makes it true: it starts the app on a scratch port with a scratch data folder,
signs in, and by M15 builds the demo workspace through the API. The live app runs in the development environment, so CSRF is
checked as in production while plain HTTP still works; `start_server` and
`stop_server` in the script are shared by every milestone's checks.

**The demo workspace, a small-business hub.** It ships as sample data and is
the walk-through that proves v1. Tables: Customers, Deals, Tasks. Links
between them, a lookup of the customer's industry on a deal, rollups of won
value and open deals onto a customer and of open tasks onto a deal, a
formula for weighted value, a board of deals by stage, a calendar of tasks by
due date, a public "New lead" form whose enquiries a rule puts at the stage
Lead, and a rule that notifies a deal's owner when it is won. Changed on
2026-11-30 from a Jobs tracker (Customers, Jobs, Tasks, Materials) for a
trade business: datum is for any kind of business, and its sample and
examples should read that way.

## 9. Still open

- Select option colours, success and warning colours, the logo (`DESIGN.md` §8).
- Date format in the change log for an office team (`DESIGN.md` §2 uses
  `2026-11-29 14:02`).

## 10. Process

- One milestone per worker session in its own worktree, delivered as a draft
  PR. A maintainer reads the full diff and reruns `scripts/accept.sh` before
  the PR is marked ready and squash-merged.
- A diff that touches input handling, concurrency, permissions or stored data
  gets a short edge-case test pass from someone who did not write it.
- Before a release tag: a sceptical review of main from a fresh session on
  each shipping platform, one labelled issue per confirmed bug, each fixed
  with a test.
- GitHub issues are the record of what is planned and what is done.
