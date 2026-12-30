# Roles reference

What an owner, an editor and a viewer may do. This table is taken from
datum's code: the one access check for pages, the sharing rules, and each
screen's own check. The same rules apply to [agents](../agents/index.md)
through the API and MCP.

Two things narrow it for every role but owner:

- **Restricted pages.** An editor or viewer sees a restricted page, and what
  is under it, only if they are on its list. Their level on the list (view
  or edit) never goes past their role. Owners see everything. See
  [Restricted pages and sharing](sharing.md).
- **"Where they may edit"** in the table means: on pages that are open, or
  restricted with this member on the list at the **edit** level.

✓ may · ✗ may not

## Pages, tables and rows

| | Owner | Editor | Viewer |
|---|---|---|---|
| See open pages, tables and rows | ✓ | ✓ | ✓ |
| See restricted pages | ✓ all | ✓ if on the list | ✓ if on the list |
| Add a page or table (top level, or inside a page) | ✓ | ✓ where they may edit | ✗ |
| Rename a page, write in its body, add files, insert a view | ✓ | ✓ where they may edit | ✗ |
| Move or reorder a page | ✓ | ✓ where they may edit, both the page and where it goes | ✗ |
| Move a page to the trash | ✓ | ✓ if they may edit it and every page under it | ✗ |
| See the trash, restore, delete one page for good | ✓ everything | ✓ what they could edit | ✗ |
| Empty the trash | ✓ everything in it | ✓ what they could delete one by one | ✗ |
| Add, rename, retype, reorder and delete fields | ✓ | ✓ where they may edit | ✗ |
| Add, change and delete rows | ✓ | ✓ where they may edit | ✗ |
| Copy rows from the grid | ✓ | ✓ | ✓ |

## Views and forms

| | Owner | Editor | Viewer |
|---|---|---|---|
| Use a table's views | ✓ | ✓ | ✓ |
| Change a view's filters and sorts, and a grid's grouping, fields and row height, [for themselves only](../guide/views.md#only-for-you-until-saved) | ✓ | ✓ | ✓ |
| Save those changes for everyone | ✓ | ✓ where they may edit | ✗ |
| Add, rename, duplicate, reorder and delete views; change a board's or calendar's settings | ✓ | ✓ where they may edit | ✗ |
| Move cards on a board, entries on a calendar | ✓ | ✓ where they may edit | ✗ |
| Send a form inside datum | ✓ | ✓ where they may edit | ✗ |
| Change a form's settings; switch its public link on or off | ✓ | ✓ where they may edit | ✗ |
| Send a public form through its link | anyone holding the link, signed out | | |

## Sharing

| | Owner | Editor | Viewer |
|---|---|---|---|
| Restrict a page, give it its own list, remove its list | ✓ | ✓ where they may edit | ✗ |
| Add, change and remove members on a page's list | ✓ | ✓ where they may edit, never their own place | ✗ |
| Make, replace and switch off a page's public link | ✓ | ✓ where they may edit | ✗ |
| Read a page through its public link | anyone holding the link, signed out | | |

## Activity

| | Owner | Editor | Viewer |
|---|---|---|---|
| Comment, and mention members who may see the page | ✓ | ✓ | ✓ |
| Edit their own comment | ✓ | ✓ | ✓ |
| Delete their own comment | ✓ | ✓ | ✓ |
| Delete someone else's comment | ✓ | ✗ | ✗ |
| Read the change log and get notifications | ✓ | ✓ | ✓ |
| Search (finds only what the member may see) | ✓ | ✓ | ✓ |

## Rules and webhooks

| | Owner | Editor | Viewer |
|---|---|---|---|
| Add, change, switch, run and delete a table's rules | ✓ | ✓ where they may edit | ✗ |
| Tick **Allow private addresses** on a webhook or a webhook rule | ✓ | ✗ | ✗ |
| Add, change and delete the workspace's webhooks; see deliveries; **Send again** | ✓ | ✓ | ✗ |
| Change or delete a webhook that allows private addresses | ✓ | ✗ | ✗ |

A delivery names a row of a table, so the list shows a member only the deliveries of tables they may view, and a webhook can be limited only to tables its maker may view.

## Agents and tokens

| | Owner | Editor | Viewer |
|---|---|---|---|
| Add agents of their own, with a role up to their own | ✓ (owner, editor or viewer) | ✓ (editor or viewer) | ✗ |
| Change their own agents' roles; make and revoke their tokens | ✓ | ✓ | ✗ |
| See every member's agents | ✓ | ✗ (their own only) | ✗ |
| Deactivate an agent | ✓ any | ✓ their own | ✗ |
| Make or revoke tokens for someone else's agent | ✗ | ✗ | ✗ |

A viewer has no agents. A member made a viewer loses theirs at once: their
agents are deactivated and every token of theirs is revoked.

## Import and export

| | Owner | Editor | Viewer |
|---|---|---|---|
| Import a CSV or Excel file as a new table | ✓ | ✓ where they may add a table | ✗ |
| Import rows into an existing table | ✓ | ✓ where they may edit the table | ✗ |
| Export a view to CSV | ✓ | ✓ | ✓ (any table they may see) |
| Export the whole workspace | ✓ (people only, not agents) | ✗ | ✗ |
| Download a backup of the whole install | ✓ (people only, not agents) | ✗ | ✗ |

## Running the workspace

| | Owner | Editor | Viewer |
|---|---|---|---|
| Invite members, choose their role | ✓ | ✗ | ✗ |
| Change roles, deactivate and reactivate members | ✓ | ✗ | ✗ |
| Remove a member for good | ✓ (never themself or the last owner) | ✗ | ✗ |
| Make a password reset link for a member | ✓ | ✗ | ✗ |
| Workspace settings: time zone, first day of the week | ✓ | ✗ | ✗ |
| Add and remove the sample workspace | ✓ | ✗ | ✗ |
| See the "disk is full" warning on every page | ✓ | ✗ | ✗ |
| Change their own name and password | ✓ | ✓ | ✓ |

**Backup and restore** are an owner's job. An owner downloads a backup in
the app, under **Export**. Restoring replaces everything, so it is not in
the app: it is a command run on the computer datum runs on
(`bin/datum restore`), as is `bin/datum backup`. See
[Backup and restore](../getting-started/backup.md). The same goes for every
other [command](../reference/command-line.md): anyone who can run commands
there has full control of the workspace.

## One workspace per install

Roles apply to the whole install: one datum holds one workspace, and a
member's role is the same on every page in it. To give someone access to one
area only, such as a client's project, restrict that area's top page and put
them on its list (see [Restricted pages and sharing](sharing.md)). Everything
under the page follows its list, and what is restricted away from them is
not there for them at all.

## How datum says no

A member who may not see a page gets "not found" for it, never "forbidden",
so nothing gives away that a page exists. Buttons a member may not use are
not shown. The API answers `404` in the same cases (see
[REST API](../API.md#requests-and-answers)).
