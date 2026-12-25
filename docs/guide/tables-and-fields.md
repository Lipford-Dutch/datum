# Tables and fields

A **table** holds **rows** that all share one set of **fields**. A Deals
table might have the fields Name, Customer, Stage, Value and Expected close,
and one row per deal.

## Adding a table

You need to be an editor or owner.

- **At the top level:** press **Add a table** in the sidebar.
- **Inside a page:** open the page and choose **+ Add** → **Add a table inside**.
- **From a spreadsheet:** press **Import a file** (see
  [Import and export](import-export.md)).
- **From an existing table:** open the table's **⋯** menu (top right) and
  choose **Duplicate table…**. The dialog offers a **New table name**
  ("Copy of" and the table's name) and **Copy rows as well**; left
  unticked, the copy has the fields and views but no rows. Press
  **Duplicate table**. The copy sits beside the original and keeps its
  fields, select choices, links, lookups, rollups, formulas and views (with
  their filters, sorts, grouping, row height and totals). It does not copy
  rules, webhooks, comments, the change log, the table's notes, public links
  or form links.

![The Duplicate Deals dialog: the new table name "Copy of Deals", Copy rows as well, the line saying Customers and Tasks will each gain a link field to the copy, and Copy links to other tables, ticked](../assets/screens/duplicate-table.png)

  - **Rows** are copied in the background, with their links and files: the
    copy opens at once and shows how far the rows have got, and you can leave
    the page while they go in. If the copy stops, it says how far it got and
    offers **Copy the rest**. Copying rows notifies nobody. A person field
    keeps the member it names, even one deactivated since, and a link keeps
    the linked rows that are not in the trash. A value the copy could not take
    is left out, and the message when it is done says how many and in which
    fields. Only the rows' field values are copied: what is written in a
    row's own page, and its comments, stay with the original.
  - **Links:** a link to the table itself links the copy to itself. A link to
    another table is kept, and that table gains a link field to the copy,
    named as for [any new link](#links-between-tables); the
    dialog names those tables. Untick **Copy links to other tables** to leave
    those links, and the lookups and rollups that read through them, out of the
    copy. Links to a table you may see but not change are left out, and the
    dialog says so. A view filtered by rows of the table itself is filtered
    by the copied rows once they are in; without rows that filter is left
    out. A view that filters, sorts or groups by a field left out goes
    without that. Whatever is left out is named when the copy is made.
  - **Who sees it:** a table restricted to some members gives the copy the
    same members, and the dialog says so.
  - **Files** are shared with the original, not stored twice: either row can
    keep, add or remove files on its own, and deleting the copy leaves the
    original's files where they are.

A new table is called "Untitled" and has one field, **Name**, and one view,
**All rows**. Click the title to rename it.

## The primary field

The first field of every table is its **primary field**. Its value is each
row's title: what the sidebar, links and search show for the row. It is
always text, always first, and cannot be deleted or retyped. You can rename
it.

## Adding a field

There are two ways:

- In the grid, press the **+** at the end of the field headers, give the
  field a name and type, and press **Add field**.
- Below the grid, open **Fields** and fill in **Add a field**: a **Name**,
  a **Type**, and under **Options** anything that type needs. Then press
  **Add field**.

A field name can be up to 100 characters, and no two fields of a table can
share a name.

## Field types

| Type | Holds | Options and limits |
|---|---|---|
| Text | One line of text | Up to 10,000 characters |
| Long text | Several lines of text | Up to 100,000 characters |
| Number | A number, like `1234.5` or `1,234.50` | **Decimal places** (0 to 10); values are rounded when saved. Up to 15 digits |
| Currency | An amount of money | **Decimal places** (2 unless you choose), **Currency symbol** (up to 5 characters, `$` unless you choose) |
| Percent | A percentage: `50` or `50%` both mean 50% | **Decimal places** |
| Checkbox | Ticked or not | |
| Date | A day, like `2026-11-29` | **Include a time** adds a time of day, in the workspace's time zone |
| Single select | One choice from a list | **Choices**, one per line, each with a color; up to 200 |
| Multi select | Any number of choices from a list | As single select |
| Person | One member of the workspace | Only active members can be chosen |
| URL | A web address, which opens from the grid and the row | Up to 2,000 characters |
| Email | An email address | Up to 254 characters |
| Phone | A phone number, like `+1 (555) 010-0199 ext. 12` | Up to 40 characters |
| Attachment | Files | Up to 20 files per row |
| Autonumber | 1, 2, 3… given to each row by datum | A number is never given twice, even after a row is deleted |
| Created time | When the row was added | Set by datum |
| Updated time | When the row last changed | Set by datum |
| Link | Rows of another table, or of the same one | **Linked table**, **Allow more than one row**. See [below](#links-between-tables) |
| Lookup | A field's values from the linked rows | See [Formulas, lookups and rollups](formulas.md) |
| Rollup | A sum, count, average, smallest or largest of linked values | See [Formulas, lookups and rollups](formulas.md) |
| Formula | A value worked out from the row's other fields | See [Formulas, lookups and rollups](formulas.md) |

Autonumber, created time and updated time are **set by datum**: nobody types
into them. Lookup, rollup and formula fields are **worked out by datum**:
their headers and icons are shown in a different color, so you can tell them
from values people typed.

A value of the wrong kind is refused with a sentence that says what is
wrong, such as "Price is not a number: write it like 1234.50, 1,234.50 or
$1,234.50."

### Choices and their colors

Each choice of a single or multi select field has one of eight colors: gray,
red, orange, yellow, green, blue, purple or pink. A new choice takes the
color the field uses least. Change a field's choices under **Fields** →
**Change**:

- rename a choice, and every row that has it keeps it, renamed. A formula
  that compares this field with the old name, such as
  `IF({Stage} = "Won", {Value}, 0)`, is changed to the new name at the same
  time, and so is one on another table that reads the field through a
  lookup; datum says which formulas it updated. Only a text compared
  directly with the field itself is changed (`{Stage} = "Won"`,
  `"Won" != {Stage}`, or a case of `SWITCH({Stage}, …)`). A text compared
  with part of the field, such as `LEFT({Stage}, 3) = "Won"`, or written
  anywhere else, such as a result of `IF`, is left as it is. A formula that
  reads the field in such another way is named too ("left 1 formula that
  reads Stage another way: Short. Check it."), since what it works out may
  change with the new name;
- clear a choice's name to remove it from the field and every row;
- add new choices, one per line, then press **Save choices**.

In the grid you can also add a choice while picking one: type a new name in
the cell's list.

## Links between tables

A **link** field points at rows of another table. A deal links to its
customer; a customer then shows its deals.

1. Add a field of type **Link**.
2. Under **Options**, choose the **Linked table**.
3. Leave **Allow more than one row** ticked if a row may link to several
   (a customer with many deals), or untick it for at most one.

datum adds a **partner** field to the other table at the same time: the same
links, seen from there. Change a link on either side and the other side
follows. Deleting a link field deletes its partner too.

The partner is named after the table you added the link to. If that table is
[restricted](../members/sharing.md) away from anyone who can see the other
table, the partner is called "A table you cannot see" instead, so the
restricted table's name does not show there. Everyone sees the same name for
a field; you can rename it.

To set a link, open the cell (or the row) and pick rows from the list; type
to find one. You may link only to rows of a table you may see.

## Changing a field

Open **Fields** below the grid and press **Change** beside the field, or
open the field's menu in the grid header (click the header, or right-click
it). In the grid, **Edit field…** in that menu shows its name and options
together: a select's choices, a currency's symbol, decimal places, a
formula. You can:

- **Rename** it. Formulas, rules and views that use it follow the new name.
- **Save options**: decimal places, symbol, the formula, and so on.
- **Move up** and **Move down** to change the table's order of fields.
  (In the grid, **Move left**, **Move right** and dragging a header change
  the order in that view only. See [Views](views.md).)
- **Change type…**: see below.
- **Delete** it.

### Changing a field's type

Before a field changes type, datum shows what will happen to the values
already in it, on a screen titled **Change the type of** the field:

- "All 12 values in Price will convert", or
- "3 rows of 12 with a value have values that will not convert to number,
  and will be blank. The change log keeps the old values."

It also lists the formulas, lookups and rollups that read the field, and
rules that will be switched off by the change. Choose the **New type**,
press **Check again** to see the effect, and then confirm.

Changing text to a single or multi select with no choices given makes one
choice for each different value, so nothing is lost.

You cannot change the type of the primary field, a link, a lookup, a rollup
or a formula, and you cannot change another field into a link, lookup,
rollup or formula. Add a new field of that type instead.

### Deleting a field

Deleting a field deletes its values in every row. It does **not** go to the
trash and cannot be undone, so datum asks first. Formulas, lookups and
rollups that read the field show an error naming it; rules that use it are
switched off and say why.

## Rows

Add, change and delete rows in the grid (see
[Working in the grid](grid.md)) or another view.

![A deal of the sample workspace opened as a page: its fields, with the customer it links to, its stage, value and weighted value, above its body](../assets/screens/deal-row.png)

**Every row is also a page.** Open a row (the open button at the start of
its line, ++ctrl+enter++, or **Open row** in its menu) and it shows in a
panel beside the grid (or the board or calendar), with every field to fill
in; each saves as you change it. At the top of the panel, **Previous** and
**Next** step through the rows in the view's order, with the place between
them ("1 of 40"); ++alt+up++ and ++alt+down++, or ++k++ and ++j++ outside a
field, do the same. **Close** (or ++escape++) closes the panel. **Open as a
page** shows the row full size, with:

- every field, to read or change;
- a **body** for notes, photos and files, like any page;
- its **Activity**: comments and the change log.

A row follows its table: whoever may see the table may see its rows, and
whoever may edit the table may edit its rows. A row cannot be shared on its
own.

!!! note "Not yet"
    - Permissions on single rows or fields are not available: access is
      per table (or the page above it).
    - A table is built to stay quick up to 10,000 rows. It does not stop
      you adding more, but past that it may slow down.
    - Formula functions that take a date and time apart (`DAY`, `HOUR` and
      the like) read it in UTC, not in the workspace's time zone.
