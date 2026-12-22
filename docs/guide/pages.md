# Pages and the sidebar

A **page** is a titled place for writing. Pages sit in a tree in the
sidebar, and a page can hold other pages inside it. A **table** is a page
too, so tables sit in the same tree, inside pages or at the top level.

![The Welcome page of the sample workspace: plain words on what is in it, and what to try first](../assets/screens/welcome.png)

## The sidebar

The sidebar lists the pages you may see. Click the arrow before a page to
open or close the pages inside it; datum remembers which ones you left open,
in this browser.

With the keyboard: click a page in the tree, then use ++up++ and ++down++
to move, ++right++ to open a page's branch (or go to its first page),
++left++ to close it (or go to the page above), ++home++ and ++end++ to jump,
and ++enter++ to open the page.

A branch shows its first 200 pages at once.

### Shared with you

If someone shares a page with you that sits inside a page you cannot see,
the tree cannot reach it. It is listed under **Shared with you**, below the
tree. See [Restricted pages and sharing](../members/sharing.md).

## Adding a page

You need to be an editor or owner.

- **At the top level:** press the **+** beside **Pages** at the top of the
  sidebar.
- **Inside a page:** hover a page in the sidebar and press its **+**, or open
  the page and choose **+ Add** → **Add a page inside**.

The new page opens with the title "Untitled". Type a title; it saves by
itself. A title can be up to 255 characters.

To add a table instead, see [Tables and fields](tables-and-fields.md#adding-a-table).

## Renaming a page

Click the title at the top of the page and type. It saves as you type.

## Moving and reordering pages

**By dragging**, in the sidebar: drag a page onto another page to put it
inside, or onto the top or bottom edge of a page to put it before or after.

**With the Move dialog:** open the page, open the **⋯** menu (top right), and
press **Move to…**.

- **Move up** and **Move down** change its place among the pages beside it.
- Under **Move into another page**, click through the places (starting at
  **Top level**) to find where it should go, then press **Move here, last**
  or **Move here, first**.

You can move a page into a page, never into a table. Tables can be inside
pages, but nothing but rows goes inside a table. Rows move only within
their own table, in the grid.

Pages nest at most 30 deep.

!!! note "Moving can change who sees a page"
    A page follows the sharing of the nearest restricted page above it. If a
    move puts it under a different one, or out from under one, the dialog
    says so first ("Moving here changes who can see it") and asks you to
    confirm. See [Restricted pages and sharing](../members/sharing.md).

To move a page you need to be able to edit it and the place you move it to.

## Deleting a page

Open the page, open the **⋯** menu (top right), and press **Move to trash**.
The page goes to the
[trash](trash.md) with everything inside it, and can be restored for 30
days.

You can move a page to the trash only if you may edit every page inside
it. If a page inside is restricted away from you, datum refuses.

## What you see on a page

- **The breadcrumb** at the top: the pages above this one that you may see.
- **The actions** (editors and owners): **+ Add** (**Add a page inside**,
  **Add a table inside**, **Import a file inside**), **Share** (or
  **Share · restricted**), and **⋯** (**Move to…**, **Move to trash**). A
  table has **Rules** in place of **+ Add**, and its **⋯** also has
  **Import rows** and **Duplicate table…** (see
  [Tables and fields](tables-and-fields.md#adding-a-table)).
- **The title** and **the body**: see [Writing in a page](writing.md).
- **Activity**: comments and the change log. See
  [Comments, mentions and notifications](comments.md).

A viewer sees the page without the buttons, and cannot edit the title or
body. An empty page says "This page is empty."

## A page that is not there

If you open a link to a page that has been deleted, or that you
may no longer see, datum stays open and says "This page isn't here, or you
no longer have access to it.", with **Go to Home**. It says the same in
both cases, so nobody can tell that a private page exists. A page in the
[trash](trash.md) can still be restored from there.
