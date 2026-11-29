# datum

A self-hosted, open-source database for people who think in tables: typed
columns, linked records, views and formulas, in the family of Airtable, Notion
databases and Microsoft Access. It is also meant to be the shared data layer
that other apps (a CRM, a scheduler, agent tools) can read from and write to.
For small teams who would otherwise pay per seat for a hosted tool.

## Status
planned, no code yet. Last touched 2026-11-29. The shape and stack are decided
(`docs/PLAN.md` §2): a Notion-style workspace where tables lead, Rails 8 with
Hotwire on SQLite. Editor, grid and storage are researched (`docs/RESEARCH.md`);
the feature matrix and milestones are not written.

## Pointers
- `CONTEXT.md` — the glossary. Use its words (table, row, field, view, rule) in code, UI and docs.
- `docs/PLAN.md` — goal, decisions, what is not in v1, the demo workspace, open questions.
- `docs/RESEARCH.md` — the editor, grid and storage findings with measurements, and what was not checked.
- `docs/DESIGN.md` — colors, type, spacing and wording rules. A starter until `tokens.css` exists.
- `docs/adr/` — decisions that are hard to reverse.

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- Stands alone: it must install and run without any other project. Other
  programs reach it through the API, webhooks and MCP, never the SQLite file.
- The formula engine is a plain Ruby library with no knowledge of Rails or
  datum's models (ADR 0002).
- Commits: `<type>: <description>`. The author is the person who ran the
  session; no tool credits and no co-author trailers.
