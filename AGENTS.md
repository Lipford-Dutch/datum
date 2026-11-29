# datum

A self-hosted, open-source database for people who think in tables: typed
columns, linked records, views and formulas, in the family of Airtable, Notion
databases and Microsoft Access. It is also meant to be the shared data layer
that other apps (a CRM, a scheduler, agent tools) can read from and write to.
For small teams who would otherwise pay per seat for a hosted tool.

## Status
planned, no code yet. Last touched 2026-11-29. The shape, stack, feature
matrix and milestones are decided (`docs/PLAN.md`) and the risky parts are
researched (`docs/RESEARCH.md`); M0 has not happened. Issues #4 to #19 are M0
to M15. "Done" for v1 is every row marked v1 in `docs/PLAN.md` §3 passing
`scripts/accept.sh` on Linux and macOS.

## Commands
```bash
bash scripts/accept.sh   # the acceptance; passes once M0 lands (needs the generated Rails app)
```

## Pointers
- `CONTEXT.md` — the glossary. Use its words (table, row, field, view, rule) in code, UI and docs.
- `docs/SPEC.md` — what v1 must do: user stories and how each kind of behaviour is tested.
- `docs/PLAN.md` — goal, decisions, feature matrix, architecture, data model, API contract, milestones.
- `docs/RESEARCH.md` — the editor, grid and storage findings with measurements, and what was not checked.
- `docs/DESIGN.md` — colors, type, spacing and wording rules. A starter until `tokens.css` exists.
- `docs/adr/` — decisions that are hard to reverse.

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- Stands alone: it must install and run without any other project. Other
  programs reach it through the API, webhooks and MCP, never the SQLite file.
- The formula engine is a plain Ruby library with no knowledge of Rails or
  datum's models (ADR 0002).
- Rails 8 the way it ships: Hotwire with import maps (no Node), SQLite for the
  database, queue, cache and cable, Minitest. Give a reason in `docs/PLAN.md`
  §4 before adding a gem.
- One write path for rows and one access check for pages (`docs/PLAN.md` §4).
  Nothing writes a row's values or decides access any other way.
- The grid speaks JSON; everything around it is server-rendered HTML with Turbo.
- One milestone = one issue = one branch = one PR = one worker thread in its own worktree.
- Commits: `<type>: <description>`. The author is the person who ran the
  session; no tool credits and no co-author trailers.
