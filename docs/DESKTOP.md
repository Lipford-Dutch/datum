# Desktop workspaces

Datum starts in **Local Workspace** on first launch. The bundled Ruby runtime
runs Rails on `127.0.0.1` only. Your SQLite databases, files and Rails secret
stay in the app data directory on this computer.

Local Workspace uses the same port each time you open Datum, so your theme
and the pages you had open in the sidebar are still there after a restart.
If another program has taken that port, Datum picks a free one; the theme and
open pages start fresh that once, and stay from then on.

## Quitting, opening twice and after a crash

- **Quitting.** When you quit, or switch to a remote server, Datum asks the
  local server to stop and gives it up to 10 seconds to finish what it is
  doing: a row you just edited, a comment, an import. Background jobs stop
  with it. Quit from the menu or with **Cmd+Q** (**Ctrl+Q** on Windows and
  Linux) and the window closes at once while Datum finishes in the
  background. Quitting from the Dock on macOS keeps the window open until the
  server has stopped. If the server is still busy after 10 seconds, Datum
  stops it anyway.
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
