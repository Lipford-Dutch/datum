# Backup and restore

A backup is one file holding the whole workspace: every database, every
uploaded file, and the secret key that keeps sign-ins and links working.
Restoring it brings everything back as it was; everyone signs in again.

!!! tip "Using the desktop app?"
    For a **Local Workspace** in the desktop app, follow
    [Backing up Local Workspace](../DESKTOP.md#backing-up-local-workspace).
    The commands on this page are for a datum on a server.

!!! warning "Keep backups private"
    A backup holds all your data and the install's secret key. Anyone with
    the file has the workspace. Store it where only you can read it, and
    copy it off the computer datum runs on: a backup on the same disk does
    not survive that disk.

Backup and restore are the **owner's** job. Editors and viewers cannot take
a backup.

## Taking a backup

### In the app

An owner opens the **Account menu** (top right), presses **Export**, then
**Download a backup**. datum makes the backup in the background, while it goes
on running, and shows a
one-time download link once, with a **Download** button beside it: it opens the file when it is ready, works
once, and expires after 24 hours. The file is a `.tar`, the same as
`bin/datum backup -` writes, and restores the same way.

### From the command line

`bin/datum backup` copies everything while datum is running and in use. It
writes a manifest of checksums, so a restore can tell if a file is missing
or damaged.

With Docker, in the `datum` folder:

```sh
mkdir -p backups
(umask 077 && docker compose exec -T datum bin/datum backup - > backups/datum-$(date +%Y-%m-%d-%H%M%S).tar)
```

Each backup is a file named for the day and time it was taken, so taking
two on one day is fine. Your own shell writes it, so it belongs to you, and
`umask 077` makes it readable by you alone.

From source, give it an empty or new folder instead:

```sh
bin/datum backup ~/datum-backups/2026-11-30
```

### Every night

On Linux or macOS, run `crontab -e` and add this line (with the path to your
`datum` folder). It backs up at 2 in the morning:

```
0 2 * * * cd /home/you/datum && umask 077 && docker compose exec -T datum bin/datum backup - > backups/datum-$(date +\%Y-\%m-\%d-\%H\%M\%S).tar
```

Old backups are not deleted for you. Move or delete them now and then.

A backup made while a restore runs stops with a message and exits with an
error. Make it again once the restore is over.

If a backup made in the app fails, the reason is in datum's log:
`docker compose logs datum`.

A backup that was stopped part way can leave a `backup-staging` folder in the
data folder. The next backup removes it; a restore leaves it there.

## Restoring

A restore checks every file against the backup's checksums first, and
changes nothing if one is missing or damaged. A backup from an older version
of datum is brought up to date as it is restored. Everyone is signed out,
and signs in again with the password they had when the backup was made.
Agents keep their tokens: the backup brings the secret key with it.

Stop datum, restore, and start it again:

```sh
docker compose stop datum
docker compose run --rm -T datum bin/datum restore - --replace < backups/datum-2026-11-30-020000.tar
docker compose start datum
```

`--replace` deletes the data that is there now before putting the backup
in, so back that up first, with the command above, while datum still runs.
Without it, the restore refuses to write over an install that already
has data.

A restore also stops datum calling other programs until you
[turn that back on](#turning-webhooks-and-rules-calls-back-on). If you are
restoring the live install and want it left on, add `--keep-connections`.

One restore runs at a time. A second one started meanwhile says that another
is running, and changes nothing. If a restore says that the data folder cannot
be locked, let the user datum runs as write to the file `.restore-lock` in it.

If the restore says that the databases could not be brought up to date, keep
datum stopped and see why with this command. Start datum once it succeeds:

```sh
docker compose run --rm datum bin/rails db:prepare
```

### Turning webhooks and rules' calls back on

After a restore nothing is sent to other programs until you say so, since the
copy may not be the install that should send:

- **Webhooks** are paused. Open each one under **Account**, **Webhooks**, and
  press **Switch on**.
- **Rules that call a webhook** have their calls held, the ones that are
  switched off too. Other rules go on as before. The restore says how many it
  held. Open the rule and press **Turn calls back on**. Saving the rule, or
  switching it on, does not do it.

A rule you make after the restore is not held: a new rule with the same URL
calls it at once.

Calls that were waiting when the backup was made are stopped, not sent later.
To leave everything on, add `--keep-connections` to the `restore` line.

### If a restore was stopped part way

If the computer goes off during a restore, datum may not start, and says that
a restore was stopped before it finished. Put back the data from before the
restore:

```sh
docker compose stop datum
docker compose run --rm datum bin/datum restore --undo
```

Then restore again, or start datum as it was. Your backup file is not touched.
Anything put in the data folder after the restore stopped is set aside, and the
command says where. So is the restored copy, if any of it was already in place.

A restore sends the restored data to the disk before it deletes the data from
before. After a power cut, start datum: if the restore had not finished, it
says so, and the command above puts the old data back.

Windows does less: it has no way to do this for a folder, only for the files in
it. On a Mac, a disk that does not take a Mac's order for this, as some network
disks do not, may keep the last of it in its own memory for a while.

This was tested with simulated power cuts, one after every step of a restore,
on Linux with ext4, xfs and btrfs disks. It was not tested with a real power
cut, on a Mac's disk, on Windows, or with a drive that says it has written
something when it has not.

If a restore says that the disk did not confirm the last step, the restore is
done, and the data from before is still in the folder it names. Check the disk.
Delete that folder once datum works and you do not need it. If it also says that
the backup could not be restored, the data from before is back in place, and the
folder holds only what the restore copied.

If the command says that it changed nothing, keep the whole data folder as it
is, and restore your backup into a new, empty one. With Docker the data folder
is a volume, so give datum a new volume:

1. In the `datum` folder, make a file named `compose.override.yml` with these
   lines. If you already have that file, add them to it:

    ```yaml
    volumes:
      datum-data:
        name: datum-data-2
    ```

2. Restore your backup, without `--replace`:

    ```sh
    docker compose run --rm -T datum bin/datum restore - < backups/datum-2026-11-30-020000.tar
    ```

3. Start datum with `up`, not `start`, so that it uses the new volume:

    ```sh
    docker compose up -d
    ```

Keep `compose.override.yml`: without it, datum goes back to the old volume. The
old volume stays as it was, under its old name in `docker volume ls`.

A stopped restore can also leave copies in `restore-staging` in the data
folder. datum does not use them. It names them when it starts, and at the next
backup or restore, and never deletes them itself. When no restore is running
and you need nothing in there, delete the folder:

```sh
docker compose run --rm datum rm -r /data/restore-staging
```

### On a new computer

1. Fetch the latest release of datum and build it, but do not start it yet:

    ```sh
    git clone --branch "$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/Lipford-Dutch/datum/releases/latest | sed -n 's|^.*/releases/tag/\(v[0-9][0-9.]*\)$|\1|p')" https://github.com/Lipford-Dutch/datum.git
    cd datum
    docker compose build
    ```

2. Copy your `backups` folder over.
3. Run the `restore` line above **without** `--replace`.
4. Start it: `docker compose up -d`.

If you still have the `datum` folder but deleted its volume
(`docker compose down --volumes`), do steps 3 and 4 there, without starting
datum first.

## Backup or export?

These are different things:

| | Backup | [Export the workspace](../guide/import-export.md#exporting-the-whole-workspace) |
|---|---|---|
| What it is for | Getting datum back after a dead disk or a bad update | Taking your data out of datum, to read or use elsewhere |
| What it holds | Everything, exactly, with the secret key | Pages as HTML and Markdown, tables as CSV, a manifest |
| Can it be loaded back? | Yes, with `bin/datum restore` | No |
| Who can make one | Owners, in the app, or whoever runs commands on the computer datum runs on | Owners, in the app |

Restoring is not in the app: it replaces everything, so it is a command,
run by an owner (or whoever looks after the computer) with datum stopped.
