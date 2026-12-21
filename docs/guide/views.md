# Views

A **view** is a saved way of showing one table. A table can have many: an
"Open tasks" grid that hides finished work, a board of deals by stage, a
calendar of due dates, and a form for new leads. Every view shows the same rows;
changing a row in one view changes it everywhere.

A table's views are the tabs above its rows. Each view has its own address,
so you can bookmark it or send it to a colleague.

Views are shared: a view's filters, sorts and hidden fields are the same for
everyone who opens it. Editors and owners change them; viewers see a line
saying what the view does ("This view: 1 filter · sorted by Due.").

## Layouts

| Layout | Shows rows as | Good for |
|---|---|---|
| **Grid** | Lines in a spreadsheet | Typing, copying and pasting, checking many rows ([Working in the grid](grid.md)) |
| **Board** | Cards in columns, one column per choice of a single select field | Moving work through stages by dragging cards |
| **Calendar** | Entries on the days of a month or a week, by a date field | Scheduling and rescheduling by dragging |
| **Form** | A form that adds one row | Collecting requests from members or the public ([Forms](forms.md)) |

## Adding and arranging views

Editors and owners have **+ Add view** after the tabs and **View options** on
the right (on a larger screen):

- Under **+ Add view**:
    - **Add a view**: a new grid, called "All rows" at first.
    - **Add a form**: see [Forms](forms.md).
    - **Add a board**: choose the single select field whose choices become the
      columns (**Columns by**), then **Add the board**. If the table has no
      single select field, give a name and choices for a new one instead.
    - **Add a calendar**: choose the date field rows sit on (**Rows on the day
      in**), and optionally an end date field (**Until the day in**), then
      **Add the calendar**. The table needs a date field first.
- **View options**, for the view you are on: rename it (**Rename**),
  **Duplicate** it, **Move left**, **Move right**, or **Delete** it. A
  table always keeps at least one view. Deleting a view deletes no rows.

A view name can be up to 100 characters.

## Filter, sort, group and hide

The toolbar above the rows changes the view you are on. Each change saves
at once ("Saved.").

### Fields

**Fields** (in a grid) lists the table's fields with a tick for each: untick
one to hide it in this view. The primary field always shows. The button
says how many are hidden ("Fields: 2 hidden"). You can also choose **Hide**
in a field's header menu.

### Filter

**Filter** → **Add a filter**, then choose a field, how to compare, and a
value. A view can have up to 20 filters. **Remove** takes one away.

With two filters or more, **Match** chooses how they join:

- **all of these filters** (the first choice): a row shows only if it
  matches every filter. Each line after the first starts with "and".
- **any of these filters**: a row shows if it matches at least one. Each
  line after the first starts with "or".

A view saved through the API can mix the two (some filters that must all
match, and a group of which any may). The panel says so and offers
**Clear the filters** to start again; it cannot change them one by one.

Three kinds of value move with who is looking or with the calendar:

- **Me** — a person field's value can be **Me (whoever is looking)**. The
  view then shows each member their own rows: one shared "My open jobs"
  view is a different list for each member. An agent's "me" is the person
  it works for, so your assistant reading "My open jobs" sees your jobs.
  Through a public link, where nobody is signed in, "is me" matches no row
  and "is not me" matches every row.
- **Relative dates** — a date, created time or updated time field (or a
  formula giving a date) **is** Today, Yesterday, Tomorrow, This week, In
  the past 7 days (today and the six days before), In the next 7 days
  (today and the six days after), This month, or Before today (overdue).
  They are worked out on the workspace's clock each time the view is read,
  and a week starts on the day set for calendars. A date with a time counts
  as the day it falls on in the workspace's time zone.
- **Linked rows** — a link field **has any of** or **has none of** the rows
  you pick: type part of a title in **Find a row**, then choose rows in the
  list (Ctrl or Cmd adds more). Only someone who can see the linked table
  can filter by its rows; for anyone else the field is not offered, and a
  saved filter on it is not shown to them.

What you can compare depends on the field:

| Field type | Comparisons |
|---|---|
| Text, long text, URL, email, phone | contains, does not contain, is, is not, is empty, is not empty |
| Number, currency, percent | =, ≠, <, ≤, >, ≥, is empty, is not empty |
| Date | =, ≠, <, ≤, >, ≥, is (a relative date), is empty, is not empty |
| Created time, updated time | <, ≤, >, ≥, is (a relative date) |
| Autonumber | =, ≠, <, ≤, >, ≥ |
| Checkbox | is |
| Single select | is, is not, is any of, is none of, is empty, is not empty |
| Multi select | has any of, has all of, has none of, is empty, is not empty |
| Person | is, is not, is any of (each can be Me), is empty, is not empty |
| Link | has any of, has none of, is empty, is not empty |
| Attachment | is empty, is not empty |
| Formula, lookup, rollup | as the type of value it gives, plus **is an error** |

### Sort

**Sort** → **Add a sort**, then a field and a direction. Add up to 5: rows
are sorted by the first, then the next, and so on. With no sort, rows keep
the table's own order, which you set by dragging rows.

### Group

**Group** (in a grid) groups rows under a heading for each value of one
field, with a count. Click a heading, or press ++enter++ on it, to fold or
unfold its group.

![The customers of the sample workspace in a grid grouped by industry, each group headed by its industry and a count](../assets/screens/customers-by-industry.png)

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

## Export a view

**Export this view to CSV**, below any grid, board or calendar, downloads
the rows of that view, with its filters and sorts and only the fields it
shows. See [Import and export](import-export.md#exporting-a-view-to-csv).

!!! note "Not yet"
    - Timeline and gallery layouts are not available.
    - Views are shared by everyone. There are no personal views yet:
      duplicate a view and name it for yourself instead.
