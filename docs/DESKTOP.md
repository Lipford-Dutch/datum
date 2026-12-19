# Desktop workspaces

Datum starts in **Local Workspace** on first launch. The bundled Ruby runtime
runs Rails on a free port on `127.0.0.1`. Your SQLite databases, files and
Rails secret stay in the app data directory on this computer.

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
