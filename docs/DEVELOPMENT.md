# Developing datum

How to run datum from source, change it and prove the change. To run it for
a team, use Docker instead: [INSTALL.md](INSTALL.md). Every command here is
run by `scripts/accept.sh`: `bin/setup --skip-server` first; `bin/dev`, with
`PORT` and a new `DATUM_DATA` folder, for each server it starts; then the
gate below. `bin/datum demo` is run on a scratch database by
`test/integration/bin_datum_demo_test.rb`.

## What you need

- **Ruby** at the version in `.ruby-version` (3.4; any 3.4 release works).
  Use your system's Ruby, or a version manager such as mise, rbenv or asdf.
- **libvips**, for image previews in page bodies and attachment fields:
  `sudo apt-get install libvips` on Debian or Ubuntu, `brew install vips` on
  macOS. Without it datum runs, but an image cannot be previewed. (The Docker
  image has it.)
- **Chrome or Chromium** with its driver, for the system tests. When
  `/usr/bin/chromium` and `/usr/bin/chromedriver` exist the acceptance uses
  them; otherwise Selenium finds Chrome. `CHROME_BIN` and
  `CHROMEDRIVER_PATH` name others.
- Nothing else: SQLite comes with the `sqlite3` gem, and there is no Node,
  no Redis and no other server. The stack is Rails 8.1 the way it ships
  (`PLAN.md` §4).

## Set up and run

```sh
bin/setup
```

installs the gems, prepares the databases and starts the development server
on <http://localhost:3000>. `bin/setup --skip-server` does the same without
starting it. After that:

```sh
bin/dev
```

starts the server again, first preparing the databases of the data folder
it is pointed at (`PORT=3001 bin/dev` for another port). The first visit
sets up the owner; `bin/datum demo` adds the sample workspace from the
command line.

Data lives in `storage/` unless `DATUM_DATA` names another folder: every
SQLite database (development, test) and every stored file go there, so
`DATUM_DATA=$(mktemp -d) bin/dev` runs on a scratch workspace.

## The gate

```sh
bin/rubocop                 # style
bin/brakeman --no-pager     # security scan
bin/rails test              # unit and integration tests
bin/rails test:system       # system tests in headless Chrome
bash scripts/accept.sh      # all of it, then live checks: ends "accept: PASS"
```

`scripts/accept.sh` is what CI and the maintainers run on every pull
request, on Linux (and on macOS by hand). It runs the gate, then starts the
app on a free port with scratch data and works through it with `curl` the
way a member, the public and an agent would, ending with the v1
walk-through: the sample workspace built through the API, and a backup
taken while rows are written, restored onto a second server. It stays under
four minutes; keep it there (`AGENTS.md`).

`scripts/docker-check.sh` builds the Docker image and runs the commands in
`INSTALL.md` against it. It takes a few minutes, so it runs by hand and in
CI's manually dispatched Docker job, not in the acceptance.

## Where things are

`AGENTS.md` is the map: the commands, the conventions, and what each
milestone added. `CONTEXT.md` holds the words to use, `docs/PLAN.md` the
decisions and the architecture, `docs/API.md` the API.

## Docs

The documentation site is built from the Markdown in `docs/` with MkDocs
and the Material theme (`mkdocs.yml`). To preview it while you write:

```sh
python3 -m venv .venv && . .venv/bin/activate
pip install -r docs/requirements.txt && mkdocs serve
```

then open <http://127.0.0.1:8000/datum/docs/>. `mkdocs build --strict` must pass,
with no broken links or missing pages; the `docs` workflow runs it on every
pull request that touches the docs. The site at
<https://lipfordutch.com/datum/docs/> is rebuilt from `main`. `PLAN.md`,
`RESEARCH.md` and `SPEC.md` are built but left out of the navigation.

The screenshots in `docs/assets/screens/` are made by a script, from the
sample workspace:

```sh
script/screenshots               # all of them
script/screenshots deals-board   # only the ones named
```

It starts datum on a free port with a throwaway data folder, adds an owner,
two editors and the sample workspace, signs in with headless Chrome (the
Selenium the system tests use) and saves each page at 1440x900, and the
board at a phone's 390x844, in the light theme. It makes each PNG smaller
with `pngquant` or `oxipng` when one is installed, else with libvips's
palette PNG. Run it again after a change to how a page looks, look at every
picture before committing, and keep each under about 250 KB.
