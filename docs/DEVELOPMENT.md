# Developing datum

How to run datum from source, change it and prove the change. To run it for
a team, use Docker instead: [INSTALL.md](INSTALL.md). `scripts/accept.sh`
runs the commands that set datum up, start it and check it:
`bin/setup --skip-server` first; `bin/dev`, with `PORT` and a new
`DATUM_DATA` folder, for each server it starts; then the gate below. `bin/datum demo` is run on a scratch database by
`test/integration/bin_datum_demo_test.rb`.

## What you need

- **Ruby** at the version in `.ruby-version` (3.4; any 3.4 release works).
  Use your system's Ruby, or a version manager such as mise, rbenv or asdf.
- **libvips**, for image previews in page bodies and attachment fields:
  `sudo apt-get install libvips` on Debian or Ubuntu, `brew install vips` on
  macOS. Without it datum runs and shows no image previews: a file keeps its
  name and its download, and a preview's address answers 404. (The Docker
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
taken while rows are written, restored onto a second server. It is meant to
stay quick on an idle machine.

`scripts/docker-check.sh` builds the Docker image and runs the commands in
[Install](INSTALL.md), [Backup and restore](getting-started/backup.md) and
[Updating](getting-started/updating.md) against it. It takes a few minutes,
so it runs by hand and in CI's manually dispatched Docker job, not in the
acceptance.

### System tests that hold under load

A system test drives a real Chrome against a real server, and on a busy
machine both run late. A test that passes alone and fails beside other work
has a race: it acted before the page had done what it waited for, or the app
let two things cross. Find which before changing anything.

- **Reproduce it under contention.** Run the one test 20 to 30 times in its
  own data folder (`DATUM_DATA=$(mktemp -d)`), with other work on the
  machine; `AGENTS.md` has the loop. Count the failures, and keep the
  screenshot Capybara saves in `tmp/screenshots/`: it shows what was on
  screen, which is often not what the test thought it clicked.
- **Wait on the thing itself, never on time.** No `sleep`. Capybara's
  `assert_selector`, `assert_text` and `assert_field` wait up to
  `Capybara.default_max_wait_time` (10 seconds here, for a slow runner).
  For what the page does not show, wait on a state it exposes:
  `[data-live=connected]` before another member changes something the test
  expects to see arrive; a board's or calendar's `data-reads`, which counts
  each read drawn, before and after a change made elsewhere; a row page's
  save status (`[data-row-form-target=status]`, "Saved") before the next
  step. `settled { ... }` (in `ApplicationSystemTestCase`) waits until a
  block is true, for layout after `viewport`; `wait_for { ... }` in a test
  file does the same and then asserts, for what the database holds.
- **A record written is not a page finished.** The database has the value
  as soon as the request is handled; the page still reads the row again and
  draws it after that. Wait for the page, not the record, before the next
  step.
- **Pin a race the app had.** When two things in the app can cross (a save
  and a read already on its way), hold one of them in the test so they
  always cross, and assert what the member must see. `RowAutosaveTest`
  holds the row page's read with a wrapped `window.fetch` until the member
  has acted, then lets it go (#106). A test like that fails every time
  before the fix, not one time in ten.
- **Raise a limit only with a measurement.** A wait that is too short for a
  loaded runner is the last thing to suspect, and the measurement goes in
  the commit.
- **Pass on Linux and on a Mac.** CI is Linux; the acceptance also runs on
  macOS, where Chrome differs in three ways a test can trip on: a key's name
  is the Mac's ("Cmd", so ask the page with `mac_page?` instead of expecting
  "Ctrl"); a down arrow on a `<select>` opens its popup, so pick an option by
  typing its first letters; and the mouse can hover, so a control that shows
  on hover (a row's open button) is hovered first, as a person would. To test
  what a Mac sees on any machine, `reported_platform(:mac)` before the visit.

The whole system suite takes 12 to 15 minutes on CI's Linux runner and longer on
the Mac, so CI runs two jobs on each: `linux (1)` and `linux (2)`, `macos (1)` and
`macos (2)`. Each runs half of the system test files and all the rest, and ends
"accept: PASS (half 1 of 2 of the system tests)", or 2. Both must pass. The check
`linux`, which `main` requires, passes only when both Linux jobs have.
`SYSTEM_HALF=1 bash scripts/accept.sh` does the same on your machine. `scripts/accept.sh` prints
how long the system tests took, and stops them after 1,200 seconds. On a machine running other
suites it can take several times that, so run the files you changed, one at
a time, and leave the whole suite to CI.

## Where things are

`AGENTS.md` has the commands and the conventions. `CONTEXT.md` holds the words to use, `docs/PLAN.md` the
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
<https://lipfordutch.com/datum/docs/> is built from the latest published
release, so a change to the docs shows there with the next release. The
documents for people building datum, this one included, are not on the site:
`exclude_docs` in `mkdocs.yml` lists them. The changelog page is filled from
`CHANGELOG.md` by `docs/_hooks/changelog.py`, released versions only.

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
