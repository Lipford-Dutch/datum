# Changelog

What changed in each version of datum. Versions follow
[Semantic Versioning](https://semver.org); until 1.0 a minor version may
change what an earlier one did.

## 0.7.2 (2027-01-01)

Before updating, make a backup and follow the [update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md). Reload any tabs you had open during the update.

### Writing and saving

- The editor responds to a second press of the same formatting button even if the page saves between presses.
- A page says **Saved** only when your latest changes to both the title and the text are saved.
- If the title saves but the text does not, you can still see why.

### Views

- Saving a view keeps filters and sorts added while you had the panel open.
- Changes you make while the view is saving stay private until you save again.

### Signing in

- After you sign out, returning to another datum tab or pressing Back takes you to sign-in.
- If datum asks you to sign in while you’re searching or editing a comment, you can sign back in with the same account and keep what you typed.
- If a download asks you to sign in, the download starts as soon as you do.

### Linux

- Installing the `.deb` with apt also installs `tzdata` for time zones.

## 0.7.1 (2026-12-31)

**Fixes to 0.7.0**, many of them for writing and comments.

To update, make a backup and follow the
[update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md).
There is no step beyond the usual, and nobody is signed out. Reload tabs that
were open during the update. To go back to 0.7.0, follow
[Going back](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md#going-back)
there: everything entered since the update is lost.

### Writing and comments

- **Quote and Code block no longer freeze the page, empty a table or delete its
  words.** Quote does nothing when what is selected crosses a table's edge or
  takes in a whole table, and Code block does nothing when only a table is
  selected. Inside one cell both work as before (#256).
- A comment you are editing stays when the activity list changes.
- Leaving a comment you have not posted, or changes to one you have not saved,
  asks first.
- **Editing an old comment that holds a file or an embedded view says, before you
  type, that saving removes it** (#282). Cancel keeps it.
- **On a busy page, pressing Shift during a drag no longer makes Backspace remove
  too much** (#245).
- **On a busy page, a toolbar button goes where the cursor was just moved.**
  Before, it changed the word that had been selected.
- A comment naming something that is no attachment is refused with a sentence
  instead of an error (#240).
- A comment is refused with a sentence instead of an error when an attachment in
  it is described by a list, a number, a string or `true` instead of names and
  values (#285).

### Tables and rows

- The row panel no longer shows an earlier row's late answer over the row you
  moved to.
- A double click acts once: its second click no longer lands on what the first
  one drew under the pointer, and a button does not send twice.
- Escape no longer closes a question it has just opened, and after **Cancel** by
  mouse the cursor is back where it was.
- **In the grid, a change to a cell's files no longer undoes another one made
  while it is being saved**, by you or by somebody else (#234).
- Files can be added to and removed from a cell whose stored list also holds
  something that is not text, and a formula reads the files in it (#281).

### Forms, settings and signing in

- A value the browser puts back in a field by itself, after Back or a reload, is
  not saved.
- A workspace setting changed right after the page opens is saved.
- Sign-in, first setup, joining and choosing a new password: the form is empty
  when you come back to it.

### Desktop app and exports

- **The desktop app's formula editor now lists the fields and functions**
  (#290).
- The desktop app removes export and backup files an earlier version kept in
  its own folder.
- The clean-up of the desktop app's earlier exports folder never removes the one in
  use, however the two are written, and leaves the folder when datum cannot tell.
- The clean-up of old exports and backups goes on when a file goes away while it
  runs (#265).
- A file the app does not use is no longer shipped.

## 0.7.0 (2026-12-30)

**Restores are safer, and text you type is harder to lose.** Updating signs
nobody out.

To update, make a backup and follow the
[update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md).
There is no step beyond the usual. Reload tabs that were open during the
update. To go back to 0.6.0, follow
[Going back](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md#going-back)
there: everything entered since the update is lost.

### Changed: read before updating

- **A restore holds the calls of rules that call a webhook**, as it pauses
  webhooks. Other rules go on as before. Press **Turn calls back on** on a
  rule's page to call again, or restore with `--keep-connections` to leave
  them on. The API and MCP show it as `calls_held` (read only).
- **Page bodies, comments and forms' texts show only their own styles.** Of
  the style names (`class`) in a saved or pasted text, a page now uses only
  the ones datum writes: tables, lists, images side by side, files and
  mentions. Any other is left out when the text is shown; its words stay, and
  nothing stored is changed. A text pasted from another program may look
  plainer than before.
- **An older page no longer loads pictures from other sites.** Where one was
  linked, the page says "A picture from another site is not shown here." The
  text is unchanged. To show it, upload the picture. The API and MCP answer a
  page's HTML the same way.
- **The desktop app takes a server address only written out in full**, such as
  `https://datum.example.org` or `https://datum.example.org:8443`. A saved
  server whose address it no longer accepts stays in the list, marked to edit
  or remove, and is not opened. If it was the one in use, the app opens on the
  list and waits for you to choose. Every other saved server works as before.
  An address typed with another full stop, such as `。`, gets a hint to use a
  period.

### Backups and restores

- **One restore runs at a time.** A second one, or an undo, started meanwhile
  says that another restore is running, and changes nothing.
- **A restore stopped part way can be undone.** Until it is, datum does not
  start, and says what to run: `bin/datum restore --undo` puts back the data
  from before the restore.
- **A restore that cannot start says what to do**: which file datum must be able
  to write to, or what to move out of its way.
- **A restore makes sure its files are on the disk before it removes the old
  data.** A restore of thousands of files takes longer for it.
- **A backup made while a restore runs stops and says so.** Make it again once
  the restore is over.
- **Backups made at the same moment no longer stop each other**, such as the
  nightly one and one made in the app.
- **Backups made at the same time on Windows no longer stop each other** when one
  ends just as another starts.

### Writing and pages

- **What you type while a page is still loading is saved.** Before, a title or a
  row's field typed before the page was ready was not saved, and leaving did not
  ask about it. Now leaving waits for it, and asks if that takes more than a few
  seconds. Only leaving in the very first moment of a slow visit, before datum's
  own scripts have started, can still lose it.
- **Leaving a page asks first when its text is not saved**, whatever the reason:
  by a link, by Back or Forward, by a button such as Move to trash, by closing
  the tab, or by closing a row's side panel. A save that takes more than a few
  seconds is asked about too (#191).
- **Pasting from a web page no longer loses what you write.** A picture or
  video from another site is left out, with a message saying how to add it, and
  the text saves. Before, one such picture stopped the whole page from saving.
  The same goes for a file copied from another datum, one deleted since, and one
  on a page you cannot see.
- **A pasted mention or embedded view that cannot be used on a page is left
  out**, with a message, and the text saves. Before, one copied from another
  datum stopped the whole page from saving (#210).
- **Undo no longer brings back a pasted file that was left out.** Before, the
  page then would not save until Undo was pressed again.
- **Pictures stay when datum moves to another address**, such as from an IP
  address to a domain, or from http to https. A picture uploaded before the
  move is kept when it is copied to another page, and shows when an older page
  is opened for editing.
- **A page's text is stored with only the markup datum uses.** Pictures and files
  are kept as uploads, whichever way a page is saved: in the app, by the API or by
  MCP.
- **An older page holding a piece of pasted HTML opens through its public link**
  again, with a sentence in that place. Before, the link answered with an error.
- **Choosing a heading, Normal, a list or Quote leaves the cursor where it
  was**, or what you had selected. Before, the whole line was selected
  afterwards, and typing on replaced it (#214). It still is when what you
  selected starts or ends on an empty line.
- **The cursor stays in the field you moved to.** When news from another member
  arrived just as you left a field, the cursor could jump back to it, and what
  you typed next went into it: from a table's title, that renamed the table
  (#216).
- **A selected word is no longer lost on a busy page.** With a word selected,
  moving the cursor off it and quickly pressing Enter or Backspace could remove
  the word while the page was still busy.
- **On a busy page, Backspace after dragging the mouse removes what is
  selected**, no more and no less (#219).
- **A restore or a backup that cannot go on says more about what to do**: when
  the data folder cannot be locked or is not a folder, when the disk did not
  confirm that the old data is back, and when to run `bin/datum restore --undo`.

### Tables

- **What you type while a new row is being added goes to that row.** On a slow
  connection it could go into the row you were on and replace what was there.
  The grid says "Adding a row…" until the row shows. If the row is not added,
  is hidden by the view's filter or takes too long, you get your text back
  (#208).
- **A change somebody makes while the grid is reading its rows shows.** Before,
  the older value could stay on the screen, and "Rows have changed" could go
  away before you pressed **Refresh** (#199). A field somebody adds also shows
  when a row changes right after it, in the grid, on a phone and in the calendar
  (#253).
- **A calendar, a board and the list on a phone say when your own filter or
  sort was reset** because a field changed, as the grid does. Before, it went
  without a word (#185).

### Buttons, menus and signing in

- **A button that asks "are you sure?" is greyed out until it can ask.** On a
  slow connection that is the few seconds before the page's scripts are ready
  (#188).
- **A double click on a question's button no longer also presses what is behind
  it.** For half a second after a question is answered, buttons and links do
  nothing. Text can be typed at once.
- **In a narrow window, the sidebar takes the keyboard focus even when it is
  opened before its pages have loaded.** Before, the focus stayed on the button
  (#213).
- **Signing in opens the page you asked for**, also when a picture was asked for
  in between.

### Desktop app

- **The desktop app accepts only its own launcher address for this system.**
  Any other address on the launcher's host name is not opened, in the window or
  in the browser.
- **A list of saved servers the desktop app cannot read is kept.** The app
  copies it as `server-profiles.json.bad`, beside the list, before it starts a
  new one. Before, the next change to the list wrote over it. The copy is of
  the last list it could not read.
- **The Mac app no longer changes its own files when it starts.**
- The desktop app's libraries are updated.

## 0.6.0 (2026-12-29)

**Updating signs everyone out once.** Tables embedded in public pages now show
their values as the table's own public page does, and a restore pauses the
webhooks sooner.

### Changed: read before updating

- **Updating signs everyone out once.** Sign in again with the same password.
  Agents and API tokens go on working (#179).
- **How to go back to an earlier version** is now written step by step in the
  [update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md#going-back):
  stop datum, restore the backup from before the update, then start the
  earlier version. Never start an older version on updated data. Do not go
  back further than 0.5.0 unless you must; the guide has steps of their own
  for that (#179).
- **A restore pauses the webhooks before the backup takes the data's place**,
  so they stay paused when bringing the databases up to date fails. If the
  restore says that happened, keep datum stopped, run
  `bin/rails db:prepare` to see why (with Docker,
  `docker compose run --rm datum bin/rails db:prepare`), and start datum once
  that succeeds. `--replace` deletes the data that is there now, so back that
  up before you restore (#181).
- **A table embedded in a public page reads like the table's own public
  page.** There is nothing to do; look over the pages you share (#183).
  - Dates read as "Feb 8, 2027", and with a time as "Feb 8, 2027, 2:02 PM".
  - Checkboxes are boxes, choices are coloured chips and linked rows are
    plain chips. Numbers line up on the right.
  - Web and email addresses are links. Files are listed by name, to download.
  - Formulas, lookups and rollups follow: a formula giving true or false shows
    a box, or nothing when it has no value, a date reads as "Dec 31, 1899",
    and a lookup of a choice shows chips.
  - A field from a table the public link does not reach has empty cells, and
    one line above the table names such fields.

## 0.5.0 (2026-12-29)

A release of fixes. **Updating signs everyone out once**, a restore does so
every time, agents that only view a table no longer read its rules, and the
events feed says when a workspace was restored.

### Changed: read before updating

- **Updating to this version signs everyone out once.** Sign in again with
  the same password. Each session now has a secret of its own, which sessions
  from before do not have. Agents keep their tokens (#151).
- **Restoring a backup signs everyone out**, and a browser signed in before
  the restore can no longer land on someone else's session. Agents keep their
  tokens (#151).
- **The events feed says when a workspace was restored.** The answers of
  `GET /api/v1/events` and the MCP tool `list_events` have two new fields:
  `generation`, which every restore changes, and `started_over`. Send
  `generation` back with `after` (it is optional; `bin/datum events` takes
  `--generation`); when it is from before a restore, the feed starts from the
  beginning and `started_over` is `true`: read again the tables you keep a
  copy of. Without `generation`, only an `after` past every id the workspace
  has given out starts over. After a restore, event ids go on from the
  highest one in the backup or the data it replaced (#151).
- **Rules are read through the API and MCP only by agents that may edit the
  table**, as in the app. To an agent that may only view it,
  `GET /api/v1/tables/:id/rules`, `GET /api/v1/rules/:id` and the MCP tool
  `list_rules` now answer 404 (#150).
- **Webhooks refuse the known cloud metadata addresses, whatever is
  allowed**, in a webhook or a rule. Allowing private addresses, or a range in
  `DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS`, no longer opens them, and one already
  saved with such an address is no longer sent (#152).

### Fixed

- The handbook agents read through MCP gives this install's own address:
  `DATUM_URL`, or without it the address the agent connected to. It used to
  say `https://datum.example.com` (#152).
- On a phone, exporting a view to CSV uses your own filters and sorts (#153).
- Exporting a view no longer applies a filter that datum has reset (#173).
- "Save for everyone?" no longer opens on another page after you leave a
  view, and a field's menu opens nothing on the page you went to (#153, #173).
- A table, board, calendar or editor you have left stops asking the server
  for updates (#153, #173).
- The shortcuts sheet, the workspace settings and the box that shows a new
  link or token have their spacing back (#153).
- Sessions unused for 30 days are deleted (#151).
- Libraries datum is built with are updated, which clears the published
  security advisories against them (#155).

### Going back

- Never start an older version on updated data. Do not go back to 0.4.0 unless
  you must. If you must, follow the steps under "Going back to 0.4.0 or
  earlier" in the
  [update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md#going-back-to-040-or-earlier),
  in that order.

## 0.4.0 (2026-12-24)

Agents can follow background work, and three fixes to what a background task
and a link field do when access is restricted.

- **Agents can follow a background task.** `GET /api/v1/tasks/:id` and the MCP
  tool `read_task` say where a copy, a recalculation or a large link change
  has got: its state, how much is done, and the sentence the browser shows
  when values could not be copied or the work stopped. Anyone who may view the
  table may read its tasks. Changes to fields and rows through the API and MCP
  now answer with `task` when they leave work for the background, as
  duplicating a table did, even when a later part of the change is refused
  (#120).
- **A background task that stopped stays stopped** until someone continues it.
  Before, a second job left over from asking about it could start it again. A
  task whose work was lost is picked up once, not once for every read, and an
  import that stops finishes its clean-up or is tried again.
- **A restricted table's name no longer shows on the other table's link
  field.** Adding a link on a restricted table, or duplicating one, calls the
  link field made on the other table "Linked rows" when some member who may
  view that table may not view the restricted one. Fields made before keep
  their names, and so does the field of a table restricted after its link was
  made: rename it if the name should not show (#144).
- **A background task stops when access ends while it runs.** Copying a
  table's rows stops at the next part once the source is restricted away from
  the member, put in the trash or deleted; and a copy, bulk edit, clear, bulk
  trash, import or large link change stops once its member is made a viewer
  or deactivated. What was already done stays, as before.

## 0.3.0 (2026-12-22)

A release of new table tools, a public link for a single view, and the fixes
from a whole-app review (#94 to #106).

### New

- **Share one view by a public link.** A view's fields, filter, sort and
  grouping, as a grid, board or calendar, read only and signed out: **View
  options → Share this view…**. The table's Share screen lists its public
  links and shows what a visitor will see before you make one; a shared view
  wears a **Public** mark. Linked rows read as names, and lookups and rollups
  as values, while the member who made the link may see the tables they come
  from; people are never shown. A view's link fails closed: it keeps a guard
  of what chooses its rows and which fields it shows, and anything that
  changes that other than a member saving the view switches the link off and
  says why. A link datum switched off can be switched back on at the same
  address, unless a newer link has replaced it. Saving a change to a shared
  view asks first, in the app and through the API (`confirm_public`) (#103,
  #124, #129).
- **Find in a table** (`Ctrl+F` / `Cmd+F`) highlights the cells that match and
  steps through them with Enter and Shift+Enter ("3 of 41"). Every row stays
  in place. It matches what a cell shows, in the fields on screen (#77, #101).
- **Your own view of a grid.** Filter, Sort, Group, which fields show and
  their order, row height, widths, frozen fields and totals change only your
  own grid until you choose **Save for everyone**; **Reset** goes back. The
  bar names what is yours, and CSV export follows it (#81, #102).
- **Richer filters:** by linked rows, "me" on person fields, relative dates
  ("this week", "overdue"), and groups where any one filter may match (#90).
- **Undo and redo** in the grid (`Ctrl+Z`), and a fill handle to repeat values
  down or across (#86).
- **Bulk actions:** select rows to **Edit field…** or **Move to trash** in one
  step, and totals under any column (#88).
- **Import rows into an existing table**, matching columns to fields, with the
  select choices the file needs added for you (#87, #99).
- **Duplicate a table**, with or without its rows, links and files. Rows copy
  in the background; the copy keeps the source's restriction (#91, #96).
- **Board columns** can be added, renamed and reordered from the board. A
  renamed choice updates the formulas that compare with its name and lists
  the ones to check (#91, #99, #126).
- **Row height** (Compact, Medium, Tall) and **Previous / Next** in the row
  panel (#91).
- **A Workspace screen** for owners (time zone, first day of the week, the
  sample workspace) and **Help** in the account menu: the docs, a sheet of
  every keyboard shortcut (`?`) and the version (#100).
- **Desktop app:** switch between a Local Workspace and a server your team
  runs (#89).

### Changed

- The row panel's ↑ and ↓ scroll it; Alt+↑ and Alt+↓, or K and J, change row.
- Members lists people only; workspace settings moved to **Workspace**.
- datum's own pages for a dead link, a missing page and server errors.
- Importing asks how dates are written only when they read two ways.

### Fixed

- Delete, **Edit field…** and **Move to trash** could change rows you had not
  selected, after an edit moved a row out of the view's filter or order. They
  now change exactly the rows selected (#94).
- Bulk **Edit field…** with no value chosen blanked the field (#94).
- Duplicating a restricted table gave everyone a copy of its rows; a copy
  with rows notified people once per row and dropped links and files (#96).
- Undo could get stuck on a change that could not be undone, was cleared by
  a filter or Refresh, and left blank rows after an undone paste (#95).
- Group headings went blank when the grid was scrolled sideways (#95).
- Renaming a select choice silently changed what formulas worked out (#99).
- A file refused as too large could lose its message while another field
  saved (#106).
- Adding the sample workspace no longer notifies the people its rows name.
- A long selection is refused when rows were added or removed since the grid
  read them; Ctrl+A selects every cell; Ctrl+Z straight after a change too
  large to undo says so (#125).
- An import or other background task cut off by a restart goes on as soon as
  datum starts again, not ten minutes later (#134).
- Where no image library can load, no preview is offered (the file keeps its
  name and download) in place of an error (#136).
- A workspace export keeps two files whose names differ only by how an accent
  is encoded (#137).
- A board's or calendar's CSV export follows your own filter and sort; the
  phone list offers Reset when your own filter hides every row.

### API, MCP and webhooks

- For an agent, "me" in a filter is the person it works for. New
  `GET /api/v1/me` and MCP `read_me` (#98).
- **Changed:** a select's `choices` sent without one of its choices is
  refused unless `remove_choices: true` is sent too; `add_choices` adds
  without sending the list (#98).
- **Changed:** batch problems name a row by `row_id` and a new row by
  `index`; a new row with a refused value is not added (#97).
- `Idempotency-Key` on the batch endpoint; `trash` in a batch; view settings
  (row height, totals, frozen fields, widths, board columns) and totals with
  `summaries=true`; `GET /api/v1/views/:id/rows`; duplicate a table; a view's
  public link (#96, #97, #98, #103).
- The events feed and webhooks report rows a recalculation rewrote
  (`"recalculated": true`); large and background recalculations are one
  `table.recalculated` event. `next_after` always moves on (#97).
- The MCP reference in `docs/API.md` is generated from the server.
- `bin/datum auth login` asks for the token and no longer takes it on the
  command line.
- New settings: `DATUM_DOCS_URL`; `DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS` and
  `DATUM_DISCOVERY` now reach a Docker install.

### Desktop app

- Quitting, or switching to a server, lets the local server finish saving
  (up to 10 seconds) before it stops; the app runs once; a server left by a
  crash is stopped at the next launch; the theme and the sidebar's open pages
  survive a restart (#104).
- If the local server stops on its own, the app says so and offers to start
  it again; a polite kill of the app stops its server as Quit does (#135).
- **Windows:** the app's local workspace now starts. No earlier Windows
  installer could start its server; background work (imports, large changes,
  table copies, webhooks, rules) now runs inside the app's own server.
- **macOS:** the app no longer needs Homebrew. Earlier builds could not start
  on a Mac without Homebrew's OpenSSL (#131).
- Each installer's bundled server is started, given a job and stopped before
  a release is built, and a release tag cannot publish an unsigned macOS or
  Windows installer (#130).

### Upgrading

- To go back to 0.2, follow the steps for 0.4.0 or earlier in the
  [update guide](https://github.com/Lipford-Dutch/datum/blob/main/docs/getting-started/updating.md#going-back-to-040-or-earlier).
  Never start an older version on updated data.

## 0.2.1 (2026-12-21)

Two fixes to 0.2.0 (#92).

- **A select's choices sent by name keep the rows' values.** Through the API
  (`PATCH /api/v1/fields/:id`) and MCP (`update_field`), a choice sent as a
  bare name that the field already has, ignoring capitals, is now that same
  choice. Before, it was made again with a new id and the field was blanked
  on every row. Names match whatever their capitals and however their accents
  are encoded, and the field form follows the same rule. A choice left out of
  the list is still removed from every row; `update_field` now says so and is
  marked destructive. One id listed twice is refused.
- **On a phone, a table's list of rows is the full width of the screen** and
  ends above "Add a row". Before, it took the right half and covered the
  button.

## 0.2.0 (2026-12-15)

AI-forward open agent connectivity (#80), private view controls (#81), and signed desktop apps.

- **Desktop apps** for macOS (signed and notarized `.dmg`), Windows (Azure Artifact Signing `.exe` NSIS installer), and Linux (`.deb` and `.AppImage`) powered by Tauri v2 with bundled portable Ruby 3.4.
- **Open agent connectivity (#80):** page body Markdown read/write API, expanded MCP tools/resources/prompts, public zero-PII discovery (`/llms.txt`, `/.well-known/datum.json`), OpenAPI 3.1.0 spec, dynamic agent skill handbook, pull event feed (`/api/v1/events`), batch row operations, rules/webhooks/members API endpoints, and remote `bin/datum` CLI + MCP stdio bridge.
- **Private view filters & sorts (#81):** viewers and editors can filter and sort views locally without mutating the shared view, with **Save for everyone** for editors.

Easier to use, and at home in Safari (#73).

- **Pages** open to read, with **Edit** and **Done** above the text; an empty
  one opens ready to write. Typing `@` in one mentions a member (#46).
- **A row** saves each field as it changes, with no Save button. Closing its
  panel or leaving its page waits for the last save.
- **The grid** fits the window, so "Add a row" is always in sight; says when a
  table is empty; keeps the first field's header in place; sets a field up
  from its header (**Edit field…**, and a select's choices as it is made);
  opens web addresses, emails and phone numbers; and offers **Undo** after a
  row is deleted. Copy and paste work in Safari. A desktop window beside
  another keeps the grid down to 600 pixels wide.
- **Times** are the workspace's, everywhere (#49). A time written with no
  offset, through the API or an import, is now one in the workspace's time
  zone; before, it was read as UTC. Write an offset (`Z`) to keep the old
  meaning.
- **Files** are at most 25 MB each, or `DATUM_MAX_UPLOAD_MB`; one never saved
  into anything is deleted after a day (#53).
- Questions are asked in datum's own dialog. Menus, filters, the sidebar,
  grouped grids and phone cards are better with a keyboard and a screen
  reader. Deactivating a member asks first.
- A backup or export has a **Download** button; Webhooks are in the account
  menu (#50); a deactivated agent can be reactivated (#52);
  `DATUM_API_RATE_LIMIT` reaches a Docker install (#45); a form's title starts
  as its view's name (#48); **URL** is in capitals (#47).

Security and reliability fixes from a full review of 0.1.0 (#72).

- **Formulas** stop at 100,000 characters of text, and at a limit on their
  work for one row, at every step: a preview can no longer use up memory.
- **Files** are sent to members as `private, no-store`, never as public.
- **Public links and embeds** leave out every field worked out from a person
  field, so no member's name shows through a formula, lookup or rollup. A
  very large page number no longer fails.
- **Backup and restore** refuse a folder inside `DATUM_DATA`, and
  `restore --replace` swaps the data only once the backup is copied in whole.
- **Webhooks** never go through a proxy named in the environment. One whose
  tables are deleted for good is switched off instead of failing. Only an
  owner can change or delete one that allows private addresses.
- **Import** refuses a file holding more than 25 million characters, keeps
  the start of long values in its preview and report, and reads a time just
  short of midnight as the next day.
- **Export** writes a table's rows in the table's order; the file being made
  is only datum's own user's to read.
- **The API** reads a body only after the token, and at most 20 MB of it. An
  `Idempotency-Key` repeat is the same request however its JSON is laid out.
- **Background tasks** are worked on by one job at a time. One whose process
  was killed outright goes on within about ten minutes.
- Signing out or changing a password closes open live connections; deleting
  for good removes files only once it is certain; saving a webhook rule no
  longer holds up other writes while its host is looked up; an IPv4 proxy seen
  over IPv6 is trusted as named; a search FTS5 refuses finds nothing.

## 0.1.0 (2026-12-05)

The first version: every feature marked v1 in `docs/PLAN.md` §3.

- **Accounts.** The first visit creates the owner; people join by invite
  link as owner, editor or viewer; reset links and deactivation; no email
  needed.
- **Pages.** A tree of pages in a sidebar, rich text bodies with images and
  files, and a trash that keeps anything deleted for 30 days.
- **Tables.** Typed fields (text, numbers, currency, dates, selects, people,
  files and more), rows that open as pages, and a change log of every edit.
- **Grid.** Thousands of rows, keyboard first, copy and paste with
  spreadsheets, live edits from other members, saved views with filters,
  sorts, grouping and hidden fields.
- **Links, lookups, rollups and formulas,** with a formula language of its
  own (`docs/FORMULAS.md`) and loops refused when saved.
- **Boards and calendars** with drag and drop; **forms** for members or the
  public by link; views embedded in page bodies.
- **Sharing:** pages restricted to named members, and read-only public links.
- **Rules:** one trigger (a row added, a field changing to a value, a date
  arriving) and one action (set a field, notify a member, call a webhook).
- **Comments** with mentions, the change log shown on every page, and
  in-app notifications.
- **For other programs:** agents as members with tokens, a REST API
  (`docs/API.md`), signed webhooks, and an MCP server.
- **Import, export and search:** CSV and Excel into a new table, any view
  to CSV, the whole workspace as files, and one search box.
- **Phone layout** and an installable web app.
- **Running it:** a sample workspace (Jobs tracker, with a rule), a Docker image and
  `compose.yml`, `bin/datum backup` and `restore`, settings for running
  behind a proxy or tunnel, the workspace's time zone as a setting, and the
  install guide (`docs/INSTALL.md`).
- **The sample workspace is a small-business hub** (2026-11-30), in place
  of the Jobs tracker: Customers across industries, Deals on a board by
  stage, Tasks on a calendar, a "New lead" form, rollups, and two rules
  (enquiries start as leads; a deal's owner hears when it is won). The
  docs' examples and screenshots follow it, and `script/screenshots` makes
  the screenshots again. A board column with more cards than fit no longer
  squeezes its cards on a phone.
- **Hardening and fixes:** oversized public form uploads are refused before
  multipart parsing writes temporary files; unrouted `/api` paths, unsupported
  methods and empty API `POST` bodies return the JSON error shape; lookup and
  rollup fields accept link and target fields by name or key; invalid
  `DATUM_TRUSTED_PROXIES`, `DATUM_URL` or read-only data folders print plain
  sentences instead of tracebacks or raw SQLite codes; `bin/datum backup`
  clears stale `backup-staging/` folders and `bin/datum restore -` stages
  under the data folder and refuses backups missing this environment's
  database; huge Excel cells give a clear refusal; viewers get 404 on the
  trash page; hidden trashed table embeds stay hidden; development code
  reloads keep `Formula` intact.
