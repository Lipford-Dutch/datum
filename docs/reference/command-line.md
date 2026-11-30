# Command line

`bin/datum` is datum's command line, for whoever looks after the computer it
runs on. It works on the workspace directly, with no sign-in: anyone who can
run it has full control, so keep that computer's accounts to the people who
should.

With Docker, run each command inside the container, from the `datum`
folder:

```sh
docker compose exec datum bin/datum help
```

From source, run `bin/datum` in the datum folder. It uses `DATUM_DATA` if
set (see [Settings](settings.md#environment-variables)).

## Commands

### version

```sh
bin/datum version
```

Prints datum's version.

### member add

```sh
bin/datum member add --name "Sam Lee" --email sam@example.com --role owner
```

Adds a person with a role (`owner`, `editor` or `viewer`). It reads the
password from standard input; typed at a terminal, it is not shown. Use it
to make the first owner without the browser, or to add someone in a script.

### member password

```sh
bin/datum member password --email sam@example.com
```

Sets a new password for a member, read from standard input, and signs them
out everywhere. This is how the only owner gets back in after losing their
password (see [A lost owner password](../INSTALL.md#a-lost-owner-password)).

### agent add

```sh
bin/datum agent add --name "Sync bot" --owner sam@example.com --role editor [--token-name T]
```

Adds an [agent](../agents/index.md) for a person (`--owner`, their email),
with a role up to theirs, makes it a token and prints the token. The token is
shown only here, once.

### demo

```sh
bin/datum demo [--owner EMAIL]
bin/datum demo remove [--owner EMAIL] [--delete-added-rows] [--delete-links]
```

`demo` adds the [sample workspace](../getting-started/first-run.md#the-sample-workspace),
a small-business hub, as the owner given (or the first owner). `demo remove`
deletes it for good. If members added rows to the sample's tables, or link
fields that point into it, it stays until you add `--delete-added-rows` or
`--delete-links`, the same ticks the app asks for.

### backup

```sh
bin/datum backup DIR
bin/datum backup - > backup.tar
```

Copies every database and stored file into `DIR` (a new or empty folder),
safely while datum is running. With `-` it writes a tar archive to standard
output instead. See [Backup and restore](../getting-started/backup.md).

### restore

```sh
bin/datum restore DIR [--replace]
bin/datum restore - [--replace] < backup.tar
```

Puts a backup back into an empty data folder, checks every file against the
backup's checksums, and brings the databases up to date. `--replace`
deletes what is there first. With `-` it reads a tar archive from standard
input. Stop datum before restoring.

### help

```sh
bin/datum help
```

Lists the commands.

## Other commands

These come with Rails, which datum is built on:

| Command | Does |
|---|---|
| `bin/rails search:rebuild` | Builds the [search](../guide/search.md) index again, to repair it. With Docker: `docker compose exec datum bin/rails search:rebuild` |
| `bin/setup` | From source: installs the gems, prepares the databases and starts the server (`--skip-server` to only prepare) |
| `bin/dev` | From source: starts the server (`PORT=3001 bin/dev` for another port) |
| `bin/icons` | For developers: makes the app's icons from its design tokens (needs `rsvg-convert`) |

The developers' own checks (`bin/rails test`, `scripts/accept.sh` and
others) are in [Development](../DEVELOPMENT.md).
