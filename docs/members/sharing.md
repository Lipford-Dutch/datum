# Restricted pages and sharing

By default every page is **open**: every member sees it, and does with it
what their role allows. Two kinds of **share** change that:

- **Restricting** a page to named members, so only they (and owners) see it.
- A **public link**, so anyone holding the link can read the page without an
  account.

Both are set on the page's **Share** screen. Press **Share** among the
page's buttons. On a page that is restricted, the button says **Share ·
restricted**. You need to be able to edit the page: editors and owners.

## How restriction works

- A restricted page has **its own list** of members. Only the members on the
  list, and **owners**, see it.
- **Everything under it follows.** Pages and tables inside a restricted page
  use its list, unless one of them has a list of its own. The nearest
  restricted page above a page decides who sees it.
- **Rows follow their table.** A row cannot be shared on its own; its Share
  screen says "A row follows the sharing of its table."
- **Owners always get in.** An owner sees every page, restricted or not.
- **Each member on a list has a level: view or edit.** A level never goes
  past the member's role: a viewer given **Edit** can still only view.
- A page restricted away from you is simply not there for you: not in the
  sidebar, not in search, not in links, lookups or the API. Opening its
  address answers "not found", so nobody can tell that it exists.

## Restricting a page

1. Open the page and press **Share**.
2. Under **Who can see it**, the screen says where the page stands:
    - "Open: every member sees this page and what is under it, as their role
      allows." Press **Restrict to named members**.
    - "Restricted by *Projects*: only the members on its list, and owners,
      see this page." It follows a page above. Press **Give this page its
      own list** to give it a list of its own. The new list starts as a copy
      of that one.
3. The page now has its own list. If you are not an owner, you are put on it
   with **Edit**, so you never lock yourself out.

A link field added on a restricted table does not give that table's name to
the [partner field](../guide/tables-and-fields.md#links-between-tables) on a
table more members can see: the partner is called "Linked rows".
A table restricted **after** its link was made leaves the partner field's
name as it is, so rename that field on the other table if the name should not
show there. A public link on the other table shows that table's field names to
its visitors, so check the partner field's name before you share a table by
public link.

## Changing who is on the list

Below, the screen lists the members on the list, each with their level and
role.

- **Add a member**: choose a member and a level (**View** or **Edit**), then
  press **Add**. Owners are not offered: they always get in.
- **Change level**: choose View or Edit beside a member.
- **Remove**: takes them off the list.

You cannot change your own place on a list ("You cannot change your own
access. Another member who can edit this page can."). Owners can.

A deactivated member stays on the list, marked "Deactivated: no access now",
so you can see and remove them; they would get the same access back if
reactivated. A member [removed](index.md#removing-a-member) for good leaves
every list at once.

To open the page to everyone again, press **Remove its own list**. The page
is then open, or follows a restricted page above it.

## Moving a restricted page

A page follows the sharing of where it sits, so moving it can change who
sees it. The **Move** dialog says so before you confirm: "*Notes* will follow
the sharing of *Projects*: only the members it is shared with, and owners,
will see it." See [Moving and reordering pages](../guide/pages.md#moving-and-reordering-pages).

## Shared with you

If a page is shared with you, but the page above it is restricted away from
you, the sidebar's tree cannot reach it. It appears in the sidebar under
**Shared with you**, below the tree.

## Public links

A **public link** lets anyone who holds it read a page, signed out. Use it to
show a client a project page without giving them an account.

1. Open the page, press **Share**.
2. Under **Public link**, press **Create a public link**.
3. Copy the link shown. It is shown **once**: to get it again, make a new
   one.

Through the link, a visitor sees the page and the pages under it, **read
only**:

- no sidebar, no editing, no comments or change log;
- no member names: person fields are left out, and a mention reads
  "@member";
- a page lists the pages inside it; a table shows its rows, 50 at a time,
  with select choices in their colours and dates as the grid writes them;
- files and images in page bodies, and files in attachment fields, can be
  opened;
- a link, lookup or rollup that reads a table the link does not reach is
  left empty, and the table says so once;
- nothing restricted below the linked page.

To share one view of a table rather than the whole table (its fields, its
filter, its layout), give that view its own link: see
[Share a view publicly](../guide/views.md#share-a-view-publicly).

**Switch it off** stops the link at once. **Make a new link** stops the old
link and makes another. Someone who opens a link that has been switched off
or replaced sees "This link is no longer available.", and is asked to get a
new one from whoever sent it. Search engines are told not to index public
pages.

A public link stays on when the page is later restricted, or moved under a
restricted page: it is a grant of its own. So does a view's public link on a
table there. The Share and Move screens say
so, and offer to switch the links off in the same step ("Restrict to named
members and switch the links off").

Every request through a public link is limited to 300 a minute from one
address and 600 a minute through one link: "Too many requests through this
link. Try again in a minute."

## Public forms

A [form](../guide/forms.md) has its own public link, for sending new rows
rather than reading. A form's public link works only while its table is open
to every member: restricting the table, or a page above it, switches the
public form off.

!!! note "Not yet"
    - Permissions on single rows or single fields are not available.
    - A public link always gives read-only access. There is no "anyone with
      the link can edit".
