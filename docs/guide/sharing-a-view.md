# Sharing a view

A view can have its own **public link**: anyone holding it can read that
view, signed out, without an account. Use it to show a client the open jobs
on a board, or a calendar of visits, without showing them the rest of the
table.

## Make the link

1. Open the view. Under **View options**, press **Share this view…**. The
   table's **Share** screen opens at **Public links**, on that view's line.
2. Open **What a visitor sees** to check, before you make the link, the
   fields it shows, the fields it leaves out and why, and which rows its
   filter keeps.
3. Press **Create a public link**, and copy the link shown. It is shown
   **once**: to get it again, make a new one.

![The Share screen of Deals at Public links: the Pipeline board's line, marked Public, with Switch off and Make a new link, and What a visitor sees open: its fields, Owner left out as it shows member names, every row, in columns by Stage](../assets/screens/share-view-links.png)

Editors and owners of the table can make and switch off its view links. Each
view has at most one link, beside the table's own link (which
[shares the whole table](../members/sharing.md#public-links)).

## What a visitor sees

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

## What a visitor never sees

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

## When the view or its table changes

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

## Stop the link

To stop the link, press **Switch off** on the view's line under **Public
links**. Deleting the view stops it for good; moving the table to the trash stops it until the table is restored.
A link whose view can no longer be shown (it came to group by a person
field, say) opens nothing until the view can be shown again.
