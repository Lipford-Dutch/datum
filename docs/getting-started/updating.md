# Updating

datum brings its databases up to date by itself when a new version starts.
Your data stays where it is. Take a backup first, so you can go back.

For the desktop app, follow [Updating the app](../DESKTOP.md#updating-the-app)
instead. When a team shares a datum on a server, update the server with the
steps here.

## With Docker

In the `datum` folder (the one with `compose.yml`):

```sh
mkdir -p backups
(umask 077 && docker compose exec -T datum bin/datum backup - > backups/datum-$(date +%Y-%m-%d-%H%M%S).tar)
```

These lines take a [backup](backup.md). Then ask GitHub which release is the
latest, and switch to that one.

If you used to update with `git pull`, your copy may be newer than the latest
release. Check before switching so you never start an older version on
updated data.

```sh
git fetch --tags
release=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/datum/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p') && printf '%s\n' "$release"
git rev-list --count "refs/tags/$release..HEAD"
```

The second line prints the release name. If it prints nothing, check your
connection and try again. Stop if any command reports an error.

- **0**: go ahead with the update.
- **Any higher number**: your copy has changes the release does not include,
  so wait for the next release.

Continue in the same terminal so Git uses the release you just checked.

```sh
git checkout "$release"
```

Last, build the new version and start it in place of the old one:

```sh
docker compose up -d --build
```

The rebuild does not touch the `datum-data` volume, where your data lives.

**If you downloaded a zip file**, take the backup, then download **Source code
(zip)** from the
[latest release](https://github.com/Lipford-Dutch/datum/releases/latest) and
unpack it. Copy your `backups` folder into it, and your `.env` and
`compose.override.yml` files if you made them. Rename the old folder, for
example to `datum-old`, give the new one the old name and place, and run
`docker compose up -d --build` in it. With another folder name, Docker starts
with an empty workspace. Keep the old folder until the new one runs.

## Going back

Going back to 0.4.0 or earlier has [steps of its own](#going-back-to-040-or-earlier).
Do not use the ones here for it.

To go back to the version you had, stop datum and
[restore](backup.md#restoring) the backup from before the update **before**
you start the earlier version. Never start an older version on updated data.
In this order, with the version you had and your own backup's file:

```sh
docker compose stop datum
git checkout v0.7.1
docker compose build
docker compose run --rm -T datum bin/datum restore - --replace < backups/datum-2026-11-30-020000.tar
docker compose up -d
```

This puts the data back as it was before the update. As after any restore,
webhooks start paused.

**Rules that call a webhook** are not held by 0.6.0 or earlier: they call as
soon as datum starts. To switch them off first, run this after the `restore`
line and before `docker compose up -d`:

```sh
docker compose run --rm -T datum bin/rails runner 'Rule.switched_on.where(action: "webhook").each { it.switch_off!("Switched off after a restore.") }; Delivery.where(webhook_id: nil, state: %w[pending sending]).update_all(state: "stopped")'
```

Switch each one on again on its page, when this install should call its URL.

From source: stop datum, `git checkout` the earlier version, run
`bundle install`, then `bin/datum restore <folder> --replace`, then the `bin/rails runner`
command above without `docker compose run --rm -T datum`, and only then
`bin/setup --skip-server` and `bin/dev`.

### Going back to 0.4.0 or earlier

Do not go back further than 0.5.0 unless you must. If you must, use these
steps instead, with one more command before datum starts, so that nobody stays
signed in from before:

```sh
docker compose stop datum
git checkout v0.4.0
docker compose build
docker compose run --rm -T datum bin/datum restore - --replace < backups/datum-2026-11-30-020000.tar
docker compose run --rm -T datum bin/rails runner 'Session.delete_all; Member.people.first.sessions.create!(id: 2**40 + rand(2**40)).destroy'
docker compose up -d
```

Everyone signs in again, agents keep their tokens, and webhooks start paused.
Rules that call a webhook do not: they call as soon as datum starts, unless
you run the command for them [above](#going-back) before
`docker compose up -d`.
If you already started it without the `bin/rails runner` command, run that
command now, then `docker compose restart datum`.

From source, stop datum first, then:

```sh
git checkout v0.4.0
bundle install
bin/datum restore <folder> --replace
bin/rails runner 'Session.delete_all; Member.people.first.sessions.create!(id: 2**40 + rand(2**40)).destroy'
bin/setup --skip-server
bin/dev
```

## From source

If you run datum from source (see [Development](https://github.com/Lipford-Dutch/datum/blob/main/docs/DEVELOPMENT.md)), stop
it, back up with `bin/datum backup <folder>`, then:

1. Check your copy and switch to the latest release with the `git` steps
   [above](#with-docker).
2. In the same folder, run:

    ```sh
    bin/setup --skip-server
    bin/dev
    ```

`bin/setup` installs any new gems and brings the databases up to date.

## What changed

Each version's changes are in the [changelog](../reference/changelog.md).
Until version 1.0, a new minor version may change how an earlier one worked.
