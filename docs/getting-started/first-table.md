# Your first table

This page builds a small table from nothing: a list of jobs, each with a
status, a due date and a price. It shows the parts of datum you will use most.
Use your own list instead if you have one in mind; the steps are the same.

You need to be an editor or owner, on a computer rather than a phone. Nothing
here touches your other pages, and you can
[throw the table away](#keep-it-or-throw-it-away) at the end.

## 1. Add the table

1. Press **Add a table** at the bottom of the sidebar. An empty table opens,
   with one field, **Name**.
2. Click **Untitled** at the top and type `Jobs`. **Saved** shows beside the
   title, and the sidebar lists the new name.

## 2. Add the fields

A **field** is a column: one kind of fact about every job.

1. Press the **+** at the end of the field headers. **Add a field** opens.
2. In **Name**, type `Status`. In the list under it, choose **Single select**.
3. In **Choices, one per line**, type three lines: `To do`, `Booked`, `Done`.
4. Press **Add field**. The **Status** column appears.

Add two more the same way:

- `Due date`, of type **Date**.
- `Price`, of type **Currency**. It starts with `$` and two decimal places;
  change them there if you need to.

## 3. Type in some jobs

Each job is a **row**.

1. Press **Add a row**, under the grid. The **Name** cell is ready to type in.
2. Type `Fence repair` and press ++tab++ to go to **Status**.
3. Type `To do`. The list narrows to that choice. Press ++enter++ to choose
   it, then ++tab++ to go on. (++tab++ alone leaves the status empty.)
4. In **Due date**, type a date, or double-click the cell and pick one from the
   calendar at its right edge. Press ++tab++.
5. In **Price**, type `450` and press ++enter++. It shows as **$450.00**.

Add two more jobs: `Deck stain`, Booked, `1200`; and `Gate hinge`, Done, `85`.
Each value is saved when you leave its cell; there is no Save button.

The line under the rows adds up as you go: **Count 3** and **Sum $1,735.00**.

![The Jobs table with three rows, each with a status, a due date and a price, and a line under them with the count and the sum](../assets/screens/first-table.png)

If you make a mistake, press ++ctrl+z++ (++cmd+z++ on a Mac) to undo it.

## 4. Make a list of the open jobs

A **view** is another way of looking at the same rows. This one leaves out the
jobs that are done.

1. Press **+ Add view**, then **Add a view**. A new tab opens, called
   **Grid 2**.
2. Press **Filter**, then **Add a filter**.
3. Choose **Status**, **is not** and **Done**. **Gate hinge** leaves the list,
   and the sum is now **$1,650.00**.
4. Press ++escape++ to close the panel. Beside the toolbar it says **Filter: 1 ·
   Only for you**: so far, only you see the filter.
5. Press **Save for everyone** to make it part of the view.
6. Press **View options**, type `Still to do` over the name, and press
   **Rename**.

**Gate hinge** is not gone. Click the **All rows** tab and it is there.

## 5. See the jobs as a board

1. Press **+ Add view**, then **Add a board**.
2. Under **Columns by**, **Status** is chosen. Press **Add the board**.
3. Drag the **Fence repair** card from **To do** to **Booked**. Under the board
   it says "Fence repair is moved to Booked."

![The same jobs as a board: a column for each status, with Deck stain and Fence repair under Booked and Gate hinge under Done](../assets/screens/first-table-board.png)

Click **All rows** again: the job's **Status** is now **Booked** there too. A
card and a row are the same thing, so a change in one view shows in all of them.

## Keep it or throw it away

To remove the table, open its **⋯** menu at the top right and choose
**Move to trash**. datum says "Jobs is in the trash." and offers **Undo**. You can also
[bring it back](../guide/trash.md) later.

## What to do next

- Bring in a list you already have: [import a CSV or Excel file](../guide/import-export.md).
- Join two tables, such as jobs and customers:
  [links between tables](../guide/tables-and-fields.md#links-between-tables).
- Let customers send you requests: [make a form](../guide/forms.md).
- Bring in your team: [invite members](../members/index.md#inviting-someone).
