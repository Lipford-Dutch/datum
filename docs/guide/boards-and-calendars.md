# Boards and calendars

A board and a calendar show the same rows as the grid, laid out another way. A
row you move on one changes everywhere. To make one, see
[Adding and arranging views](views.md#adding-and-arranging-views); to choose
which rows it shows, see [Filter](views.md#filter).

## Board

A board has a column for each choice of its single select field, in the
field's order, and a **No value** column for rows with no choice. Each card
shows the row's title and up to 6 more fields.

![The deals of the sample workspace as a board, one column per stage from Lead to Lost, each card showing the customer, value, expected close date and owner](../assets/screens/deals-board.png)

- **Drag a card** to another column to change the row's choice. Dragging
  within a column changes the order, when the view has no sort.
- Each column has **Add a row** at its foot, which adds a row with that
  column's choice.
- The **…** on a card opens its menu: **Open row**, **Open as a page**,
  **Move to** another column, **Move up**, **Move down**.
- The **…** on a column heading: **Rename column** (double-click the heading
  too), **Move left**, **Move right** (or drag the column heading), **Collapse**
  or **Hide** it. A collapsed column has an **Expand** button.
- Editors and owners also have **Add a column** at the end of the board to add
  a new choice to the grouping single-select field inline; a name the field
  already has, in any capitals, is not added twice. Renaming or reordering a
  column updates the select field without breaking existing row values, and
  a rename also updates the formulas that name the column. Viewers and public
  links never see column editing controls. On a phone, **Next** steps on
  from the last column to **Add a column**.

On the keyboard: focus a card, then use the arrow keys to move between
cards and columns, ++home++ and ++end++ within a column, ++enter++ to open
the card, and ++shift+f10++ for its menu.

The board's toolbar has **Columns by** (which field), **Columns** (which
are hidden), **Card fields** (which fields show on cards), **Filter** and
**Sort**.

## Calendar

A calendar places each row on the day in its date field. With an end date
field, a row spans from its date to its end date.

![The tasks of the sample workspace on a month calendar, each on its due day with its assignee](../assets/screens/tasks-calendar.png)

- **Previous**, **Today** and **Next** move through time; **Month** and
  **Week** change how much shows. Weeks start on the workspace's first day
  (an owner sets it: see [Settings](../reference/settings.md#in-the-app)).
- **Drag an entry** to another day to change its date. Its end date moves
  by as many days, and its time of day stays.
- **Drag the end** of a spanning entry to change its end date.
- Rows with no date are listed under **No date** (beside the calendar when
  there are undated rows, or tucked below when every row has a date). Drag
  one onto a day, or press **Set a date**.
- Click an empty day (or press ++enter++ on it) for **Add a row on this
  day**. On a busy day, click "+3 more" to list all its rows; each has a
  **Move** control to pick a new date.

On the keyboard, the arrow keys move between days and ++enter++ opens a
day.

The calendar's toolbar has **Dates** (the date field and **Until**, the end
date field), **Card fields**, **Filter** and **Sort**.
