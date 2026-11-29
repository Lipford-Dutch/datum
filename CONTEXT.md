# datum

The words datum uses for its own concepts. One definition each.

## Language

**Workspace**:
Everything in one datum install: its members and its tree of pages. One install holds exactly one workspace.
_Avoid_: Organisation, account, tenant, base

**Member**:
A person or agent with a role in the workspace (owner, editor or viewer).
_Avoid_: User, seat

**Page**:
A titled node in the workspace tree with a rich text body and, optionally, child pages. Tables and rows are kinds of page.
_Avoid_: Document, note, doc

**Table**:
A page whose children are rows that share one set of fields.
_Avoid_: Database (that word means the SQLite file), base, sheet, collection

**Row**:
A page that belongs to a table. It has a value for each of the table's fields and a body like any other page.
_Avoid_: Record, item, entry

**Field**:
A named, typed attribute that every row of a table has.
_Avoid_: Column, property, attribute

**Link**:
A field whose value is one or more rows of another table (or the same one).
_Avoid_: Relation, reference, foreign key

**Lookup**:
A field that shows a field's value from the rows reached through a link.

**Rollup**:
A field that reduces the values reached through a link to one value, such as a sum or a count.

**Formula**:
A field whose value is computed from other fields of the same row by an expression.
_Avoid_: Calculated field, computed column

**View**:
A saved way of showing one table: a layout (grid, board, calendar or form) with its own filters, sorts, grouping and visible fields.

**Board**:
The view layout that shows rows as cards in columns, one column per option of a select field.
_Avoid_: Kanban

**Form**:
The view layout that collects values for a new row, from a member or from anyone holding its link.

**Rule**:
A built-in automation on one table: when a row is created or changes in a stated way, datum performs a stated action.
_Avoid_: Automation, workflow (workflows belong to outside tools), trigger

**Share**:
A grant on one page, to named members or by public link, that its child pages inherit.
