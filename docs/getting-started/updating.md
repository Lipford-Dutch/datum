# Updating

datum brings its databases up to date by itself when a new version starts.
Your data stays where it is. Take a backup first, so you can go back.

## With Docker

In the `datum` folder (the one with `compose.yml`):

```sh
mkdir -p backups
(umask 077 && docker compose exec -T datum bin/datum backup - > backups/datum-$(date +%Y-%m-%d-%H%M%S).tar)
git pull
docker compose up -d --build
```

The first line takes a [backup](backup.md). `git pull` fetches the new
version, and `docker compose up -d --build` builds it and starts it in place
of the old one. The rebuild does not touch the `datum-data` volume, where
your data lives.

## Going back

To go back to the version you had, stop datum and
[restore](backup.md#restoring) the backup from before the update **before**
you start the earlier version. Never start an older version on updated data.
In this order, with the version you had and your own backup's file:

```sh
docker compose stop datum
git checkout v0.5.0
docker compose build
docker compose run --rm -T datum bin/datum restore - --replace < backups/datum-2026-11-30-020000.tar
docker compose up -d
```

This puts the data back as it was before the update. As after any restore,
webhooks start paused. From source: stop datum, `git checkout` the earlier
version, run `bundle install`, then `bin/datum restore <folder> --replace`,
and only then `bin/setup --skip-server` and `bin/dev`.

## From source

If you run datum from source (see [Development](../DEVELOPMENT.md)), stop
it, back up with `bin/datum backup <folder>`, then:

```sh
git pull
bin/setup --skip-server
bin/dev
```

`bin/setup` installs any new gems and brings the databases up to date.

## What changed

Each version's changes are in the [changelog](../reference/changelog.md).
Until version 1.0, a new minor version may change how an earlier one worked.
