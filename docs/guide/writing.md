# Writing in a page

Every page has a **body**: rich text for notes, instructions, meeting
minutes or anything else. Tables and rows have a body too: a table's is
under **Notes**, below its fields, and a row's is on the row's own page.

## The editor

A page with something in it opens to read. Press **Edit** above the text to
change it, and **Done** when you are finished; an empty page opens ready to
write in. Viewers only read. The body saves by itself as you type, and the status line
says how it went.

The toolbar above the text has:

- **headings**, **bold** and *italic*;
- bulleted and numbered **lists**;
- **links**: select some text and add a link;
- quotes and code;
- **images and files**: use the toolbar's file button, drag a file in, or
  paste an image. A file may be up to 25 MB, unless your install sets
  another limit.

Type `@` and part of a name to **mention** a member who can see the page;
they get a notification.

A page's body can be up to 2 MB of text. Past that, datum says "The page is
too long to save: over 2 MB. Split it into more pages."

!!! note "Not yet"
    - **Checklists** in a page body are not available yet. Use a
      **checkbox** field in a table instead.
    - No blocks you can drag around, columns or toggles: the body is one
      flowing text.

## If someone else edits at the same time

Two people should not write in the same body at the same time. If someone
else saves the page while you are writing, datum stops saving and says
"Someone else changed this page while you were writing. Your text is still
here and is not saved." Choose:

- **Load their version**, which drops what you typed since; or
- **Keep mine**, which saves your text over theirs. Their version is not
  kept in the body, so copy anything of theirs you want first.

## Pictures and files

Files you put in a body are stored by datum, on the computer it runs on. A
file can be seen only by people who may see the page it is in; anyone with
a public link to the page sees it too.

Images show a preview when the install has libvips (the Docker image does).

## Showing a table inside a page

You can place a **view** of any table you may see inside a page's body, so a
project page can show its own tasks.

1. Click in the body where the view should go.
2. Press **Insert a view**, under the editor.
3. Find the table (type part of its name and press **Find** if there are
   many), then click one of its views.

The view appears in the body. When the page is shown it is drawn live, from
the table as it is now:

- A **grid** view shows its rows, with the view's filters and sorts. You can
  edit cells in it if you may edit the table.
- A **form** view shows the form, ready to fill in.
- A **board** or **calendar** view shows a button, **Open** and its name,
  that takes you to it.

While you edit the page each view is a card; press **Done** to see it live.

Each reader sees the view as their own access allows. Someone who may not
see the table sees "A table you cannot see" in its place. If the view or its
table is deleted, the body says "This view is no longer available."

You can only insert a view of a table you may see.
