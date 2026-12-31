# The desktop app

Datum is also an app for one computer, with datum and everything it needs
inside it: no Docker, no server, nothing else to install. It can keep a
workspace on that computer (**Local Workspace**), or open a datum your team
runs on a server.

## Getting it

Download it from the
[latest release on GitHub](https://github.com/Lipford-Dutch/datum/releases/latest),
under **Assets**:

| Computer | File |
|---|---|
| macOS on Apple silicon (M1 and later) | `Datum-<version>-macOS-arm64-signed.dmg`: open it and drag Datum to Applications |
| Windows, 64-bit (x64) | `Datum-<version>-Windows-x64-setup.exe`: run it to install |
| Linux, 64-bit (x86_64) | `Datum-<version>-Linux-x86_64.AppImage` (make it executable and run it), or `Datum-<version>-Linux-amd64.deb`. See which one your system can run, below |

There is no build for Intel Macs, or for Windows or Linux on ARM.

**On a Mac**, Datum was tested on macOS 26. Older versions were not tried.

**On Linux**, the two packages need different systems:

- The `.AppImage` needs glibc 2.43 or newer, such as Ubuntu 26.04. It does not
  start on Ubuntu 24.04.
- The `.deb` needs glibc 2.39 or newer. It runs on Ubuntu 24.04 or newer,
  or Debian 13. Installing the `.deb` with apt also installs `tzdata` for time zones.

## Local Workspace

Datum starts in **Local Workspace** on first launch. The bundled Ruby runtime
runs datum on `127.0.0.1` only, so nothing else on your network can reach
it. Your databases, files and the workspace's secret key stay in the app's
data folder on this computer (below).

Background work (imports, large changes, copying a table with its rows,
webhooks, rules and the nightly clean-up) runs inside the app's own server,
on every system, and only while Datum is open.

Local Workspace uses the same port each time you open Datum, so your theme
and the pages you had open in the sidebar are still there after a restart.
If another program has taken that port, Datum picks a free one; the theme and
open pages start fresh that once, and stay from then on.

## Quitting, opening twice and after a crash

- **Quitting.** When you quit, or switch to a remote server, Datum asks the
  local server to stop and gives it up to 10 seconds to finish what it is
  doing: a row you just edited, a comment. Background work, such as an
  import, stops after the part it is working on, and goes on from there as
  soon as Datum starts again; nothing is lost or done twice. Quit from the menu or with **Cmd+Q** (**Ctrl+Q** on Windows and
  Linux) and the window closes at once while Datum finishes in the
  background. Quitting from the Dock on macOS keeps the window open until the
  server has stopped. If the server is still busy after 10 seconds, Datum
  stops it anyway. Ending Datum from a terminal or Activity Monitor with an
  ordinary Quit or `kill` (not Force Quit or `kill -9`) stops it the same
  way.
- **If the local server stops.** Should the local server stop on its own
  while you work, Datum says so and offers **Retry**, which starts it again
  and takes you back to the page you were on.
- **Opening Datum twice.** Datum runs once. Opening it again brings the open
  window to the front and starts nothing new.
- **After a crash.** If Datum stopped without closing its local server, the
  next launch finds that server, stops it the same gentle way and starts a
  fresh one. Datum only stops a server it can show it started itself, from
  the record it keeps in its app data directory (`local-server.json`).

## Connect to a remote server

1. Choose **Workspace → Switch Server / Workspace…** or press **Cmd+Shift+S**
   on macOS or **Ctrl+Shift+S** on Windows and Linux.
2. Choose **Add Remote Server**. Enter an address such as
   `https://datum.example.org` and an optional name.
3. Choose **Save and connect** and sign in on the server.

Datum remembers the selected profile across restarts. Open the switcher again
to edit or remove a saved address, return to the current workspace, or connect
to **Local Workspace**. Switching servers does not copy or sync data. Datum
stops the local server when you connect to a remote one or quit, and starts
it again when you return.

A saved server is refused when the app no longer accepts its address, for
example one not written out in full (`https://127.1`). Datum never opens it, but
keeps it in the list with a note, so you can see which server it was and its
name and address are not lost. Click **Edit** to correct the address, or
**Remove** to forget it. If it was the server in use, Datum opens on the list
and starts nothing until you choose a server, even after you correct or remove
the refused one.

If the connection check fails, choose **Retry**, **Switch Server…** or
**Use Local Workspace**. Datum checks TCP reachability for HTTPS and leaves
certificate validation to the webview. For plain HTTP it checks for an HTTP
response.

## Security and storage

- Enter only the HTTPS origin, including a port if needed. Leave out credentials,
  paths, queries and fragments. HTTP works only for `localhost` and `127.0.0.1`.
- The main window accepts the bundled launcher and the active server’s exact
  scheme, host and port. Other HTTP and HTTPS links open in the system browser.
  Datum blocks links with credentials and other external schemes.
- Only the bundled launcher can invoke desktop commands. Server pages have
  no desktop IPC permissions, including the local Rails app.
- Datum saves profile names, addresses and the selection in
  `server-profiles.json` in the app config directory (mode `0600` on Unix).
  Profiles contain no passwords or API tokens. The webview uses normal session
  cookies. Removing a profile does not sign you out. Sign out first on a shared
  computer.

## Where the app keeps its data

Everything Local Workspace holds is in one folder, the app's data folder:

| System | Folder |
|---|---|
| macOS | `~/Library/Application Support/com.lipforddutch.datum` |
| Windows | `%APPDATA%\com.lipforddutch.datum` (`C:\Users\<you>\AppData\Roaming\com.lipforddutch.datum`) |
| Linux | `~/.local/share/com.lipforddutch.datum` (or `$XDG_DATA_HOME/com.lipforddutch.datum`) |

Inside it:

- `data/`: the workspace itself, every database and stored file;
- `secret_key_base`: the workspace's secret key, which keeps sign-ins
  working and webhook secrets readable;
- `logs/desktop.log`, what the app did, and `tmp/`;
- `local-port` and `local-server.json`, for the local server (above).

The list of servers you have saved, `server-profiles.json`, is in the app's
config folder: the same folder on macOS and Windows, and
`~/.config/com.lipforddutch.datum` on Linux.

## Backing up Local Workspace

Quit Datum, then copy the whole data folder (above) somewhere safe: another
disk, or a computer you trust. To go back to that copy, quit Datum and put
the folder back in its place. Copy `data/` and `secret_key_base` together:
one without the other does not make a whole workspace.

The copy holds all your data and the key that unlocks webhook secrets, so
keep it as private as the computer itself.

## Moving Local Workspace to a server

When a team should share the workspace, move it to a datum on a server
(see [Install](INSTALL.md)). The server must run the same version of datum
as the app, or a newer one. You need datum's command line,
`bin/datum`, on the computer the app is on: a copy of datum's source set up
as in [Development](https://github.com/Lipford-Dutch/datum/blob/main/docs/DEVELOPMENT.md).

1. Take a backup of the app's `data/` folder (this works with the app
   running), for example on Linux:

    ```sh
    (umask 077 && DATUM_DATA="$HOME/.local/share/com.lipforddutch.datum/data" bin/datum backup - > datum-desktop.tar)
    ```

2. Copy `datum-desktop.tar` to the server and restore it there as a new
   install, without `--replace`: see
   [Backup and restore](getting-started/backup.md#on-a-new-computer). As
   with any restore, the server's webhooks start paused and its rules'
   webhook calls are held.

The backup holds the databases and files, but not the app's secret key,
which sits beside `data/` rather than in it. Members sign in on the server
with the same email and password as before, and agents' tokens and public
links keep working. Webhooks are what change: the server cannot read their
secrets without the app's key. Before you switch the webhooks on again,
either give each one **Make a new secret** on its screen (and tell whoever
receives it), or put the app's `secret_key_base` file in place of the one
in the server's data folder before the server starts, so the old secrets
work as before. A rule that calls a webhook has a secret of its own, kept
the same way: without the app's key, add the rule again to give it a new
one.

## Updating the app

The app does not update itself yet. To move to a new version, quit Datum,
download the new version from the
[releases page](https://github.com/Lipford-Dutch/datum/releases) and install
it over the old one, as you first installed it. Your data folder is not
touched by installing, and Local Workspace brings its databases up to date
when it next starts. [Back up](#backing-up-local-workspace) first, so you
can go back.

To go back to an earlier version, quit Datum, put the data folder from before
the update back in its place, install the earlier version, and only then open
it. Never open an older version on updated data. Do not go back further than
0.5.0.
