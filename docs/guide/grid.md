# Working in the grid

The **grid** shows a table's rows as lines and its fields as columns, like a
spreadsheet. It stays quick with thousands of rows: scroll as far as you
like, and rows load as you reach them.

![The open tasks of the sample workspace in the grid, soonest due first: each task's deal, due date, assignee and priority](../assets/screens/open-tasks.png)

Viewers can scroll, select, copy and use Find, and change how the grid
shows rows for themselves (see [Views](views.md#only-for-you-until-saved)).
Editing needs an editor or owner.

## Moving around

Click a cell to make it the **active cell** (outlined in green). Every
shortcut is also listed in [Keyboard shortcuts](shortcuts.md).

| Key | Does |
|---|---|
| ++up++ ++down++ ++left++ ++right++ | Move one cell |
| ++tab++ / ++shift+tab++ | Move right / left, wrapping to the next or previous row |
| ++page-up++ / ++page-down++ | Move a screen up / down |
| ++home++ / ++end++ | First / last field of the row |
| ++ctrl+home++ / ++ctrl+end++ | First cell of the first row / last cell of the last row |
| ++ctrl+enter++ | Open the row (on a Mac, ++cmd+enter++ too) |
| ++ctrl+f++ | Find in this table (on a Mac, ++cmd+f++ too) |
| ++shift+f10++ or the context-menu key | The row's menu |
| ++escape++ | Shrink the selection back to the active cell |

The first field stays in place as you scroll sideways. To keep more fields
in place, open a field's header menu and choose **Freeze up to here**
(**Unfreeze** undoes it). Like every change to how the grid shows its rows,
this is for you alone until saved for everyone (see
[Only for you until saved](views.md#only-for-you-until-saved)).

## Typing into cells

- **Start typing** in a cell to replace its value, or press ++enter++,
  ++f2++ or double-click to edit what is there.
- Press ++enter++ to save and move down, ++tab++ to save and move right,
  ++escape++ to cancel.
- A **checkbox** toggles with ++space++ or a click on the box.
- Each field type has its own editor: a date picker for dates, a list of
  choices for selects (type to narrow it; type a new name to add a choice),
  a list of members for a person field, a list of rows for a link, and an
  **Add files** button for attachments.
- Formula, lookup and rollup cells cannot be typed into: datum works them
  out. A cell that cannot be worked out shows **Error**; click it again to
  see why.

A web address, an email or a phone number has a small icon beside it that
opens it, emails it or calls it.

A value is saved the moment you leave the cell. If datum refuses it (text
in a number field, say), the cell goes back and the reason shows beside it.

If someone else changed the same cell while you were typing, datum tells you
and offers **Keep mine**, or **Copy your text** so you can paste it again.

## Selecting and bulk actions

- **Drag** across cells, or hold ++shift++ and click or use the arrow keys,
  to select a block. ++ctrl+shift+end++ and ++ctrl+shift+home++ select to
  the last or the first cell, and ++ctrl+a++ (++cmd+a++ on a Mac) selects
  every cell of the view; in a cell you are editing it selects the text.
- Press ++delete++ or ++backspace++ to clear the selected cells. datum asks
  first when that is more than 1,000 cells.
- Clearing and the bulk actions below change the rows you selected on
  screen, also while **Find** is open and after an edit has moved a row out
  of the view's filter or order. Part of a long selection (such as one
  made with ++ctrl+shift+end++) may not be loaded yet. datum changes
  nothing and says "These rows have changed. Refresh and select again."
  when the grid shows "Rows have changed" at the time, or when rows there
  have been added, removed or moved to its ends, or the view has more or
  fewer rows than the grid read. One case is not caught: a row moving out
  of the part not loaded while another moves in, which the grid had not
  yet heard of. The count, the ends and the total are as they were, and
  those rows were never on your screen, so there is nothing to compare
  them with; press **Refresh** first when others are editing the table.
- When two or more rows are selected, editors and owners see a bar beside
  the toolbar that says how many ("3 rows selected"), with **Edit field…**,
  **Move to trash** and **Clear** (which only drops the selection). The
  row's menu has the same two actions, named for the count ("Edit 3
  rows…", "Move 3 rows to trash"):
    - **Edit field…** sets or clears one editable field across all selected
      rows at once, logging every change and recalculating dependent formulas.
      **Apply** waits until you choose a value or tick **Clear value**.
      An edit of up to 500 rows can be undone with **Ctrl+Z** (**Cmd+Z**
      on Mac). One over 500 rows, and a clear of over 500 rows, runs in the
      background and cannot be undone that way: **Ctrl+Z** straight after it
      says "That change was too large to undo here." and changes nothing,
      and the press after that undoes what came before it. To take such a
      change back, run **Edit field…** again with the old value; the
      table's **Activity** shows what each row had before.
    - **Move to trash** asks first ("Move 3 rows to the trash?"), then moves
      the selected rows to the [trash](trash.md), with **Undo** in the
      message that follows.
    - Selections over 500 rows run in the background and report progress in
      the footer. Viewers never see the bar.

![Three rows of the open tasks selected in the grid, and beside the toolbar the bar that reads "3 rows selected" with Edit field…, Move to trash and Clear](../assets/screens/grid-bulk.png)

## Column summaries

A summary row stays pinned to the bottom of the grid (and under each open
group when grouped). Its totals count every row the view's filters keep,
not only the rows scrolled into view:

- By default, the primary column shows **Count** and numeric columns
  (number, currency, percent, and numeric formulas or rollups) show **Sum**,
  formatted with the field's own currency symbol, percent sign and decimal
  places.
- Editors and owners can click any summary cell to choose a calculation,
  for themselves until they save the view for everyone: **Sum**,
  **Average**, **Min**, **Max**, **Count**, **Filled**, **Empty** or
  **None** for numeric fields; **Checked**,
  **Unchecked**, **% Checked**, **Count** or **None** for checkboxes; and
  **Filled**, **Empty**, **Count** or **None** for other fields.
- Viewers see the totals but cannot change them.

## Copy and paste

The grid copies and pastes the way spreadsheets do, so you can move data
between datum and Excel, Google Sheets or Numbers.

- **Copy** (++ctrl+c++, or ++cmd+c++ on a Mac) copies the selected cells as
  tab-separated text. It can copy up to 10,000 rows at once; it loads the
  rows it needs first, and may ask you to copy again once they are loaded.
- **Paste** (++ctrl+v++ or ++cmd+v++) writes into the grid from the active
  cell:
    - a block pastes once, from the top-left of the selection;
    - a single value, or a block that fits the selection a whole number of
      times, **fills** the whole selection, as in a spreadsheet. Copy one
      cell, select a column of cells, and paste to fill them all;
    - if the pasted block reaches past the last row, new rows are added for
      it. datum asks first when that is more than 20 rows.
- You can paste at most 500 rows at a time.
- Each value is checked by its field. Values that are refused are listed,
  and the rest are saved.

## Fill, undo and redo

Drag the small square in the bottom-right corner of a selection up, down,
left or right to repeat its values. Fill skips read-only fields and files.
Like a paste, it checks each value and fills up to 500 rows at once.

With the grid focused, press **Ctrl+Z** (**Cmd+Z** on Mac) to undo an edit,
paste, fill or clear. Add **Shift** to redo, or use **Ctrl+Y** outside macOS.
Inside an editor these shortcuts work on the text you are typing.

Each tab keeps your last 50 changes to the table while you stay on the
view: Find, a filter, sort or grouping, and **Refresh** keep them; leaving
the table or opening another view starts again. If someone else has changed
a cell since, that change can't be undone: the grid says so and drops it,
and pressing **Ctrl+Z** again undoes the change before it. Undoing a paste
that added rows moves those rows to the [trash](trash.md), and redo brings
them back. Clears and edits of more than 500 rows run in the background and
can't be undone with **Ctrl+Z**; your changes before them still can.

## Adding, moving and deleting rows

- **Add a row**, below the grid, adds one at the end.
- ++shift+enter++ adds a row below the active row (or **Insert a row
  below** in the row's menu).
- **Duplicate row**, in the row's menu, adds a copy below it.
- **Drag a row** by the handle before its title to move it. This works only
  when the view has no sort: a sorted view keeps its sort's order.
- **Delete row**, in the row's menu, moves the row to the
  [trash](trash.md); **Undo**, in the message that follows, brings it back.

Open a row's menu with a right-click, ++shift+f10++, or the context-menu key.
It also has **Open row** (the panel beside the grid) and **Open as a page**.
Inside the row panel, use **Previous** and **Next** (or ++k++/++j++ when not
typing in a field, or ++alt+up++/++alt+down++ anywhere in the panel) to step
through rows in the view's current filtered and sorted order. ++up++ and
++down++ on their own scroll the panel.

If a new row does not fit the view's filter, datum says "The row is added.
This view's filter does not show it."

## The field header

Click a field's header (or right-click it) for its menu:

| Item | Does |
|---|---|
| **Rename…** | Renames the field |
| **Edit field…** | Its name and options: a select's choices, a currency's symbol, decimal places |
| **Edit formula…** | For a formula field: the [formula editor](formulas.md#the-formula-editor) |
| **Change type…** | See [Changing a field's type](tables-and-fields.md#changing-a-fields-type) |
| **Hide** | Hides the field in this view |
| **Sort ascending**, **Sort descending** | Sorts this view by the field |
| **Filter by this field…** | Adds a filter on it to this view |
| **Freeze up to here** / **Unfreeze** | Keeps the fields up to here in place when scrolling sideways |
| **Move left**, **Move right** | Moves the field in this view |
| **Wider**, **Narrower** | Changes its width in this view |
| **Delete field…** | Deletes the field and its values, after asking |

Drag a header to move the field; drag its right edge to change its width
(60 to 800 pixels). Hiding, order, widths, frozen fields and sorts change
the view for you alone until you choose **Save for everyone** (see
[Only for you until saved](views.md#only-for-you-until-saved)).
The **+** after the last header adds a field.

## The toolbar

Above the grid: **Fields**, **Filter**, **Sort**, **Group**, **Row height** and
**Find**. A button shows what is set on it, such as "Fields: 2 hidden" or
"Filter: 1". See [Views](views.md). One rule covers all of them but Find: a
change is yours alone ("Only for you") until **Save for everyone**, and
**Reset** goes back to the saved view (see
[Only for you until saved](views.md#only-for-you-until-saved)).

- **Row height** chooses **Compact** (1 line), **Medium** (2 lines) or **Tall**
  (4 lines). Medium and Tall wrap the text in text and long-text cells over
  that many lines.
- **Find** (or ++ctrl+f++ / ++cmd+f++) opens a find box in the toolbar. It
  finds without hiding anything: every row stays where it is, and the cells
  that match are highlighted. Beside the box, datum counts them ("8
  matches", or "No matches"). Press ++enter++ to go to the next match and
  ++shift+enter++ for the previous one; the count then says which one you
  are on ("2 of 8"), and that cell stands out from the other matches. The
  grid scrolls to each match, opening its group if it is folded, and makes
  it the active cell.

![The open tasks in the grid with Find open: "intro" typed in the find box, "2 of 8" beside it, and every Intro call cell marked, the second one more strongly](../assets/screens/grid-find.png)
    - Find looks at what each cell shows, in the fields on screen: a price of
      $5,100.00 is found by "5,100", "5100" or "$5,100", a date by "Feb 8" or
      "2027-02-08", a time on the workspace's clock, choices, people, files
      and linked rows by name, and lookups, rollups and formulas by their
      value. Hidden fields and checkboxes are not searched, and capitals and
      accents do not matter.
    - Up to 1,000 matches are counted; past that the box says "1,000+".
    - While Find is open you can edit as usual; the matches follow the
      changes. To narrow the rows to the ones you want, use **Filter**.
    - Press ++escape++ or **Close** to close it. The active cell stays on the
      last match, and ++ctrl+f++ opens Find again with the same words.

## Live changes

When someone else changes a cell you are looking at, it updates in place.
When rows are added, removed or reordered by others, the footer says "Rows
have changed." Press **Refresh** to see them in place. The footer also
counts the rows in the view.
