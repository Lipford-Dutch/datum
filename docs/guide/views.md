# Views

A **view** is a saved way of showing one table. A table can have many: an
"Open tasks" grid that hides finished work, a board of deals by stage, a
calendar of due dates, and a form for new leads. Every view shows the same rows;
changing a row in one view changes it everywhere.

A table's views are the tabs above its rows. Each view has its own address,
so you can bookmark it or send it to a colleague.

Views are shared: a view's filters, sorts and hidden fields are the same for
everyone who opens it. What you change while you look is yours alone until
an editor or owner saves it for everyone (see
[Only for you until saved](#only-for-you-until-saved)).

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
  **Duplicate** it, **Move left**, **Move right**, or **Delete** it, or
  **Share this view…** (see [Share a view publicly](#share-a-view-publicly)).
  A table always keeps at least one view. Deleting a view deletes no rows.

A view name can be up to 100 characters.

## Filter, sort, group and hide

The toolbar above the rows changes the view you are on, for you alone at
first: see [Only for you until saved](#only-for-you-until-saved).

### Only for you until saved

Everything you change about how a grid shows its rows changes only your own
grid: **Filter**, **Sort**, **Group**, **Row height**, **Fields** (which
fields show, and their order), field widths, frozen fields and summaries.
Nobody else sees the change, and the view is not saved.

While you have changes of your own, a bar above the rows names them and ends
in "Only for you", such as "Filter: 2 · Row height: Tall · Only for you". In
the **Filter** and **Sort** panels, each filter or sort that is yours alone
is marked "Only for you", and a line says how many of the view's own you
have taken away. When your filter leaves no rows, the empty grid offers
**Reset**.

- **Save for everyone** (editors and owners) saves all of your changes to
  the view at once, for everyone who opens it. A filter or sort someone else
  saved in the meantime stays.
- **Reset** drops all of your changes and shows the view as it is saved.

Your changes last while the browser tab stays open, through reloads; a new
tab starts from the saved view. If the table changes so that one of your
changes no longer fits (its field was deleted, or its type changed), your
changes are reset and a message says so. Viewers change a view this way too;
they have no **Save for everyone**. In a grid, rows, totals, Find, a
selection, the row panel's **Previous** and **Next**, and **Export this view
to CSV** all follow the view as you have it. The API and agents always read
and change the saved view.

Boards and calendars keep filters and sorts for you alone the same way; their
other settings (columns, card fields, dates) save for everyone at once. Their
**Export this view to CSV** follows your own filters and sorts too.

### Fields

**Fields** (in a grid) lists the table's fields with a tick for each: untick
one to hide it in this view. The primary field always shows. The button
says how many are hidden ("Fields: 2 hidden"). You can also choose **Hide**
in a field's header menu. Drag a field's header to change the order.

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

## Share a view publicly

A view can have its own **public link**: anyone holding it can read that
view, signed out, without an account. Use it to show a client the open jobs
on a board, or a calendar of visits, without showing them the rest of the
table.

1. Open the view. Under **View options**, press **Share this view…**. The
   table's **Share** screen opens at **Public links**, on that view's line.
2. Open **What a visitor sees** to check, before you make the link, the
   fields it shows, the fields it leaves out and why, and which rows its
   filter keeps.
3. Press **Create a public link**, and copy the link shown. It is shown
   **once**: to get it again, make a new one.

![The Share screen of Deals at Public links: the Pipeline board's line, marked Public, with Switch off and Make a new link, and What a visitor sees open: its fields, Owner left out as it shows member names, every row, in columns by Stage](../assets/screens/share-view-links.png)

Editors and owners of the table can make and switch off its view links. Each
view has at most one link, beside the table's own link (which shares the
whole table).

Through a view's link, a visitor sees the view **as it is saved**, read
only, in its layout:

- a grid's fields in its order and its rows in its order, 50 at a time,
  under its group headings when it is grouped;
- a board's columns (not the hidden ones), with the fields shown on its
  cards; a long column shows its first 50 cards and says how many more
  there are; on a phone, one column at a time;
- a calendar a month at a time, with **Previous month** and **Next month**,
  and the rows with no date beside it; on a phone, a list of the days with
  rows;
- a row, opened from any of them: its title and the view's fields, nothing
  more.

![The Pipeline board as a visitor sees it through its public link: the stage columns with their cards, each card's customer, value and expected close, and no owner; the header says "A view shared by public link · read only"](../assets/screens/public-view.png)

Select choices keep their colours, dates and numbers read as in the grid,
and files can be downloaded. A link field shows the names of the rows it
links to, and lookups, rollups and formulas show their values, as long as
you, the member who made the link, can still see the tables they come from.

What a visitor never sees:

- any field the view hides, or any row its filter leaves out. One
  exception: a grid grouped by a field shows that field's values as its
  group headings, even when the view hides the field. The Share screen
  lists it among the fields a visitor sees;
- the table's notes, its other views, comments or the change log;
- member names: person fields, and anything worked out from one, are left
  out. A view that groups, sorts or places rows by a person field cannot be
  shared, and the Share screen says why. Filtering by a person is fine;
- a field that comes from a table you cannot see. If you later lose access
  to that table, or your account is deactivated, the field disappears from
  the link;
- the linked rows themselves: their names show, but they cannot be opened.
  A link to rows of the same table shows only the rows the view itself
  shows. A lookup, rollup or formula that reads other rows of the same
  table is left out, since it could show rows the view leaves out.

Your own private filters and sorts never change what the link shows; only
the saved view counts. Changing the saved view's fields or filter does: a
view with a public link wears a **Public** mark on its tab, and the view
says so above its rows.

A view's link never shows more because of a change made somewhere else:

- **A new field stays hidden.** A field added to the table (by hand, by an
  import, or as the other side of a new link field) is hidden in every grid
  view that has a public link. The change says so ("Margin is hidden in Open
  jobs, which has a public link."). Show it in the view when you mean to
  share it.
- **The link shows the view as it was shared.** When you make the link,
  and each time a member saves the view, datum notes what the view's rows
  are chosen and placed by. That covers its filter, sorts, grouping, a
  board's hidden columns and a calendar's dates; how each field it filters,
  groups or places rows by is worked out, including the names of choices a
  formula there reads; and the workspace's first day of the week and time
  zone, when a relative date such as "this week" decides its rows. It also
  notes how each formula, lookup or link field the view shows is worked
  out. If any of that changes some other way, the link stops working.
  Examples are retyping or deleting such a field, editing a formula or
  lookup, renaming a choice a filtered formula reads, removing a choice it
  filters by, a linked table being deleted, or an owner moving the week's
  first day. The change says so at once ("The public link on Open jobs is
  switched off: its filter on Status no longer applies. Make a new link
  when the view is right."), and the view says the same above its rows.
  Renaming a field; renaming, recolouring, adding or reordering choices
  the view filters by directly; a formula's decimal places; what a sort
  reads; and editing rows change nothing here.
- **Switch it back on.** A link datum switched off can be switched back on
  at the same address, so nobody needs a new one. On the **Share** screen,
  the view's line shows what a visitor would see now and offers **Switch it
  back on** beside **Make a new link** (the note above the view's rows leads
  there). The view must be one that can be shared. A link a member switched
  off stays off, and so does one replaced by a newer link, even after the
  newer one is switched off. **Dismiss** on
  the note forgets the old link.
- **Saving for everyone asks first.** On a view with a public link, **Save
  for everyone**, or a board's or calendar's change that anyone with the
  link would see (hiding a column, say), says that anyone with the link will
  see the change, and saves only when you confirm. An agent has to confirm
  too (see the [API reference](../API.md#patch-apiv1viewsid)).
- **And the fields it was shared with.** The link shows only the fields the
  view showed when the link was made or a member last saved the view; a
  field that comes to be shown some other way stays off the link until a
  member saves the view.
- **A view that can no longer be shared switches its link off.** If someone
  changes a shared view so it could not be shared now (it sorts by a person
  field, say), saving it switches the link off and says why, in the same way.
- **Some views cannot be shared at all.** A view can't be shared if it is
  grouped, sorted, filtered or placed on the calendar by a field that reads
  other rows of the same table (a link to the table itself, or a lookup,
  rollup or formula through one). Those values could carry rows the view
  leaves out. The Share screen says which field.

To stop the link, press **Switch off** on the view's line under **Public
links**. Deleting the view stops it for good; moving the table to the trash stops it until the table is restored.
A link whose view can no longer be shown (it came to group by a person
field, say) opens nothing until the view can be shown again.

## Export a view

**Export this view to CSV**, below any grid, board or calendar, downloads
the rows of that view, with its filters and sorts and only the fields it
shows. It exports the view as you have it, with your own changes: in a
grid any of them, on a board or calendar your filters and sorts. See
[Import and export](import-export.md#exporting-a-view-to-csv).

!!! note "Not yet"
    - Timeline and gallery layouts are not available.
    - There are no personal views yet: your own changes last only while the
      tab is open. To keep a view of your own, duplicate a view and name it
      for yourself.
