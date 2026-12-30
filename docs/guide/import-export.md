# Import and export

## Importing a spreadsheet

### Create a new table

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
      **Dates are written**: month first or day first. datum does not ask
      when the dates read only one way, such as 2026-03-04 or 25/03/2026.
4. Your choices save as you make them (**Save choices** saves them too, and
   the preview is drawn again). Then press **Create the table and import**,
   followed by the number of rows, such as **Create the table and import 40
   rows**.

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

### Add rows to an existing table

1. Open a table you can edit. Choose **⋯** (Page actions) → **Import rows**.
2. Choose a CSV, TSV or Excel (.xlsx) file and press **Preview**. The same
   limits apply, including any lower upload limit set for your workspace.
3. Check **Header row** first. Changing it matches the columns again.
   Headers match field names regardless of capitalization. Unmatched columns
   start on **Skip this column**. Choose a field for each column you want
   to keep. Each field can receive only one column.
4. If a select column has values that are not choices yet, the preview lists
   them under **Values that are not choices yet**. **Add these choices** is
   ticked: the import adds them to the field. Untick it to leave those
   values blank and list them in the report.
5. If a date column's dates read either way (03/04/2026), choose how
   **Dates are written**. Then press **Import** and the number of rows,
   such as **Import 40 rows**.

Each file row adds a new row, even if its title already exists. The import
keeps the table's fields. Add any missing fields before importing. Separate
multiple choices with commas. You can map a person by name or email. Links,
attachments, calculated fields and fields set by datum are unavailable.

Check the report for values left blank.
If you cancel or the import stops, rows already added stay in the table.
Check how many were added before retrying to avoid duplicates.

!!! note "Not yet"
    - Importers for Airtable bases and Notion exports are not available.

## Exporting a view to CSV

Under any grid, board or calendar view, **Export this view to CSV**
downloads that view's rows: the rows its filters keep, in its order, with
the fields it shows. From a grid it is the view as you have it: your own
filters, sorts, grouping and fields, if you have changed them for yourself
(see [Only for you until saved](views.md#only-for-you-until-saved)). From a
board or calendar it is the view with your own filters and sorts, if you
have changed them for yourself. Anyone who may see the table can export a
view of it, viewers too.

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

The HTML and Markdown files hold each page's text as it is stored. A page from an
older version may link to a picture on another site: datum shows a sentence in
its place, but the exported file keeps the link, so a browser that opens the
file may load that picture.

The export is made in the background. datum shows a one-time download link
once: it opens the file when it is ready, works once, and expires after 24
hours. **Your recent exports** lists each one's state (Waiting to start,
Being made, Ready to download, Downloaded, Expired).

An export is a way out of datum, **not a backup**: it cannot be loaded back.
To be able to restore, use [backup and restore](../getting-started/backup.md):
owners download a backup on the same **Export** screen.
