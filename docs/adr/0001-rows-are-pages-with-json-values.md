# Rows are pages, with field values in one JSON column

Decided on 2026-11-29. A table is a page and each of its rows is a child page;
a row's field values are stored together in one JSON column, and the field
definitions are stored separately. This follows from wanting every row to open
as a page with its own body, and it means adding, renaming or retyping a field
never changes the SQLite schema.

## Considered options

- **A real SQL table per user table.** Fast filtering and directly queryable
  by other tools, but every field change is a live schema change, which SQLite
  handles by rebuilding the table.
- **One row per value (entity, field, value).** Flexible, but sorting and
  filtering need a join per field.

## Consequences

- Filtering and sorting read JSON. The target is 10,000 rows per table; past
  that, expression indexes or a move to real tables would be needed.
- Other programs reach the data through the API, not by opening the SQLite file.
