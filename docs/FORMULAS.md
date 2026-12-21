# Formulas

A formula field works out its value from the other fields of the same row,
the way a cell in a spreadsheet does. You write the formula once for the
field, and every row of the table gets its own result. When a field the
formula reads changes, the result changes with it.

```
{Qty} * {Price}
```

## The example row

The examples on this page read one row of an Orders table, and are worked out as
if it were 29 November 2026 at 14:02.

| Field | Type | Value in the row |
|---|---|---|
| Item | Text | Logo redesign |
| Qty | Number | 3 |
| Price | Currency | 2.50 |
| Status | Single select | Open |
| Due | Date | 2026-12-01 |
| Started | Date | 2026-11-15 |
| Created | Created time | 2026-11-02 09:30 |
| Done | Checkbox | not ticked |
| Notes | Long text | blank |
| Tags | Multi select | red, blue |
| Costs | Lookup | 10, 2.50 |

An example is written as the formula, an arrow, and what the cell shows:
`{Qty} * {Price}` → `7.5`. Text results are shown in quotes, and a blank
result as `blank`.

## Writing a formula

- **Fields** go in braces: `{Qty}`. Spaces just inside the braces do not
  matter. Capitals do not matter either, unless two fields differ only by
  capitals: then write the name exactly. If a field's name has a brace in it,
  put a backslash before the brace: `{Size \{cm\}}`.
- **Text** goes in straight double quotes: `"Open"`. To put a quote inside
  text, write `\"`; for a backslash, write `\\`.
- **Numbers** are written plainly, with a point for decimals: `2.50`, `0.07`.
  No thousands separators, no currency signs.
- **TRUE** and **FALSE** are the two values of a checkbox.
- **Functions** are a name followed by brackets holding their values,
  separated by commas: `ROUND({Price}, 1)`. Function names can be written in
  any capitals; this page uses capitals.
- **Brackets** group a part of the formula so it is worked out first:
  `({Qty} + 1) * {Price}`.

## Kinds of value

Every value is one of these kinds: text, a number, true or false, a date, a
date and time, a list, or blank. A formula never turns one kind into another
by guessing. Adding text to a number, or comparing a date with a number, is an
error, not a guess.

- **Numbers are exact.** `0.1 + 0.2` is exactly `0.3`. Division keeps 20
  significant digits, so `1 / 3` gives `0.33333333333333333333`.
- **Empty text is blank.** A text field with nothing in it, and `""`, are
  both blank.

## Operators

| Operator | Meaning | Example |
|---|---|---|
| `+` | add | `{Qty} + 1` → `4` |
| `-` | subtract, or put in front of a value to make it negative | `{Qty} - 5` → `-2` |
| `*` | multiply | `{Qty} * {Price}` → `7.5` |
| `/` | divide | `{Price} / 4` → `0.625` |
| `&` | join as text | `{Item} & " (" & {Status} & ")"` → `"Logo redesign (Open)"` |
| `=` | equal to | `{Status} = "open"` → `TRUE` |
| `!=` | not equal to | `{Qty} != 3` → `FALSE` |
| `<` | less than | `{Due} < TODAY()` → `FALSE` |
| `<=` | less than or equal to | `{Qty} <= 3` → `TRUE` |
| `>` | greater than | `{Price} > 2` → `TRUE` |
| `>=` | greater than or equal to | `{Started} >= {Due}` → `FALSE` |

`*` and `/` are worked out before `+` and `-`, those before `&`, and `&`
before the comparisons: `1 + 2 * 3` → `7`. Use brackets to change the
order: `(1 + 2) * 3` → `9`.

- `+ - * /` work on numbers only. To move a date, use `DATEADD`; to count the
  time between two dates, use `DATEDIF`.
- `&` turns numbers, dates and TRUE or FALSE into text as it joins them:
  `"Due " & {Due}` → `"Due 2026-12-01"`. A date and time joins as
  `2026-11-02 09:30`.
- Comparisons need two values of the same kind. Text is compared without
  regard to capitals, so `"Open" = "OPEN"` → `TRUE`. TRUE and FALSE can only
  be compared with `=` and `!=`.

## Blank values

A new row usually has empty fields. So that it shows nothing rather than an
error:

- Arithmetic or a comparison with a blank value gives blank:
  `{Notes} = "x"` → `blank`, and `{Qty} * {Notes}` would be blank too if
  Notes were a number field.
- `&` and `CONCAT` treat a blank as empty text: `{Item} & {Notes}` → `"Logo redesign"`.
- `IF`, `AND`, `OR` and `NOT` treat a blank as FALSE.
- `SUM`, `AVERAGE`, `MIN`, `MAX` and `COUNT` skip blanks.
- To test for a blank, use `ISBLANK`: `ISBLANK({Notes})` → `TRUE`.

## Lists

A multi select, a lookup or a link can hold several values: a list.

- `SUM`, `AVERAGE`, `MIN`, `MAX`, `COUNT` and `CONCAT` take lists:
  `SUM({Costs})` → `12.5`.
- A list of one value stands for that value anywhere.
- A list with no values is blank, and blanks inside a list do not count.
- A list of two or more values where one value is needed is an error that
  names the functions to use: `{Tags} & "!"` →
  `Error: Tags has 2 values where one is needed. Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one.`

## Functions

### IF

`IF(condition, value if true, value if false)` gives the second value when the
condition is TRUE and the third otherwise. Leave out the third value to get a
blank instead. Only the value it gives is worked out.

`IF({Qty} > 2, "Big order", "Small order")` → `"Big order"`

### AND

`AND(condition, ...)` is TRUE when every condition is TRUE.

`AND({Qty} > 2, {Status} = "Open")` → `TRUE`

### OR

`OR(condition, ...)` is TRUE when at least one condition is TRUE.

`OR({Done}, {Qty} > 5)` → `FALSE`

### NOT

`NOT(condition)` turns TRUE into FALSE and FALSE into TRUE.

`NOT({Done})` → `TRUE`

### SWITCH

`SWITCH(value, match, result, match, result, ..., otherwise)` compares the
value with each match in turn, the way `=` does, and gives the result after
the first one that is equal. The last value, `otherwise`, is given when none
match; leave it out to get a blank.

`SWITCH({Status}, "Open", 1, "Waiting", 2, 3)` → `1`

### IFERROR

`IFERROR(value, value if error)` gives the first value, or the second if the
first is an error.

`IFERROR({Qty} / 0, 0)` → `0`

### ISBLANK

`ISBLANK(value)` is TRUE when the value is blank: an empty field, empty text,
or a list with no values.

`ISBLANK({Notes})` → `TRUE`

### SUM

`SUM(number, ...)` adds numbers and the numbers in lists. With nothing to add
it gives 0.

`SUM({Costs}, {Qty})` → `15.5`

### AVERAGE

`AVERAGE(number, ...)` adds the numbers and divides by how many there are.
With nothing to average it gives a blank.

`AVERAGE({Costs})` → `6.25`

### MIN

`MIN(value, ...)` gives the smallest number, or the earliest date. The values
must all be numbers, all dates, or all dates and times.

`MIN({Costs})` → `2.5`

### MAX

`MAX(value, ...)` gives the largest number, or the latest date.

`MAX({Due}, {Started})` → `2026-12-01`

### COUNT

`COUNT(value, ...)` counts the values that are not blank, of any kind,
including each value in a list.

`COUNT({Tags}, {Notes})` → `2`

### ROUND

`ROUND(number, places)` rounds to that many places after the point; a half
rounds away from zero. Leave out the places to round to a whole number. Negative places
round to tens, hundreds and so on.

`ROUND(2.567, 2)` → `2.57`

`ROUND(-2.5)` → `-3`

### ROUNDUP

`ROUNDUP(number, places)` rounds away from zero.

`ROUNDUP(2.01)` → `3`

### ROUNDDOWN

`ROUNDDOWN(number, places)` rounds towards zero.

`ROUNDDOWN(1234, -2)` → `1200`

### ABS

`ABS(number)` gives the number without its minus sign.

`ABS({Qty} - 5)` → `2`

### CONCAT

`CONCAT(value, ...)` joins values as text, like `&`. It also takes lists,
whose values are joined with a comma and a space.

`CONCAT({Item}, ": ", {Tags})` → `"Logo redesign: red, blue"`

### LEN

`LEN(text)` counts the characters in the text. A blank has 0.

`LEN({Item})` → `13`

### LOWER

`LOWER(text)` gives the text in small letters.

`LOWER({Status})` → `"open"`

### UPPER

`UPPER(text)` gives the text in capitals.

`UPPER({Status})` → `"OPEN"`

### TRIM

`TRIM(text)` removes spaces at the start and end, and turns each run of spaces
inside into one.

`TRIM("  Logo   redesign ")` → `"Logo redesign"`

### LEFT

`LEFT(text, count)` gives the first `count` characters. Leave out the count to
get the first character.

`LEFT({Item}, 4)` → `"Logo"`

### RIGHT

`RIGHT(text, count)` gives the last `count` characters. Leave out the count to
get the last character.

`RIGHT({Item}, 8)` → `"redesign"`

### MID

`MID(text, start, count)` gives `count` characters, starting from character
number `start` (the first character is 1).

`MID({Item}, 6, 3)` → `"red"`

### TODAY

`TODAY()` gives today's date.

`TODAY()` → `2026-11-29`

### NOW

`NOW()` gives the date and time now.

`NOW()` → `2026-11-29 14:02`

### DATEADD

`DATEADD(date, count, unit)` moves a date by a whole number of `"days"`,
`"weeks"`, `"months"` or `"years"`. A negative count moves it back. Adding
months or years keeps the day of the month, or gives the month's last day when
the month is shorter. A date and time keeps its time of day.

`DATEADD({Due}, 2, "weeks")` → `2026-12-15`

`DATEADD(DATEADD({Due}, 30, "days"), 1, "months")` → `2027-01-31`

`DATEADD(DATEADD({Due}, 61, "days"), 1, "months")` → `2027-02-28`

### DATEDIF

`DATEDIF(from, to, unit)` counts the whole `"days"`, `"weeks"`, `"months"` or
`"years"` from the first date to the second. The count is negative when the
second date is earlier. Both must be dates, or both dates and times.

`DATEDIF({Started}, {Due}, "days")` → `16`

`DATEDIF({Due}, TODAY(), "days")` → `-2`

### YEAR

`YEAR(date)` gives the year of a date.

`YEAR({Due})` → `2026`

### MONTH

`MONTH(date)` gives the month of a date, 1 for January to 12 for December.

`MONTH({Due})` → `12`

### DAY

`DAY(date)` gives the day of the month.

`DAY({Due})` → `1`

### WEEKDAY

`WEEKDAY(date)` gives the day of the week, 1 for Monday to 7 for Sunday.

`WEEKDAY({Due})` → `2`

## When a formula is refused

A formula is checked when you save it. If something is wrong, it is not saved,
and datum says what to fix and where. Positions count characters from the
start of the formula, starting at 1. In these messages, *N* is a position,
*X* is what was written there, and *Name* is a field.

| Message | What to do |
|---|---|
| The formula is empty. Write a formula, such as {Qty} * {Price}. | Write a formula. |
| There is a ( at position *N* with no matching ). | Add the missing `)`. |
| There is a ) at position *N* with no matching (. | Remove the `)` or add a `(` before it. |
| The formula ends too soon: something is missing after the *X* at position *N*. | Finish the formula. |
| There is a *X* at position *N* where a value should be. | Put a field, number, text or function there. |
| There is *X* at position *N* right after another value. Put an operator such as + or & between them. | Join the two values with an operator, or with a `,` inside a function. |
| There is a , at position *N* outside a function's brackets. | Commas only separate a function's values. |
| The text that starts at position *N* has no closing ". Put a " at the end of the text. | Close the text with `"`. |
| The field name that starts at position *N* has no closing }. Put a } after the name. | Close the field with `}`. |
| There is an empty {} at position *N*. Put a field name between the braces. | Name a field. |
| There is a *X* at position *N* that a formula cannot use. | Remove the character. Text goes in straight double quotes, fields in braces. |
| There is a <> at position *N*. Use != for "not equal to". | Write `!=`. |
| There is a == at position *N*. Use a single = to compare. | Write `=`. |
| *X* at position *N* is not a field or a value. Put field names in braces, like {*X*}, and put brackets after a function, like *X*(...). | Put braces round a field name, or brackets after a function. |
| There is no field called {*Name*} at position *N*. Check the spelling. | Pick a field that exists. |
| {*Name*} at position *N* could mean *A* or *B*. Write the name with the same capitals as the field. | Write the name with its exact capitals. |
| There are 2 fields called *Name*, so {*Name*} at position *N* could mean any of them. Rename one of them. | Give the fields different names. |
| {deleted field} at position *N* is a field that was deleted. Use another field or take it out. | Replace it with a field that exists. |
| There is no function called *X* at position *N*. Check the spelling against the list of functions. | Use a function from this page. |
| *X* at position *N* needs 1 or 2 values, not 3. | Give the function the number of values it takes. |
| The formula is *N* characters long. The most it can have is 10000. | Shorten the formula. |
| The formula has too many brackets, functions or minus signs inside each other at position *N*. The most it can have is 100 levels. | Simplify the formula. |
| These formulas read each other in a loop: *A* reads *B* and *B* reads *A*. Change one of them to break the loop. | Change one of the formulas so they do not read each other. |
| *Name* reads itself. A formula cannot use its own field. | Take the field out of its own formula. |

## When a cell shows Error

A formula that is saved can still fail on one row, for example when a value
in that row is the wrong kind. The cell shows **Error**, and the row's page
says what is wrong. Other rows are not affected. `IFERROR` catches an error
and gives a value of your choice instead. In these messages, *Name* is the
field involved, or a description such as "The result of ROUND at position 5"
when the value is worked out inside the formula.

| Message | Why |
|---|---|
| *Name* is text, not a number. | A number was needed. The same message names other kinds: a date, text, true or false. |
| *Name* is a date, not a number. Use DATEADD or DATEDIF to work with dates. | Arithmetic was used on a date. |
| *Name* is a number and *Other* is text, so they cannot be compared. | A comparison needs two values of the same kind. |
| TRUE and FALSE can only be compared with = or !=, not >. | TRUE and FALSE have no order. |
| *Name* has 2 values where one is needed. Use SUM, AVERAGE, MIN, MAX, COUNT or CONCAT to turn them into one. | A list was used where one value was needed. |
| *Name* has a value that is text, not a number. | A list given to SUM, AVERAGE, MIN or MAX holds a value of the wrong kind. |
| Cannot divide by zero. | The number after `/` is 0. When it is a field, the message says so: "Cannot divide by zero: Price is 0." |
| ROUND needs a whole number of places, not 1.5. | The function needs a whole number there. LEFT, RIGHT, MID and DATEADD say the same. |
| ROUND can round to at most 100 places, not 101. | Round to fewer places. |
| LEFT needs 0 or more characters, not -1. | Counts of characters cannot be negative. RIGHT and MID say the same. |
| MID needs a start of 1 or more, not 0. | The first character is number 1. |
| DATEADD needs a unit of "days", "weeks", "months" or "years", not "hours". | Use one of the four units. DATEDIF says the same. |
| DATEADD would give a date outside the years 1 to 9999. | Move the date by less. |
| *Name* has an error: Cannot divide by zero. | The field this formula reads is a formula that failed on this row. Fix that formula, or catch the error with `IFERROR`. |
| *Name* holds a value that a formula cannot read. | The stored value is damaged. Edit the field in this row. |

## Renaming and deleting fields

A saved formula remembers its fields, not their names, so renaming a field
never breaks a formula: the formula shows the new name. If a field the formula
reads is deleted, the formula shows `{deleted field}` in its place, and cannot
be saved again until that part is changed. Until then every row shows an
error that names the field: "Qty was deleted, and this formula reads it.
Change the formula to take it out." datum says which formulas, lookups and
rollups read a field before you delete or retype it.

## Formulas that read formulas

A formula can read another formula field. datum works them out in the right
order, and when one changes, every formula that reads it, directly or through
another formula, is worked out again. Formulas cannot read each other in a
loop; datum refuses to save a formula that would close one, and names the
fields in the loop.

## Links, lookups and rollups in a formula

- A **link** field gives the titles of the rows it links to, as a list.
- A **lookup** gives the looked-up values, one per linked row, as a list.
  Use `SUM`, `COUNT`, `CONCAT` and the like to turn it into one value.
- A **rollup** gives one number, or a date when it takes the smallest or
  largest of dates.
- Rows in the trash do not count in any of them.
- A percent field gives the number shown: 50 for 50%.

A formula can read any field of its own table, including lookups, rollups
and other formulas, so a formula can reach another table's values through
a lookup or a rollup.

## When a formula is worked out

A formula is worked out again when the row is written and a field it reads
changes, directly or through a lookup, a rollup or another formula, even
when that change was made in another table. It is not worked out again
every time the row is looked at.

`TODAY()` and `NOW()` are the exception: a formula that uses them is worked
out when its row is written, and once a day for every row, just after
midnight. In between, it keeps the value it had then. "Today" and "midnight"
are in the workspace's time zone, which an owner sets on the Workspace
screen, in the account menu. A new workspace starts with the zone whoever runs datum
gave it (the `DATUM_TIME_ZONE` setting, such as `America/New_York`), or UTC.
Changing the zone works out every formula that uses `TODAY()` or `NOW()`
again.

When one change reaches more than a few hundred rows (renaming a customer
with thousands of deals), the first few hundred are worked out at once and
the rest in the background; the grid marks those cells as recalculating
until they are done. Changing a formula works out every row of its table
again in the same way.

## How a result is shown

The kind of value a formula gives decides how its cell is drawn and how it
can be filtered and sorted: a number lines up as a number, a date sorts as a
date, TRUE and FALSE filter like a checkbox. For a number you can choose to
show it as a plain number, as currency or as a percent, and how many decimal
places to show; what is stored keeps its own digits, up to 15 of them. A
result of 1,000,000,000,000,000 or more (either side of zero) cannot be
stored: the cell shows Error, "The result is too large to store". Text a
formula gives can be at most 100,000 characters, as much as a long text
field holds; past that the cell shows Error, "The result is too long".

A formula that reads another formula reads its value as it is stored: the
same number, to the same 15 digits, however the row came to be worked out.

A cell that shows Error is found by the filter "is an error" and by "is not
empty", and by no other filter: it is never greater or less than anything.
Sorted, errors come last either way, after the empty cells. Grouped, the
empty cells are one group and the errors another, after it.

A lookup or rollup that reads a value with an error, and a formula that
reads one, show an error too, naming the field it came from.

## Limits

- A formula can be up to 10000 characters long.
- Text can be at most 100,000 characters at every step, not only in the
  result.
- A formula that reads or makes more than 10 million characters or list items
  for one row shows Error.
- Brackets, functions and minus signs can sit inside each other up to 100
  levels deep.
- `ROUND`, `ROUNDUP` and `ROUNDDOWN` round to at most 100 places either side
  of the point.
- Dates run from the year 1 to the year 9999.
