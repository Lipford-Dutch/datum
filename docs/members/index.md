# Members and roles

A **member** is a person (or an [agent](../agents/index.md)) with a role in
the workspace. Each member has one of three **roles**:

| Role | In short |
|---|---|
| **Owner** | Does everything an editor does, and runs the workspace: members, roles, exporting everything, backups, the sample workspace and the workspace's settings. Sees every page, restricted or not. |
| **Editor** | Does the work: adds and changes pages, tables, fields, rows, views, forms, rules, webhooks and sharing, on the pages they may see; has agents. |
| **Viewer** | Reads the pages they may see, comments, searches and exports a view to CSV. Changes nothing else, and has no agents. |

The full list is in the [roles reference](roles.md). Which pages each member
sees can be narrowed further with [restricted pages](sharing.md).

Everything on this page is done by an **owner**, under **Members** in the
**Account menu** (top right). Nobody else sees that link.

## Inviting someone

datum sends no email: you make an **invite link** and send it yourself, by
email, chat or text.

1. Go to **Members**.
2. Under **Invite someone**, choose the **Role** (owner, editor or viewer).
3. Press **Create invite link**.
4. Copy the link shown and send it to the person.

The link works **once**, within **7 days**. It is listed under **Pending
invites** until it is used or expires; press **Revoke** to cancel it.

## Joining

The person opens the link and sees **Join datum**: "You are invited as
editor. Choose how you sign in." They fill in their **Name**, **Email** and a
**Password** (at least 12 characters, typed twice), and press **Join and sign
in**.

## Changing a role

On **Members**, choose the new role beside the member and press **Change
role**. It takes effect at once, even on pages they have open.

- The workspace always keeps at least one active owner. Demoting or
  deactivating the last one is refused: "The workspace needs at least one
  active owner".
- A member's [agents](../agents/index.md) can never have a higher role than
  the member. Demoting a member lowers their agents' roles with them.
- A viewer has no agents. Making a member a viewer deactivates their agents
  and revokes their tokens at once, and the confirmation says so.

## Deactivating a member

When someone leaves, press **Deactivate** beside them. At once:

- they are signed out everywhere and cannot sign in;
- any reset link made for them stops working;
- their agents are deactivated too, and those agents' tokens stop working;
- rules they made, or that notify them, are switched off and say why.

Their name stays on everything they did: the change log, comments and rows
that name them in a person field (marked "deactivated").

**Reactivate** lets them sign in again with their old password. Their agents
stay deactivated.

## Removing a member

Deactivating can be undone; removing cannot. Press **Remove** beside a
member, and confirm. At once:

- they are signed out everywhere and can never sign in again;
- their agents are removed and every token revoked;
- they leave every page's list;
- reset links for them, and invite links they made, stop working;
- their email is free: you can invite it again, which makes a new member,
  not the old one back.

They leave the **Members** list. What they wrote and changed keeps their
name, as with a deactivated member: the change log, comments, pages they
made, and person fields (marked "removed").

You cannot remove yourself, nor the last active owner.

## Resetting a password

datum sends no email, so a forgotten password is reset by a link from an
owner.

1. On **Members**, press **Reset link** beside the member.
2. Copy the link and send it to them.

The link works once, within 24 hours. The member opens it, chooses a new
password, and is signed in. A deactivated member must be reactivated first.

If you are the only owner and have lost your own password, see
[A lost owner password](../INSTALL.md#a-lost-owner-password).

## The workspace settings

The settings that apply to everyone are not under **Members** but on their
own **Workspace** screen in the account menu (owners only): the first day of
the week in calendars, the time zone for every date and time, and adding or
removing the sample workspace. See [Settings](../reference/settings.md#in-the-app).

## Agents are members too

An agent is a member that a program acts as. It has a role like anyone else,
and the same access rules apply. Agents are not listed under **Members**;
each person manages their own on their **Account** → **Agents** page. See
[Agents](../agents/index.md).
