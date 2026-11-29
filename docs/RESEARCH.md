# datum — Research

Background for `PLAN.md`. Written 2026-11-29. It answers the two technical
risks the plan left open (the page editor and the grid) and tests the storage
decision in ADR 0001.

## How this was checked

- **Measured here:** the storage and grid numbers, from a throwaway prototype
  on the branch `prototype/grid-and-storage` (see its `prototype/README.md`).
  Machine: one Linux desktop, SQLite 3.54.1, headless Chromium. Treat the
  numbers as comparisons, not guarantees.
- **Verified against GitHub on 2026-11-29:** the licence, latest release and
  activity of Lexxy, Tabulator, RevoGrid and stimulus_grid, and Lexxy issue #1057.
- **From a web research pass, not verified by us:** everything in §4 about how
  other products are built. Some of its sources are secondary summaries.
- **Not checked at all:** Lexxy running in a real app; Firefox, Safari and
  phones; screen readers; Tabulator with tuned settings; anything above
  100,000 rows.

## 1. Page editor: Lexxy

**Verdict: Lexxy**, through Action Text.

- MIT, from 37signals. 1.0 shipped 2026-09-28; latest is v1.0.4 (2026-11-06).
  Source: <https://github.com/basecamp/lexxy>, <https://dev.37signals.com/lexxy-1-0/>.
- Loads through import maps with no Node build, which matches the stack.
- Mentions are built in ("prompts"). A custom embedded block is an Action Text
  attachable, rendered by the server, which is exactly what an embedded view
  needs. Source: <https://lexxy.dev/docs/prompts/inline-attachments.html>.
- Stores Action Text HTML.

**Known gap:** checklists are not available in an import map and Propshaft
setup; `- [ ]` shows as plain text. Issue #1057, open since 2026-05-19:
<https://github.com/basecamp/lexxy/issues/1057>. The plan lists checkboxes in
the page body, so this needs a small extension of our own, a fix upstream, or
dropping checklists from the first version.

**Runner-up: Tiptap** (MIT core). It has task lists and custom nodes today, but
it expects a bundler and has a paid tier beside the open core. Switch only if
Lexxy proves unworkable once it is running in the app.

Not chosen: Trix (no task lists or tables, and superseded by Lexxy), BlockNote
(MPL and GPL parts, needs React), Editor.js and Quill (no Action Text fit).

## 2. Grid: hand-written, in a Stimulus controller

**Verdict: write the grid ourselves.** Only the rows on screen exist in the
page; rows arrive from the server as JSON in blocks of 200; sorting and
filtering happen on the server.

Measured on 10,000 rows by 30 fields, 1440 by 900 window:

| | Hand-written | Tabulator, loads as you scroll | Tabulator, all rows in the browser |
|---|---|---|---|
| First rows on screen | 198 ms | 486 ms | 565 ms |
| Frame time scrolling 3 rows a frame (median / worst) | 16.7 / 16.8 ms | 33.4 / 333 ms | 33.4 / 67 ms |
| Frames slower than 33 ms, same test | 0 of 302 | 103 of 113 | 116 of 125 |
| Frame time dragging the scrollbar, 30 rows a frame (median / worst) | 16.7 / 50 ms | 66.7 / 300 ms | 83.3 / 183 ms |
| Jump to row 9,000 | 60 ms | 15.5 s (must load every block before it) | 209 ms |
| Elements in the page | 1,416 | 6,789 | 6,789 |
| JavaScript memory | 10 MB | 47 MB | 50 MB |
| Live edits from someone else appear | yes | yes | not tested |

16.7 ms is 60 frames a second. The hand-written grid held it at normal
scrolling speed and showed placeholder rows for a moment when the scrollbar
was dragged faster than blocks could load.

What this does and does not show:
- Tabulator was run with default settings and one frozen column. Tuning might
  close some of the gap. It was not tried.
- The hand-written variant is about 200 lines and does only scrolling, arrow
  keys, typing into a cell, sorting, filtering and live updates. Still to
  write: copy and paste, resizing and reordering fields, grouping, the editors
  for each field type, and a correct ARIA grid for screen readers. A library
  gives several of those for free; that is the cost of this choice.
- Sending the whole table to the browser is 5.1 MB of JSON for 10,000 rows
  (1.0 MB compressed), and it would put sorting and filtering in JavaScript
  while formulas live in Ruby. Server blocks keep one implementation.

Consequences for the architecture:
- The grid does not use Turbo Streams for cells. It talks JSON to two
  endpoints (read a block, write a cell) and listens on one Action Cable
  channel per table for small "this cell changed" events. Turbo and plain
  server-rendered HTML handle everything around it: the page tree, dialogs,
  the form view, settings.
- Prior art worth reading before the milestone: `stimulus_grid`
  (<https://github.com/schappim/stimulus_grid>, MIT, v0.2.0, small and young),
  which uses a Turbo Stream per cell and documents the focus problems that
  causes. Read it; do not depend on it.

Other libraries considered: RevoGrid (MIT core, paid Pro tier), AG Grid
Community (MIT, but grouping is in the paid edition), Handsontable (not free
for commercial use), Glide Data Grid (needs React).

## 3. Storage: ADR 0001 holds

One JSON column per row, measured in SQLite with 30 fields per row. Median times.

| Query | 10,000 rows | 100,000 rows |
|---|---|---|
| A block of 100 rows in table order | 0.2 ms | 0.2 ms |
| Filter on a number, sort by text, first 100 | 12 ms | 125 ms |
| Filter on a select, sort by date, first 100 | 12 ms | 122 ms |
| Sort the whole table by a field, far into the result | 76 ms | 2,221 ms |
| Same sort with an expression index on that field | 0.4 ms | 3.3 ms |
| Board: count per status | 21 ms | 264 ms |
| Calendar: rows due in one month | 13 ms | 127 ms |
| Rollup for one row through a links table | 0.3 ms | 3.8 ms |
| Rollup for every row at once | 23 ms | 339 ms |
| Edit one cell | 0.02 ms | 0.02 ms |

- At the 10,000 row target nothing needs an index. Past it, an expression
  index on a sorted or filtered field brings the time back down, so there is a
  way up that does not change the storage model.
- Storing the column as SQLite's binary JSONB made filters about three times
  faster (12 ms to 4 ms). Not worth it now: plain JSON text is fast enough and
  is readable from Rails and the `sqlite3` shell without conversion.
- Links get their own table (field, from row, to row) besides the value in the
  JSON, so "which rows point at this one" and rollups use an index.
- Field values are keyed by a stable field id, not the field's name, so
  renaming a field touches no rows.

## 4. How others build it (unverified)

From the web research pass; see the caution at the top.

| Product | Licence | Grid | Row storage |
|---|---|---|---|
| Teable | AGPL-3.0 | Canvas, React | Postgres, a real column per field |
| NocoDB | Sustainable Use License (not open source) | Canvas, Vue | Real SQL tables |
| Baserow | MIT core, paid tiers closed | DOM, Vue | Postgres, a real table per table |
| Grist | Apache-2.0 | DOM, own framework | SQLite, a real table per table |
| APITable | AGPL-3.0 | Canvas, React | MySQL |
| Mathesar | GPL-3.0 | DOM, Svelte | Postgres, real tables |
| SeaTable | Partly closed | React | A JSON file per base |

Two things to take from it. Nearly everyone stores real columns, so ADR 0001
is the minority choice and §3 is the evidence for it at our size. And no
permissively licensed product pairs a Notion-style page tree with tables on a
single SQLite file, which is the gap datum is aimed at.
