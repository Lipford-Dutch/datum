# datum: Design

How datum looks and talks. Status: **starter**, written 2026-11-29 before any
UI code exists. Every value here is a proposal. Once
`app/assets/stylesheets/tokens.css` exists, that file is the source of truth
for values; keep this doc for the rules and delete the value tables below.
Terms are defined in `../CONTEXT.md`.

## 1. Principles

- **The data is the design.** Chrome stays quiet and neutral so rows and
  fields carry the page.
- **One color to act on.** `--brand` marks the primary button, the active
  cell, links and focus. Nothing else is green.
- **Computed looks computed.** Formula, lookup and rollup fields use
  `--accent` on their icon and header so people can tell typed values from
  calculated ones.
- **Borders, not shadows.** Structure comes from hairlines and outlines.
- **Dense but readable.** 14px body, tight cell padding, smooth at 10,000 rows.
- **Light and dark from day one.** Every color is a token with both values;
  never hard-code a hex in a view or component.

## 2. Words

Use the `CONTEXT.md` glossary in every label, empty state, error and doc:
workspace, member, page, table, row, field, link, lookup, rollup, formula,
view, board, form, rule, share.

| Say | Never say |
|---|---|
| table | database, base, sheet |
| row | record, item, entry |
| field | column (a board still has columns), property |
| link | relation, reference |
| board | kanban |
| rule | automation, workflow |
| member | user, seat |

- Sentence case, short, plain. Written for people who are not programmers.
- Errors say what is wrong and where: "Price is empty in this row", not
  "TypeError: nil".
- Dates in the change log and comments are absolute: `2026-11-29 14:02`.
- Counts use the glossary: "3 rows", "Add a field".
- A rule has a trigger and an action. "Trigger" names that half of a rule,
  never the rule itself.

## 3. Color

Contrast checked 2026-11-29: text tokens pass 4.5:1 on `surface-100`,
`surface-200` and `selection` in both themes, except `danger` on `selection`
in dark (4.4:1), so show errors on an unselected ground. `line-strong` holds
3:1 on all three grounds in both themes.

| Token | Light | Dark | Use |
|---|---|---|---|
| `surface-100` | `#fafaf7` | `#161816` | Page background, grid body |
| `surface-200` | `#f1f1ec` | `#1f2220` | Sidebar page tree, grid header, board columns |
| `selection` | `#dcefe8` | `#1d3a32` | Selected cell, row or card |
| `line` | `#dcdcd4` | `#353935` | Grid lines, dividers. Decorative only |
| `line-strong` | `#82857d` | `#7f847e` | Input, checkbox and select borders (3:1) |
| `ink` | `#1d201c` | `#ecede8` | Primary text |
| `ink-muted` | `#5c6159` | `#a3a89f` | Field names, timestamps, change log details |
| `brand` | `#1f6f5c` | `#5cc4a6` | Primary button, links, focus ring, active cell outline |
| `on-brand` | `#ffffff` | `#0f1a16` | Text and icons on a brand fill |
| `accent` | `#9a5200` | `#f0a640` | Formula, lookup and rollup markers |
| `danger` | `#b42318` | `#f97066` | Formula errors, destructive actions |
| `on-danger` | `#ffffff` | `#0f1a16` | Text and icons on a danger fill (white fails on the dark value) |

## 4. Type

IBM Plex Sans and IBM Plex Mono (SIL Open Font License). Self-host the
woff2 files in the app so nothing depends on a hosted font service.

| Style | Family | Size / line | Weight | Use |
|---|---|---|---|---|
| `display` | Sans | 32 / 38px | 600 | Page and table titles |
| `title` | Sans | 22 / 28px | 600 | Headings in a page body |
| `heading` | Sans | 16 / 22px | 600 | View names, card and dialog titles |
| `body` | Sans | 14 / 20px | 400 | Page text, cell values |
| `label` | Sans | 12 / 16px | 500 | Grid header field names, metadata, change log |
| `formula` | Mono | 13 / 20px | 400 | Formula expressions, numbers that must align |

Numbers in number, currency and percent fields use tabular figures
(`font-variant-numeric: tabular-nums`) and align right.

## 5. Space and shape

4px base. Use only these steps.

| Token | Value | Use |
|---|---|---|
| `space-1` | 4px | Icon to label gap, inside select chips |
| `space-2` | 8px | Cell padding, gap between board cards |
| `space-4` | 16px | Card padding, gap between page body blocks |
| `space-6` | 24px | Page margins, space above headings |
| `radius-sm` | 4px | Select chips, checkboxes, active cell outline |
| `radius-md` | 6px | Buttons, inputs, board cards |
| `radius-lg` | 10px | Dialogs, popovers, form view panel |

## 6. Patterns (to firm up as they get built)

- **Active cell:** `selection` fill, 2px `brand` outline, `radius-sm`.
- **Focus:** 2px `brand` ring on every focusable control, never removed.
- **Field header:** `label` style in `ink-muted`; field type icon left of the
  name; computed fields get the icon in `accent`.
- **Select options:** chips with `radius-sm`. Option colors are not chosen
  yet; when they are, each must hold 4.5:1 text in both themes.
- **Phone:** same tokens. Browse, edit fields, fill forms, move cards only.
  Inputs are 16px there (iOS zooms the page on anything smaller) and every
  tap target is at least 44px tall, so rows are taller than on a desktop.

## 7. Starting tokens.css

Drop this in as `app/assets/stylesheets/tokens.css` when the Rails app is
generated, then treat that file as the source of truth.

```css
:root, [data-theme="light"] {
  --surface-100: #fafaf7; --surface-200: #f1f1ec; --selection: #dcefe8;
  --line: #dcdcd4; --line-strong: #82857d;
  --ink: #1d201c; --ink-muted: #5c6159;
  --brand: #1f6f5c; --on-brand: #ffffff;
  --accent: #9a5200; --danger: #b42318; --on-danger: #ffffff;
}
[data-theme="dark"] {
  --surface-100: #161816; --surface-200: #1f2220; --selection: #1d3a32;
  --line: #353935; --line-strong: #7f847e;
  --ink: #ecede8; --ink-muted: #a3a89f;
  --brand: #5cc4a6; --on-brand: #0f1a16;
  --accent: #f0a640; --danger: #f97066; --on-danger: #0f1a16;
}
@media (prefers-color-scheme: dark) {
  :root:not([data-theme="light"]) {
    --surface-100: #161816; --surface-200: #1f2220; --selection: #1d3a32;
    --line: #353935; --line-strong: #7f847e;
    --ink: #ecede8; --ink-muted: #a3a89f;
    --brand: #5cc4a6; --on-brand: #0f1a16;
    --accent: #f0a640; --danger: #f97066; --on-danger: #0f1a16;
  }
}
:root {
  --font-sans: "IBM Plex Sans", system-ui, sans-serif;
  --font-mono: "IBM Plex Mono", ui-monospace, monospace;
  --space-1: 4px; --space-2: 8px; --space-4: 16px; --space-6: 24px;
  --radius-sm: 4px; --radius-md: 6px; --radius-lg: 10px;
}
```

## 8. Still open

- Logo. Until then the wordmark is "datum", lowercase, IBM Plex Sans 600.
- Icon set: one open-source MIT or ISC set (nothing that needs a paid
  service). Needs an icon per field type.
- Select option colors.
- Success and warning colors. Success must not be confused with `brand`,
  which is already green.
- Components: grid cell, board card, select chip, button, input, page tree
  item. Depends on the editor library and grid choice (`PLAN.md` §5).
