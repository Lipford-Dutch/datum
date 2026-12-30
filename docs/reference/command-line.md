# Command line

`bin/datum` is datum's command line. Its commands are of two kinds: the
[local ones](#local-commands), for whoever looks after the computer datum runs
on, and the [remote ones](#remote-commands), which reach any datum through its
API with an agent's token.

## Local commands

These work on the workspace directly, with no sign-in: anyone who can run
them has full control, so keep that computer's accounts to the people who
should.

With Docker, run each command inside the container, from the `datum`
folder:

```sh
docker compose exec datum bin/datum help
```

From source, run `bin/datum` in the datum folder. It uses `DATUM_DATA` if
set (see [Settings](settings.md#environment-variables)).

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
bin/datum restore DIR [--replace] [--keep-connections]
bin/datum restore - [--replace] [--keep-connections] < backup.tar
bin/datum restore --undo
```

Puts a backup back into an empty data folder, checks every file against the
backup's checksums, and brings the databases up to date. `--replace`
deletes what is there first, and `--keep-connections` leaves active webhooks
and rules' webhook calls on. With `-` it reads a tar archive from standard
input. Stop datum before restoring.

`restore --undo` puts back the data from before a restore that was stopped
part way. See
[If a restore was stopped part way](../getting-started/backup.md#if-a-restore-was-stopped-part-way).

### help

```sh
bin/datum help
```

Lists the commands.

## Remote commands

Except for `mcp --local`, these need no database: they call the [REST API](../API.md) as an
[agent](../agents/index.md), so they do what its token may. Save the address
and the token once as a **profile**, or give `--url` and `--token`, or set
`DATUM_URL` and `DATUM_TOKEN`:

```sh
bin/datum auth login --url https://datum.example.com   # asks for the token
bin/datum pages list
```

| Command | Does |
|---|---|
| `auth login --url URL [--name NAME] [--verify]` | Saves a profile (`default` unless named); the token is asked for, or read from standard input. `--verify` tries it first |
| `auth list`, `auth use NAME`, `auth remove NAME` | List the profiles (as JSON with `--json`), choose the default one, delete one |
| `auth status` | Checks that the token works |
| `pages list [--parent ID] [--limit N] [--offset N]` | Lists the pages the agent may see |
| `pages read ID`, `pages trash ID` | Reads a page, or moves it to the trash |
| `pages create --title T [--kind KIND] [--parent ID]` | Adds a page or a table |
| `pages update ID [--title T] [--parent ID]` | Renames or moves a page (`--parent top` for the top level) |
| `pages body ID (--markdown TEXT, --html TEXT or --file PATH) [--version N]` | Writes a page's body |
| `tables read ID` | Reads a table with its fields and views |
| `rows list TABLE [--view ID] [--filter JSON] [--sort SPEC] [--limit N] [--offset N]` | Lists a table's rows |
| `rows read ID`, `rows trash ID` | Reads a row, or moves it to the trash |
| `rows create TABLE --values JSON` | Adds a row |
| `rows update ID --values JSON [--version V]` | Changes a row |
| `views read ID`, `views export ID` | Reads a view, or writes it as CSV |
| `views board ID`, `views calendar ID --from DATE --to DATE` | Reads a board's columns, or a calendar's rows |
| `search QUERY [--group GROUP] [--limit N] [--offset N]` | Searches pages and rows |
| `events [--after ID] [--generation TEXT] [--kind KINDS] [--table ID] [--limit N]` | Reads the workspace's events. To go on from the last answer, give `--after` its `next_after` and `--generation` its `generation`. After a restore the events then start over, and the answer says so (see [the events feed](../API.md#get-apiv1events)) |
| `api METHOD PATH [--data JSON] [--query K=V]` | Makes any API request. An answer that is not JSON, such as CSV, is printed as it came |
| `mcp` | Runs an [MCP](../agents/mcp.md) server on standard input and output. `mcp --local --agent NAME` acts as that agent with no token: it loads Rails and opens the database, so run it where datum runs |

`--profile NAME` uses a saved profile other than the default one. What the API
answers is printed as JSON, except a view's CSV and other answers that are not
JSON. The `auth` commands print plain text, apart from `auth status` and
`auth list --json`.

## Other commands

These come with Rails, which datum is built on:

| Command | Does |
|---|---|
| `bin/rails search:rebuild` | Builds the [search](../guide/search.md) index again, to repair it. With Docker: `docker compose exec datum bin/rails search:rebuild` |
| `bin/setup` | From source: installs the gems, prepares the databases and starts the server (`--skip-server` to only prepare) |
| `bin/dev` | From source: starts the server (`PORT=3001 bin/dev` for another port) |
| `bin/icons` | For developers: makes the app's icons from its design tokens (needs `rsvg-convert`) |

The developers' own checks (`bin/rails test`, `scripts/accept.sh` and
others) are in [Development](https://github.com/Lipford-Dutch/datum/blob/main/docs/DEVELOPMENT.md).
