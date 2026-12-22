# Formulas, lookups and rollups

Three field types work out their value from other values, so nobody has to
type it. datum keeps them up to date: when anything they read changes, they
are worked out again. Their headers and icons are a different color from
typed fields, and their cells cannot be typed into.

| Type | Answers | Example |
|---|---|---|
| **Lookup** | "What is that field, on the row this links to?" | A deal shows its customer's industry |
| **Rollup** | "What do the linked rows add up to?" | A customer shows the value of the deals it has won |
| **Formula** | "What do this row's own fields work out to?" | A deal shows its weighted value: `{Value} * {Probability} / 100` |

Lookups and rollups read **through a link field**, so add the link first
(see [Links between tables](tables-and-fields.md#links-between-tables)).

## Lookups

A lookup shows a field's values from the rows a link points at.

1. Add a field of type **Lookup**.
2. Under **Options**, choose the **Link field** to read through, then the
   **Field to show** from the linked table.

If a deal links to one customer, its lookup shows that customer's industry.
If it links to several rows, the lookup lists each of their values.

A lookup cannot show a link, another lookup, or attachments.

## Rollups

A rollup turns the values a link reaches into one value.

1. Add a field of type **Rollup**.
2. Choose the **Link field**, the **Field to roll up**, and the
   **Function**:

| Function | Gives |
|---|---|
| Sum | The values added up |
| Average | Their average |
| Smallest | The smallest value (or the earliest date) |
| Largest | The largest value (or the latest date) |
| Count of linked rows | How many rows are linked |
| Count of linked rows with a value | How many linked rows have a value in that field |

Sum and average need a number field (number, currency, percent, autonumber,
or a formula or rollup that gives a number). **Decimal places** and **Show
as** (number, currency or percent) set how the result looks.

## Formulas

A formula works out a value from the other fields of the same row, the way
a spreadsheet cell does. Field names go in braces:

```
{Qty} * {Price}
IF({Stage} = "Won", {Value}, 0)
DATEADD({Start}, 14, "days")
```

1. Add a field of type **Formula**.
2. Write the formula (see below), and choose **Decimal places** and **Show
   numbers as** (number, currency or percent) if it gives a number.

A few rules that save surprises:

- **Empty in, empty out.** A formula that reads an empty field gives an
  empty result, not an error, so a new row does not look broken.
- **No guessing.** Adding text to a number is an error, not a guess.
- **Numbers are exact.** `0.1 + 0.2` is `0.3`.
- **TODAY() and NOW()** use the workspace's time zone, and are worked out
  again once a day. See [Settings](../reference/settings.md#in-the-app).

The [formula reference](../FORMULAS.md) lists every operator and function,
with examples.

### The formula editor

In the grid, choose **Edit formula…** from the field's header menu (or add a
new formula field there). The editor:

- lists the table's **Fields** and the **Functions**, each with a line of
  help; click one to put it in;
- says what the formula gives ("Gives a number.") or, if it is wrong, what
  is wrong and where, in a sentence;
- shows the result for the **First rows** of the table as you type.

Press **Save formula** when it reads right.

### Mistakes

A formula that cannot be saved says why in plain words, with its place: a
misspelt field, a missing bracket, a function given the wrong kind of value.
A row whose value cannot be worked out (dividing by zero, say) shows
**Error** in that cell; click it to read why.

**Loops are refused when saved.** If formula A reads formula B and B reads
A, datum names the fields in the loop: "These formulas read each other in a
loop: …". A formula cannot read its own field.

## Values you cannot see

A lookup or rollup that reads from a table you may not see does not show
those values to you. It shows a count instead, such as "2 rows you cannot
see". Its own table can still show it to members who may see both.

## When a field they read changes

- Rename a field, and formulas that use it follow the new name.
- Rename a choice of a select field, and a formula that compares the field
  with the old name (`IF({Stage} = "Won", …)`) is changed to the new one;
  datum lists the formulas it changed, and the ones that read the field
  another way (`LEFT({Stage}, 3) = "Won"`), left as written, for you to
  check. See
  [Choices and their colors](tables-and-fields.md#choices-and-their-colors).
- Delete a field, and anything that reads it shows an error naming it.
- Change a field's type, and the readers are worked out again; a value of
  the wrong kind shows an error in that row. The [type change
  screen](tables-and-fields.md#changing-a-fields-type) lists them first.

A change that touches many rows is worked out in the background; cells show
"Recalculating…" until they are done.
