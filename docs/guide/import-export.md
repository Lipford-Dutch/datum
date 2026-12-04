# Import and export

## Importing a spreadsheet

Bring a CSV, TSV or Excel (.xlsx) file in as a **new table**. You see the
first rows and the field types datum guesses before anything is made.

You need to be an editor or owner. A file can be up to 10 MB and 10,000
rows.

1. Press **Import a file** in the sidebar (for a table at the top level), or
   **+ Add** → **Import a file inside** on a page (for a table inside it).
2. Choose the **File** and press **Preview**.
3. Check the preview:
    - **Name of the new table**;
    - **Header row**: which of the first 5 rows holds the field names, or
      "No header row" to name them Field 1, Field 2…;
    - **Primary field (each row's title)**: always text;
    - for each column: its **Field name**, its **Type** (datum's guess,
      which you can change; it says when you have changed it), and **Skip
      this column** to leave it out;
    - for a date column whose dates read either way (03/04/2026), choose how
      **Dates are written**: year first, month first, or day first.
4. Press **Save choices** if you changed anything, then **Create the table
   and import** (with the number of rows).

datum can guess these types: text, long text, number, currency, percent,
date, checkbox, single select, email, URL and phone. Change a field to any
other type after the import.

The import runs in the background. You can leave the page: the table shows
how far it has got. **Cancel the import** stops it and removes the table it
made.

**Bad rows do not stop the import.** Every value that fits its field is
imported. Values that do not fit are left blank, and when the import is done
**Download the report** gives a CSV of each refused value, by line and
field, with the reason.

Only the first sheet of an Excel workbook is read, and only its values:
formulas, macros and links in it are not.

!!! note "Not yet"
    - Importing into an **existing** table is not available: an import always
      makes a new table. To add rows to a table you have, copy them from
      your spreadsheet and [paste them into the grid](grid.md#copy-and-paste)
      (500 rows at a time).
    - Importers for Airtable bases and Notion exports are not available.

## Exporting a view to CSV

Under any grid, board or calendar view, **Export this view to CSV**
downloads that view's rows: its filters and sorts, and the fields it shows.
Anyone who may see the table can export a view of it, viewers too.

Values that start with `=`, `+`, `-`, `@` or a tab get a `'` in front, so a
spreadsheet does not run them as formulas.

## Exporting the whole workspace

Owners can take everything out of datum as plain files, to read elsewhere or
keep. Open the **Account menu** (top right), press **Export**, then **Export
the workspace**. The zip holds:

- every page as HTML and Markdown, with its files;
- every table as CSV, with a JSON file of its fields, views, links and
  formulas;
- a manifest of the tree and the members (names and roles only).

The export is made in the background. datum shows a one-time download link
once: it opens the file when it is ready, works once, and expires after 24
hours. **Your recent exports** lists each one's state (Waiting to start,
Being made, Ready to download, Downloaded, Expired).

An export is a way out of datum, **not a backup**: it cannot be loaded back.
To be able to restore, use [backup and restore](../getting-started/backup.md):
owners download a backup on the same **Export** screen.
