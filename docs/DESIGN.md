# datum: Design

How datum looks and talks. Status: **starter**, written 2026-11-29. The
values (colors, type styles, space steps, radii) live in
`app/assets/stylesheets/tokens.css`, the source of truth; this doc keeps the
rules. Terms are defined in `../CONTEXT.md`.

## 1. Principles

- **The data is the design.** Chrome stays quiet and neutral so rows and
  fields carry the page.
- **One color to act on.** `--brand` marks the primary button, the active
  cell, links and focus. Nothing else is green.
- **Computed looks computed.** Formula, lookup and rollup fields use
  `--accent` on their icon and header so people can tell typed values from
  calculated ones.
- **Borders first; shadows only for lift.** Structure comes from hairlines,
  outlines and quiet surface steps (`--surface-0` on elevated cards, inputs,
  panels and overlays; `--surface-100` on the canvas; `--surface-200` on
  chrome wells). Subtle shadow tokens (`--shadow-*`) are reserved for cards
  and floating overlays (popovers, menus, dialogs and drag ghosts).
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

Contrast checked 2026-11-29: text tokens pass 4.5:1 on `surface-0`,
`surface-100`, `surface-200` and `selection` in both themes, except `danger`
on `selection` in dark (4.4:1), so show errors on an unselected ground.
`line-strong` holds 3:1 on all grounds in both themes.

Each color token has a light and a dark value and a stated use, listed in
`tokens.css`. Views and stylesheets use the tokens, never a hex value.

## 4. Type

IBM Plex Sans and IBM Plex Mono (SIL Open Font License), self-hosted as
woff2 files in `app/assets/fonts` so nothing depends on a hosted font
service. The six type styles (display, title, heading, body, label, formula)
are `--type-*` tokens in `tokens.css`, each used whole: `font: var(--type-body)`.

Numbers in number, currency and percent fields use tabular figures
(`font-variant-numeric: tabular-nums`) and align right.

## 5. Space and shape

4px base. Use only the `--space-*` steps and `--radius-*` values in
`tokens.css`; it says what each is for.

## 6. Patterns (to firm up as they get built)

- **Active cell:** `selection` fill, 2px `brand` outline, `radius-sm`.
- **Focus:** 2px `brand` ring on every focusable control, never removed.
- **Field header:** `label` style in `ink-muted`; field type icon left of the
  name; computed fields get the icon in `accent`.
- **Select options:** chips with `radius-sm`. Each choice of a single or
  multi select field has one of eight colors: gray, red, orange, yellow,
  green, blue, purple, pink (`--option-*` in `tokens.css`). Gray is the
  default; a new choice takes the color the field uses least, in that order.
  A select option chip is that color's fill with `ink` text and no border.
  The choice's name is always on the chip; color never carries meaning
  alone. Link chips, lookup lists and mentions stay neutral, so a colored
  chip always means "a select option". On a board, the column heading shows
  its choice's chip; cards do not repeat it. Contrast checked 2026-11-30:
  `ink` on every fill is at least 12.3:1 in light and 8.8:1 in dark.
- **Phone:** same tokens. Browse, edit fields, fill forms, move cards only.
  Inputs are 16px there (iOS zooms the page on anything smaller) and every
  tap target is at least 44px tall, so rows are taller than on a desktop.
  Below 600px wide, or 960px on a touch screen (`phone.css`): the grid is a list of row cards, a menu or
  panel is a sheet along the bottom, the board shows one column at a time,
  and building tables, fields and views says it needs a larger screen.
  Nothing appears only on hover. Installed, the app keeps clear of notches
  and the home indicator. Motion stops for `prefers-reduced-motion`.

## 7. tokens.css

The values that sections 3 to 5 describe are in
`app/assets/stylesheets/tokens.css`. It is the only stylesheet allowed a hex
color (a test enforces it); change a value there, not here.

## 8. Logo

Chosen 2026-11-30: a lowercase "d" whose counter is one cell, beside the
wordmark "datum" (lowercase, IBM Plex Sans 600). The files are in
`app/assets/images/`: `datum-mark.svg` and `datum-mark-on-dark.svg` (the "d" alone), `datum-logo.svg`
and `datum-logo-on-dark.svg` (mark and wordmark), `datum-mark-white.svg`
(on a brand fill). `docs/brand/datum-logo-sheet.png` shows them together.
The app's icons in `public/` are made from the same mark by `bin/icons`.

In the app the SVGs are inlined (`LogoHelper`) with their fills taken from
the tokens, the mark in `brand` and the word in `ink`, so a dark theme shows
the on-dark version without a second hex: the mark (22px) before the
wordmark in the header, the full logo on the signed-out pages (sign-in,
first run, joining, resetting) and on public pages and forms. The README
shows `datum-logo.svg`, or `datum-logo-on-dark.svg` in a dark theme.

## 9. Still open

- Success and warning colors. Success must not be confused with `brand`,
  which is already green.
- Components: grid cell, board card, select chip, button, input, page tree
  item. Built on Lexxy and the hand-written grid (`PLAN.md` §2).
