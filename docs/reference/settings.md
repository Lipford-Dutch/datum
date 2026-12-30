# Settings

datum needs no settings to start. The few it has are set in two places:
**environment variables**, read when datum starts, by whoever runs the
computer; and **in the app**, by owners.

## In the app

Owners find these on the **Workspace** screen, in the account menu. Each
saves as soon as it is changed and says so in a line below it. The same
screen adds or removes the
[sample workspace](../getting-started/first-run.md#the-sample-workspace).

![The Workspace screen: Dates and times, with Weeks in calendars start on and Time zone, for every date and time, and below them the Sample workspace with Remove the sample workspace…](../assets/screens/workspace.png)

| Setting | What it does |
|---|---|
| **Weeks in calendars start on** | The first day of the week in every [calendar view](../guide/boards-and-calendars.md#calendar). Sunday unless changed. |
| **Time zone, for every date and time** | The time zone of every time datum shows or takes, of `TODAY()` and `NOW()` in [formulas](../guide/formulas.md), and of the daily recalculation. A new workspace starts with `DATUM_TIME_ZONE`, or UTC. Changing it works out every formula that reads today's date again. |

## Environment variables

With Docker, put them in a file named `.env` beside `compose.yml`, one per
line, and run `docker compose up -d` again (see
[Install](../INSTALL.md#settings)). From source, set them in the shell that
runs `bin/dev`.

A setting datum cannot read (a time zone it does not know, a rate limit that
is not a whole number) stops datum from starting, with a sentence that says
which and why.

| Variable | Default | What it does |
|---|---|---|
| `DATUM_URL` | unset | The address your team opens, such as `https://datum.example.com`. Set it when datum is behind HTTPS: datum then uses HTTPS only (it sends plain HTTP visitors to HTTPS, marks its cookies secure, and tells browsers to keep to HTTPS), serves only that host name, and takes live updates only from that address. Leave it out on a home network over plain HTTP. |
| `DATUM_TRUSTED_PROXIES` | unset (trust nobody) | The address of the proxy or tunnel in front of datum, whose word datum then takes for each visitor's real address. Addresses and ranges, comma separated; `loopback` means this computer. With Docker behind a proxy on the same computer: `172.31.250.1`. See [Putting it behind HTTPS](../INSTALL.md#putting-it-behind-https). |
| `DATUM_TIME_ZONE` | UTC | The time zone a **new** workspace starts with, such as `America/New_York`. After that, an owner changes it in the app. |
| `DATUM_API_RATE_LIMIT` | 600 | Requests a minute one API token may make, through the REST API and MCP together. A whole number. |
| `DATUM_DOCS_URL` | `https://lipfordutch.com/datum/docs/` | Where **Help** → **Docs** in the account menu goes. Set it when your team keeps docs of its own. An `http://` or `https://` address. |
| `DATUM_MAX_UPLOAD_MB` | 25 | The largest file anyone may add, in megabytes. A whole number. (A public form takes at most 10 MB a file whatever this says.) A file added and never saved into anything is deleted after a day. |
| `DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS` | unset (none) | Private address ranges every webhook may send to, comma separated, such as `100.64.0.0/10` for a receiver on Tailscale or `192.168.1.0/24` for one on your home network. Unset, a webhook reaches a private address only when an owner ticks **Allow private addresses** for it. |
| `DATUM_DISCOVERY` | on | `0` hides `/llms.txt` and `/.well-known/datum.json`, which tell anyone who asks that this is datum, and which version. On by default, so agents can find the API. |
| `DATUM_DATA` | `storage/` (from source); `/data` in Docker | The folder that holds every SQLite database, every uploaded file and the secret key. |

Docker Compose only (they are read by `compose.yml`, not by datum):

| Variable | Default | What it does |
|---|---|---|
| `DATUM_PORT` | `3000` | Where datum listens. `127.0.0.1:3000` takes visitors only from this computer: use it whenever a proxy or tunnel on this computer is in front. |
| `DATUM_SUBNET` | `172.31.250.0/24` | The address range of datum's own Docker network. Change it only if it clashes with your network; then `DATUM_TRUSTED_PROXIES` is its `.1`. |

From source, `PORT` picks the port `bin/dev` listens on (3000 unless set).

## Limits that are not settings

These are fixed in datum's code.

| What | Limit |
|---|---|
| Trash | 30 days, then deleted for good |
| Page title | 255 characters |
| Field and view names | 100 characters |
| Page body | 2 MB of text |
| Pages nested inside pages | 30 deep |
| Text field / long text field | 10,000 / 100,000 characters |
| Choices in a select field | 200 |
| Files in an attachment field | 20 per row, each at most `DATUM_MAX_UPLOAD_MB` |
| Rows a table is built to stay quick with | 10,000 (more are not refused) |
| Fields on a board card or calendar entry | 6 |
| Filters / sorts in a view | 20 / 5 |
| Rows pasted at once | 500 |
| Import | 10 MB and 10,000 rows per file |
| Comment | 100 KB |
| Rules per table | 100 |
| Password | at least 12 characters |
| Invite link | once, within 7 days |
| Password reset link | once, within 24 hours |
| Sign-in | lasts until signed out, or 30 days unused |
| Sign-in tries | 10 in 3 minutes, per address and per email |
| Notifications | kept 90 days |
| Workspace export link | once, within 24 hours |
| Public form | 10 sends per address in 10 minutes; 100 rows per form in 10 minutes; files only if allowed, 3 of up to 10 MB each |
| Public link | 300 requests a minute per address, 600 per link |
| API | 600 requests a minute per token (`DATUM_API_RATE_LIMIT`); see [Limits](../API.md#limits) for the rest |
