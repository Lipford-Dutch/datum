# Decisions

Some choices in datum are hard to undo. Each is written down as an
**architecture decision record** (ADR): what was decided, why, and what it
costs.

| ADR | Decision |
|---|---|
| [0001: Rows are pages with JSON values](../adr/0001-rows-are-pages-with-json-values.md) | A row is a kind of page, and its field values live in one JSON column, keyed by field id. |
| [0002: Own formula engine](../adr/0002-own-formula-engine.md) | datum has its own formula language and engine, a plain Ruby library. |

The other decisions (the stack, the feature list, the data model and the API
contract) are in the build plan, `docs/PLAN.md`, and the research behind
them in `docs/RESEARCH.md`. Both are in the repository, for the people
building datum.
