# First run

Once datum is [installed](../INSTALL.md) and running, open it in a browser:
<http://localhost:3000> on the same computer, or `http://<its address>:3000`
from another one on your network.

## Create the owner

The first visit to a new install shows **Set up datum**. Fill in:

- **Name**: how other members see you.
- **Email**: what you sign in with. datum sends no email; it is only your
  sign-in name.
- **Password**, and **Type it again**: at least 12 characters.

Press **Create owner and sign in**. You are the workspace's first **owner**.
Owners can do everything, including inviting everyone else (see
[Members and roles](../members/index.md)). This screen works only once: after
the first owner exists, it is gone, and everyone uses **Sign in**.

## The home page

datum opens on the home page. On a new workspace it says **Welcome to
datum** and offers two buttons:

- **Add the first page** makes an empty page and opens it.
- **Start with a sample workspace** (owners only) builds a small
  business's hub to look around in.

Once the workspace has pages, the home page lists the **Recently edited**
ones instead. Click the datum logo at the top left to come back to it.

## The sample workspace

The sample workspace is the hub of Kettlewren Studio, a made-up small firm
that sets up websites, booking and bookkeeping for other small businesses.
Its customers run software firms, shops, garages, cleaning companies, a
law office, clinics and cafés. It shows most of what datum does, with
made-up data:

- a **Welcome** page with plain words on what is in it, and the deals board
  and the open tasks placed in its text;
- three tables under it: **Customers**, **Deals** and **Tasks**, linked to
  each other;
- a lookup (each deal shows its customer's industry), rollups (a customer's
  won value and open deals, a deal's open tasks) and formulas (a deal's
  weighted value: its value times the chance of winning it);
- views: **Pipeline** (the deals as a board by stage), **New lead** (a form
  for enquiries), **Open tasks** (a filtered grid, soonest first),
  **Calendar** (the tasks by due date) and **By industry** (the customers,
  grouped);
- two rules on Deals: **Enquiries start as leads** and **Tell the owner
  when a deal is won**.

![The Welcome page of the sample workspace: plain words on what is in it and what to try first](../assets/screens/welcome.png)

It is ordinary data: change anything, add rows, try things.

You can also add it from the command line with `bin/datum demo` (see
[Command line](../reference/command-line.md)).

### Removing it

When you are done, remove it in one step. Owners find **Remove the sample
workspace…** on its Welcome page, and on the **Workspace** screen in the
account menu.

The button opens a screen that says first what will happen:

- **Deleted for good**: the pages, tables, rows, views and rules the
  sample made. They do not go to the trash and cannot be restored.
- **Kept**: pages you put under the sample's pages move to the top level of
  the sidebar. Pages of yours that show a view of the sample will say "This
  view is no longer available."
- If members added rows to the sample's tables, or made link fields on
  their own tables that point into it, the screen names them and asks for a
  tick for each kind. Without those ticks nothing is removed.

Press **Remove the sample workspace** to finish.

## Signing in and out

**Sign in** asks for your email and password. After 10 tries in 3 minutes,
from one address or for one email, datum says "Too many attempts.
Try again in a few minutes."

A sign-in lasts until you open the **Account menu** (top right) and press
**Sign out**, or until you have not used datum for 30 days.

Forgot your password? There is no email reset. Ask an owner for a reset link
(see [Members](../members/index.md#resetting-a-password)). If you are the only
owner, see [A lost owner password](../INSTALL.md#a-lost-owner-password).

## Your account

Open the **Account menu** at the top right to switch your theme (**System**,
**Light**, **Dark**), reach **Members**, **Workspace** and **Export** (owners
only), find **Help** (the docs, the keyboard shortcuts and datum's version),
sign out, or open **Account**. **Account** shows your email and role and lets you:

- change your **Name** (**Save name**);
- change your **Password** (**Change password**). This signs you out
  everywhere else;
- go to your **Agents**, the programs that act for you (see
  [Agents](../agents/index.md)).

You cannot change your own email or role. An owner changes roles.

## Next steps

- [Build your first table](first-table.md): a list of jobs, a filtered view and
  a board, in a few minutes.
- Set the workspace's time zone and first day of the week: **Workspace**,
  in the account menu (see [Settings](../reference/settings.md#in-the-app)).
- [Invite your team](../members/index.md#inviting-someone).
- Read the [user guide](../guide/index.md).
