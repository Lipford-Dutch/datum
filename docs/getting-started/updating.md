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

To go back to the version you had:

1. Check out the earlier version with `git checkout <its tag or commit>`.
2. Build and start it: `docker compose up -d --build`.
3. [Restore](backup.md#restoring) the backup you took before updating. It puts
   the data back as it was before the update.

!!! warning "Going back from 0.3 to 0.2"
    To go back to a 0.2 version with the data you have now, rather than
    by restoring the backup from before the update, first run
    `bin/rails db:rollback` while 0.3 is still installed (with Docker:
    `docker compose exec datum bin/rails db:rollback`). It switches every
    view's public link off. Without it, 0.2 would treat those links as
    whole-table links.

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
