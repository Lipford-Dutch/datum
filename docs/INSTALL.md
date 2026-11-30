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
- **Git**, to fetch datum and later updates (or download it from GitHub as a
  zip file).
- About 1 GB of memory and a few GB of disk to start with. Your data and
  files grow from there.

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

Fetch datum and start it:

```sh
git clone https://github.com/Lipford-Dutch/datum.git
cd datum
docker compose up -d --build
```

The first build takes a few minutes. Then open <http://localhost:3000> on that
computer, or `http://<its address>:3000` from another one on your network.
The first visit shows **Set up datum**: create the owner's account there.
On the empty home page that follows, **Start with a sample workspace** adds a
small jobs tracker to look around in; remove it in one step when you are
done (from its Welcome page, or Members → Workspace).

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
`docker compose up -d` again:

```sh
DATUM_PORT=3000
DATUM_URL=https://datum.example.com
DATUM_TRUSTED_PROXIES=private
DATUM_TIME_ZONE=America/New_York
```

| Setting | What it does |
|---|---|
| `DATUM_PORT` | Where datum listens. `3000` by default. `127.0.0.1:3000` takes visitors only from this computer, for when a proxy on it passes them on (below). |
| `DATUM_URL` | The address your team opens. Set it when datum is behind HTTPS: `https://...` makes datum use HTTPS only (it sends plain HTTP to HTTPS, marks its cookies secure, and tells browsers to keep to HTTPS), serve only that host name, and take live updates only from that address. Leave it out on a home network over plain HTTP. |
| `DATUM_TRUSTED_PROXIES` | Who may tell datum a visitor's address. datum limits how often one address may try to sign in or send a public form, so it must know the real one. `loopback` (the default) trusts only programs on the same computer; `private` also trusts the private network ranges, which is what a proxy or tunnel in front of the container needs; or list addresses and ranges, such as `172.18.0.0/16`. `none` trusts nobody. |
| `DATUM_TIME_ZONE` | The time zone a new workspace starts with, for formulas that use today's date. After that an owner changes it in datum, under Members → Workspace. |

## Putting it behind HTTPS

On a home network plain HTTP is fine. If datum will be reached from the
internet, put it behind HTTPS so passwords and data are encrypted on the
way. Two common ways:

**A reverse proxy on the same computer**, such as [Caddy](https://caddyserver.com),
which gets and renews a certificate by itself. Point a domain name at the
computer, then in `.env`:

```sh
DATUM_PORT=127.0.0.1:3000
DATUM_URL=https://datum.example.com
DATUM_TRUSTED_PROXIES=private
```

and in Caddy's `Caddyfile`:

```
datum.example.com {
  reverse_proxy 127.0.0.1:3000
}
```

`127.0.0.1:3000` means only the proxy can reach datum, so nobody on the
network can get round it, and `private` lets datum believe the proxy about
each visitor's address. (Docker passes the proxy's connection on from a
private address.)

**A Cloudflare Tunnel**, which needs no open port on your router. Run
`cloudflared` as Cloudflare describes, pointing the tunnel's public host
name at `http://localhost:3000` (or at `http://datum:80` from a container in
the same compose project), and set:

```sh
DATUM_URL=https://datum.example.com
DATUM_TRUSTED_PROXIES=private
```

Either way, run `docker compose up -d` after changing `.env`.

## Where the data lives

Everything datum keeps is in one Docker volume, `datum-data` (Docker lists
it as `datum_datum-data`), mounted in the container at `/data`: the SQLite database files, every uploaded file,
and the secret key datum made on its first start (`/data/secret_key_base`).
The secret key protects sign-ins, links and webhook secrets; it is in every
backup, so keep backups somewhere private. Deleting the volume
(`docker compose down --volumes`) deletes the workspace.

## Backing up and restoring

`bin/datum backup` copies every database and stored file while datum is
running and being used, with a manifest of checksums. Make a folder for
backups beside `compose.yml` and take one:

```sh
mkdir -p backups
docker compose run --rm -v ./backups:/backups datum bin/datum backup /backups/$(date +%Y-%m-%d)
```

Each backup is a folder named for the day. Copy the `backups` folder to
another disk or computer from time to time: a backup on the same disk does
not survive the disk.

(On Linux, if the backup says it cannot write to `/backups`, the folder
belongs to a user datum is not: run `sudo chown 1000:1000 backups` once.)

**Nightly, with cron** (Linux and macOS): run `crontab -e` and add a line
that backs up at 2 in the morning, with the path to your `datum` folder:

```
0 2 * * * cd /home/you/datum && docker compose run --rm -T -v ./backups:/backups datum bin/datum backup /backups/$(date +\%Y-\%m-\%d)
```

**To restore** a backup, stop datum, restore, and start it again. The
restore checks every file against the backup's checksums first and changes
nothing if one is missing or damaged; `--replace` deletes the data that is
there now, so be sure. A backup from an older version of datum is brought up
to date as it is restored.

```sh
docker compose stop datum
docker compose run --rm -v ./backups:/backups datum bin/datum restore /backups/2026-11-30 --replace
docker compose start datum
```

## Updating to a new version

Back up first (above), then fetch the new version, build it and start it.
datum brings its databases up to date as it starts.

```sh
git pull
docker compose up -d --build
```

Your data stays in the volume, untouched by the rebuild. To go back, check
out the earlier version, build it, and restore the backup you took.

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
