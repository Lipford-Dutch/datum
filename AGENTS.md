# datum

A self-hosted, open-source database for people who think in tables: typed
columns, linked records, views and formulas, in the family of Airtable, Notion
databases and Microsoft Access. It is also meant to be the shared data layer
that other apps (a CRM, a scheduler, agent tools) can read from and write to.
For small teams who would otherwise pay per seat for a hosted tool.

## Status
seed, no code yet. Last touched 2026-11-29. Features, stack and architecture
are not decided; `docs/PLAN.md` does not exist until they are.

## Conventions & Gotchas
- Nothing in the build or at runtime may need a paid service.
- Stands alone: it must install and run without any other project.
- Commits: `<type>: <description>`. The author is the person who ran the
  session; no tool credits and no co-author trailers.
