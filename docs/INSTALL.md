# Installing datum

This guide is for whoever looks after the computer datum runs on. You do
not need to be a programmer: you need to be able to open a terminal, type a
command, and edit a small text file. Every command here is run by
`scripts/docker-check.sh` or by a test, so they work as written.

## What datum needs

- **A computer that stays on.** A small home server, a spare PC, a NAS that
  runs Docker, or a rented server. Your team reaches datum in a web browser,
  so it is only there while that computer is on. One install holds one
  workspace.
- **Docker**, with Compose: [Docker Desktop](https://docs.docker.com/get-docker/)
  on a Mac or Windows PC, or Docker Engine on Linux.
- **Git**, to fetch datum and later updates (or download each release as a
  zip file, as below).
- About 1 GB of memory and a few GB of disk to start with. Your data and
  files grow from there.

!!! tip "Just for yourself? The desktop app"
    For one person on one computer there is a desktop app for macOS (Apple
    silicon), Windows (x64) and Linux (x64, AppImage or .deb), with no
    Docker and no server: download it from the
    [latest release](https://github.com/Lipford-Dutch/datum/releases/latest).
    It can also open a datum your team runs on a server. See
    [The desktop app](DESKTOP.md). The rest of this page is for a datum
    your team shares.

## What datum does not need

- **No mail server.** datum sends no email. People join through an invite
  link the owner copies and sends however they like; a forgotten password is
  reset by an owner's reset link, or from the command line (below).
- **No paid service** of any kind, and no account anywhere.
- **No outside network once the image is built.** It never calls home. The
  build itself downloads Ruby and datum's libraries; after that datum works
  on a network with no internet. (Webhooks you set up yourself go wherever
  you point them.)

## Install and first run

Fetch the latest release of datum and start it. The first command asks GitHub
which release is the latest and fetches that one into a new folder named
`datum`:

```sh
git clone --branch "$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/datum/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p')" https://github.com/Lipford-Dutch/datum.git
cd datum
docker compose up -d --build
```

Git says a few lines about a "detached HEAD". That is expected: the folder
holds one release, not work in progress. On Windows, type these commands in
**Git Bash**, which comes with Git.

Without Git, download **Source code (zip)** from the
[latest release](https://github.com/Lipford-Dutch/datum/releases/latest),
unpack it, rename the folder to `datum`, and run the last command in it. Docker
names your data after this folder, so keep the name the same when you update.

The first build takes a few minutes. Then open <http://localhost:3000> on that
computer, or `http://<its address>:3000` from another one on your network.
The first visit shows **Set up datum**: create the owner's account there.
On the empty home page that follows, **Start with a sample workspace** adds a
small business's hub (customers, deals and tasks) to look around in;
remove it in one step when you are done (from its Welcome page, or the
**Workspace** screen in the account menu).

`docker compose up -d` runs datum in the background and starts it again
after a restart of the computer. To see what it is doing:

```sh
docker compose logs datum
```

To stop it and start it again:

```sh
docker compose stop datum
docker compose start datum
```

### Settings

datum needs no settings to start. To change one, make a file named `.env`
in the `datum` folder (beside `compose.yml`), one setting per line, then run
`docker compose up -d` again. For example, behind HTTPS (next section):

```sh
DATUM_PORT=127.0.0.1:3000
DATUM_URL=https://datum.example.com
DATUM_TRUSTED_PROXIES=172.31.250.1
DATUM_TIME_ZONE=America/New_York
```

| Setting | What it does |
|---|---|
| `DATUM_PORT` | Where datum listens. `3000` by default, which anyone on your network can reach. `127.0.0.1:3000` takes visitors only from this computer: use it whenever a proxy or tunnel on this computer is in front, so nobody can get round it. When running datum alongside other self-hosted web apps on the same computer, pick a distinct port such as `3002` (`DATUM_PORT=3002` or `DATUM_PORT=127.0.0.1:3002`; or `PORT=3002` without Docker). |
| `DATUM_URL` | The address your team opens. Set it when datum is behind HTTPS: `https://...` makes datum use HTTPS only (it sends a visitor who arrived over plain HTTP to the HTTPS address, marks its cookies secure, and tells browsers to keep to HTTPS), serve only that host name, and take live updates only from that address. Leave it out on a home network over plain HTTP. |
| `DATUM_TRUSTED_PROXIES` | The address of the proxy or tunnel in front of datum, which datum then believes about each visitor's address. datum limits how often one address may try to sign in or send a public form, so behind a proxy it must know the visitor's real address, and must never believe anyone else who claims to say it. Leave it out when nothing is in front: datum then trusts nobody. Behind a proxy or tunnel on this computer it is `172.31.250.1` (below says why). It takes addresses and ranges, comma separated; `loopback` stands for this computer when datum runs without Docker. |
| `DATUM_TIME_ZONE` | The time zone a new workspace starts with, for every date and time it shows. After that an owner changes it in datum, on the Workspace screen. |
| `DATUM_DOCS_URL` | Where Help → Docs in the account menu goes: datum's own docs by default. Set it when your team keeps docs of its own. |
| `DATUM_MAX_UPLOAD_MB` | The largest file anyone may add, in megabytes: 25 by default. |
| `DATUM_API_RATE_LIMIT` | Requests a minute one API token may make: 600 by default. |
| `DATUM_WEBHOOK_ALLOW_PRIVATE_CIDRS` | Private address ranges every webhook may send to, comma separated, such as `100.64.0.0/10` for a receiver on Tailscale or `192.168.1.0/24` for one on your home network. Unset, a webhook reaches a private address only when an owner ticks **Allow private addresses** for it. |
| `DATUM_DISCOVERY` | `0` hides `/llms.txt` and `/.well-known/datum.json`, which tell anyone who asks that this is datum, and which version. On by default, so agents can find the API. |
| `DATUM_SUBNET` | The address range of datum's own Docker network, `172.31.250.0/24`. Change it only if it clashes with your network, and then `DATUM_TRUSTED_PROXIES` is its `.1`. |

## Putting it behind HTTPS

On a home network plain HTTP is fine. If datum will be reached from the
internet, put it behind HTTPS so passwords and data are encrypted on the
way. Two common ways, both run on the same computer as datum, and both set
up the same way in `.env`:

```sh
DATUM_PORT=127.0.0.1:3000
DATUM_URL=https://datum.example.com
DATUM_TRUSTED_PROXIES=172.31.250.1
```

- `DATUM_PORT=127.0.0.1:3000`: only programs on this computer reach datum,
  so every visitor comes through the proxy.
- `DATUM_TRUSTED_PROXIES=172.31.250.1`: a program on this computer reaches
  datum from the gateway of datum's own Docker network, `172.31.250.1`
  (`compose.yml` fixes the network's range so the address is known). datum
  believes that address, and only that one, about who the visitor is.

**A reverse proxy**, such as [Caddy](https://caddyserver.com), which gets and
renews a certificate by itself. Point a domain name at the computer, and in
Caddy's `Caddyfile`:

```
datum.example.com {
  reverse_proxy 127.0.0.1:3000
}
```

Caddy tells datum whether a visitor came over HTTPS; one who came over plain
HTTP is sent to the HTTPS address.

**A Cloudflare Tunnel**, which needs no open port on your router. Install
`cloudflared` on this computer as Cloudflare describes, and point the
tunnel's public host name at `http://localhost:3000`.

Run `docker compose up -d` after changing `.env`, then check it.

1. Open datum through the proxy once, then see the address datum saw:

   ```sh
   docker compose logs datum | grep "Started GET" | tail -n 1
   ```

   The line ends `for <your address> at ...`: the address of the computer
   you opened it from, not `172.31.250.1`. If it shows `172.31.250.1`, or
   another `172...` address, datum is not trusting the proxy: put that
   address in `DATUM_TRUSTED_PROXIES`. (On a Mac or Windows PC with Docker
   Desktop the proxy's address can differ, which this shows too.)

2. From another computer, try to pretend to be someone else:

   ```sh
   curl -H "X-Forwarded-For: 203.0.113.9" https://datum.example.com/session/new
   ```

   and run the `docker compose logs` line again: it shows that computer's
   real address, never `203.0.113.9`.

### Running alongside other self-hosted apps

When datum shares a server or developer machine with other self-hosted web
apps:

- **Use a distinct port.** Leave `DATUM_PORT` at `3000` for a standalone
  install, or set `DATUM_PORT=3002` (`DATUM_PORT=127.0.0.1:3002` behind a
  reverse proxy, or `PORT=3002` when running without Docker) so it does not
  clash with another app on port `3000`. datum uses its own session cookie
  name (`datum_sign_in`), so signing in on `localhost` does not sign you
  out of other apps on the same host.
- **Give each app its own subdomain and scope HSTS carefully.** Serve datum
  at its own subdomain (such as `datum.example.com`) rather than sharing a
  hostname with another app. When `DATUM_URL=https://...` is set, datum sends
  a `Strict-Transport-Security` (HSTS) header for its own host. Do not add
  `includeSubDomains` to a parent domain's HSTS policy in your reverse proxy
  unless every sibling subdomain is already served over HTTPS, or browsers
  will refuse plain HTTP connections to those subdomains.

## Where the data lives

Everything datum keeps is in one Docker volume, `datum-data` (Docker lists
it as `datum_datum-data`), mounted in the container at `/data`: the SQLite database files, every uploaded file,
and the secret key datum made on its first start (`/data/secret_key_base`).
The secret key protects sign-ins, links and webhook secrets; it is in every
backup, so keep backups somewhere private. Deleting the volume
(`docker compose down --volumes`) deletes the workspace.

## Backing up and restoring

`bin/datum backup` copies the whole workspace into one file while datum is
running, and `bin/datum restore` puts it back.
[Backup and restore](getting-started/backup.md) has the commands: taking a
backup, taking one every night, restoring, and moving to a new computer.

## Updating to a new version

Take a backup, fetch the new version, build it and start it.
[Updating](getting-started/updating.md) has the commands. Going back has its
[own steps](getting-started/updating.md#going-back): never start an older
version on updated data.

### Going back to 0.4.0 or earlier

Do not go back further than 0.5.0 unless you must. If you must, follow
[the steps for it](getting-started/updating.md#going-back-to-040-or-earlier),
which have one more command before datum starts.

## When the disk is full

datum keeps working for reading, but cannot save a change: it says "The disk
datum stores its data on is full. Free some space; nothing was lost.", and
owners see the same at the top of every page. Nothing already saved is lost.
Free some space on the disk Docker keeps its volumes on (old backups copied
elsewhere and then deleted, `docker system prune` for old images), and
changes save again at once. `df -h` shows how full each disk is.

## A lost owner password

datum sends no email, so a forgotten password is reset by another owner's
reset link (Members). When the only owner is locked out, set a new password
from the command line. It asks for the new password without showing it as
you type, and signs that member out everywhere:

```sh
docker compose exec datum bin/datum member password --email you@example.com
```

Other commands work the same way: `docker compose exec datum bin/datum help`
lists them.
