# Trash

Deleting a page, table or row does not destroy it. It goes to the **trash**
with everything under it, and stays there for **30 days**. Then datum
deletes it for good, with its files.

## Opening the trash

Press **Trash** at the bottom of the sidebar. It lists what was deleted, with
when and from where ("Deleted 2026-11-29 14:02 from Projects").

You see the things you could edit before they were deleted. Viewers have no
trash: they cannot delete anything.

## Restoring

Press **Restore** beside it. The page goes back where it was, with
everything that was under it. If the page it was in is gone or in the trash
itself, it comes back at the top level of the sidebar, still restricted to
the same members if it was.

A restored row comes back into its table with its values.

## Deleting for good

- **Delete for good**, beside one page, deletes it and everything under it
  now. datum asks first. For a table, it also names the link fields in
  other tables that point at it: they are deleted too, and anything reading
  them shows an error.
- **Empty the trash** deletes everything in it for good. Only an owner has
  this button. An editor's button says **Empty what you can**: it deletes
  what they could delete one by one, the pages listed for them with
  everything under them. A page holding a restricted page they cannot edit
  stays, for an owner.

Neither can be undone.

## Things to know

- A table and its rows go together: deleting a table takes its rows with it,
  and restoring it brings them back.
- A row you delete on its own is listed by itself.
- Something in the trash is hidden everywhere else: in the sidebar, in
  search, in views, and through the API.
- You can move a page to the trash only if you may edit every page under
  it. A restricted page under it that you cannot edit stops it.
- Deleting a **field** or a **view** does not use the trash. A field's values
  are gone once deleted; a view is only a way of showing rows, and deleting
  it deletes no rows.
