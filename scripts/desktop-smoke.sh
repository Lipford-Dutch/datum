#!/usr/bin/env bash
# The desktop app's bundled server, started, used for one background job and
# stopped, the way the app does it (desktop/src-tauri/src/server.rs,
# configure_rails_cmd; main.rs, start_local). The release workflow runs it on
# every system after the Ruby runtime and the app are staged and before the
# installer is built, so no installer ships a server that cannot start or run
# jobs.
#
#   bash scripts/desktop-smoke.sh [resources dir]
#
# The resources dir holds ruby/ and app/ (default desktop/src-tauri/resources).
# Every file it writes goes to a scratch folder it removes. The resources are
# inside the installed app, and on macOS its signature covers them, so the smoke
# fails if any of them is added, changed or removed.
# Runs on Linux, macOS (bash 3.2) and Git Bash on Windows.
set -euo pipefail
# The step's own output, kept: bash 3.2 (macOS) runs the EXIT trap with the
# redirection of the command that failed still in place, and the trap that
# printed the server's log then appended it to itself until the disk filled.
exec 3>&1 4>&2

RES_DIR=$(cd "${1:-desktop/src-tauri/resources}" && pwd)
APP_DIR="$RES_DIR/app"
RUBY_DIR="$RES_DIR/ruby/bin"
WINDOWS=
case "$(uname -s)" in MINGW* | MSYS* | CYGWIN*) WINDOWS=1 ;; esac
if [ -n "$WINDOWS" ]; then RUBY="$RUBY_DIR/ruby.exe"; else RUBY="$RUBY_DIR/ruby"; fi
[ -x "$RUBY" ] || { echo "smoke: no bundled Ruby at $RUBY" >&2; exit 1; }
[ -f "$APP_DIR/bin/rails" ] || { echo "smoke: no bundled app at $APP_DIR" >&2; exit 1; }
LEFT=$(cd "$APP_DIR" && find tmp log storage -type f 2>/dev/null || true)
[ -z "$LEFT" ] || { echo "smoke: the app is packaged with files the build left:" $LEFT >&2; exit 1; }

# A path as the bundled Ruby reads it: Windows form under Git Bash.
native() { if [ -n "$WINDOWS" ]; then cygpath -w "$1"; else printf '%s\n' "$1"; fi; }

BASE="${RUNNER_TEMP:-${TMPDIR:-/tmp}}"
if [ -n "$WINDOWS" ]; then BASE=$(cygpath -u "$BASE"); fi
SCRATCH=$(mktemp -d "$BASE/datum-smoke.XXXXXX")
DATA="$SCRATCH/data"
TMP_DIR="$SCRATCH/tmp"
LOG="$SCRATCH/server.log"
RUNNER_OUT="$SCRATCH/runner.log"
mkdir -p "$DATA" "$TMP_DIR/bootsnap"
BEFORE="$SCRATCH/before.txt"
# An installed app has none of these that is empty.
(cd "$APP_DIR" && { find tmp log storage -mindepth 1 2>/dev/null || true; } | sort) > "$BEFORE"
# Each file's checksum, and the mode, path and link target of everything.
bundled() {
  (cd "$RES_DIR" && {
    find . -type f -exec cksum {} +
    find . -exec env LC_ALL=C ls -ldn {} + | awk '{ $1 = substr($1, 1, 10); $2 = $3 = $4 = $5 = $6 = $7 = $8 = ""; print }'
  } | LC_ALL=C sort)
}
bundled > "$SCRATCH/bundled-before.txt"

# The bundled Ruby runs with its own folder and the system's on PATH only, as
# on a computer that has never had Ruby, Homebrew or a compiler: a library it
# finds only on the build machine fails here (the app itself adds the user's
# PATH after its Ruby; this is stricter).
if [ -n "$WINDOWS" ]; then
  SYSROOT=$(cygpath -u "${SYSTEMROOT:-C:\\Windows}")
  RUN_PATH="$RUBY_DIR:$SYSROOT/System32:$SYSROOT:$SYSROOT/System32/Wbem"
else
  RUN_PATH="$RUBY_DIR:/usr/bin:/bin:/usr/sbin:/sbin"
fi
# Every command this script waits for has a deadline: it is stopped, and the
# smoke fails, when it overruns (no `timeout` on macOS). The command runs as
# its own process, so stopping it stops Ruby, not a subshell around it.
# The server's output is capped: past 50 MB something is looping, and a
# runner whose disk fills dies without a log (a macOS run did).
LOG_LIMIT=$((50 * 1024 * 1024))
log_overflow() {
  for out in "$LOG" "$RUNNER_OUT"; do
    if [ -f "$out" ] && [ "$(wc -c < "$out" | tr -d ' ')" -gt "$LOG_LIMIT" ]; then
      echo "smoke: $(basename "$out") passed 50 MB; stopped" >&2
      return 0
    fi
  done
  return 1
}

# A Ruby file run by rails runner, its output kept to a file: the smoke's own
# lines are shown, and the rest only if it fails.
run_script() {
  : > "$RUNNER_OUT"
  if ruby_within 300 bin/rails runner "$(native "$1")" > "$RUNNER_OUT" 2>&1; then
    grep -e '^smoke:' "$RUNNER_OUT" || true
  else
    echo "smoke: rails runner failed; its last 200 lines:"
    tail -n 200 "$RUNNER_OUT" | cut -c1-2000
    return 1
  fi
}

CHILD=
within() {
  limit=$1
  shift
  "$@" &
  CHILD=$!
  n=0
  while kill -0 "$CHILD" 2>/dev/null; do
    if log_overflow; then
      kill -9 "$CHILD" 2>/dev/null || true
      CHILD=
      return 1
    fi
    if [ "$n" -ge $((limit * 10)) ]; then
      echo "smoke: still running after $limit seconds, stopped: $*" >&2
      kill -9 "$CHILD" 2>/dev/null || true
      CHILD=
      return 1
    fi
    sleep 0.1
    n=$((n + 1))
  done
  code=0
  wait "$CHILD" || code=$?
  CHILD=
  return "$code"
}
ruby_within() {
  limit=$1
  shift
  within "$limit" env PATH="$RUN_PATH" "$RUBY" "$@"
}

free_port() { ruby_within 60 -rsocket -e 'puts TCPServer.open("127.0.0.1", 0) { |s| s.addr[1] }' | tr -d '\r'; }
PORT=$(free_port)
SECRET=$(ruby_within 60 -rsecurerandom -e 'puts SecureRandom.hex(64)' | tr -d '\r')

# configure_rails_cmd's environment, one for one (PATH as above).
export RAILS_ENV=production RACK_ENV=production DATUM_DESKTOP=1
export DATUM_DATA DATUM_URL="http://127.0.0.1:$PORT"
DATUM_DATA=$(native "$DATA")
export SECRET_KEY_BASE="$SECRET"
export SOLID_QUEUE_IN_PUMA=1 RAILS_SERVE_STATIC_FILES=true RAILS_LOG_TO_STDOUT=true
export PORT
export BUNDLE_GEMFILE BUNDLE_PATH BUNDLE_DEPLOYMENT=true BUNDLE_WITHOUT=development:test
BUNDLE_GEMFILE=$(native "$APP_DIR/Gemfile")
BUNDLE_PATH=$(native "$APP_DIR/vendor/bundle")
export TMPDIR TEMP TMP BOOTSNAP_CACHE_DIR PIDFILE
TMPDIR=$(native "$TMP_DIR"); TEMP="$TMPDIR"; TMP="$TMPDIR"
BOOTSNAP_CACHE_DIR=$(native "$TMP_DIR/bootsnap")
PIDFILE=$(native "$TMP_DIR/server.pid")
unset GEM_HOME GEM_PATH RUBYOPT

# On any exit: whatever it started is stopped, the server with every process
# it forked (its own process group outside Windows; the process tree there).
SERVER=
WINPID=
# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=
finish() {
  status=$?
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exec 1>&3 2>&4
  set +e
  trap - EXIT INT TERM
  if [ -n "$CHILD" ]; then kill -9 "$CHILD" 2>/dev/null || true; fi
  if [ -n "$SERVER" ]; then
    if [ -n "$WINDOWS" ]; then
      [ -z "$WINPID" ] || taskkill //PID "$WINPID" //T //F > /dev/null 2>&1 || true
      kill -9 "$SERVER" 2>/dev/null || true
    else
      kill -TERM -- "-$SERVER" 2>/dev/null || true
      sleep 2
      kill -KILL -- "-$SERVER" 2>/dev/null || true
    fi
  fi
  if [ "$status" -ne 0 ] && [ -f "$LOG" ]; then
    echo "smoke: the server's output ($(wc -c < "$LOG" | tr -d ' ') bytes), its last 200 lines:"
    tail -n 200 "$LOG" | cut -c1-2000
  fi
  (cd "$APP_DIR" && find tmp log storage -mindepth 1 2>/dev/null | sort) | comm -13 "$BEFORE" - |
    while IFS= read -r made; do rm -rf "${APP_DIR:?}/$made"; done
  rm -rf "$SCRATCH"
  exit "$status"
}
trap finish EXIT
trap 'exit 130' INT TERM

cd "$APP_DIR"
step() { echo "smoke: $*"; }
step "$(ruby_within 60 --version)"
step "Process.respond_to?(:fork): $(ruby_within 60 -e 'print Process.respond_to?(:fork)')"

step "db:prepare"
if ! ruby_within 300 bin/rails db:prepare >> "$LOG" 2>&1; then
  echo "smoke: db:prepare failed" >&2
  exit 1
fi

# start_local's command line; on Windows the control app it stops it with.
set -- -r bundler/setup -e "load Gem.bin_path('puma', 'puma')" -- \
  -C config/puma.rb -b "tcp://127.0.0.1:$PORT" -e production --pidfile "$PIDFILE"
if [ -n "$WINDOWS" ]; then
  CONTROL_PORT=$(free_port)
  TOKEN=$(ruby_within 60 -rsecurerandom -e 'puts SecureRandom.hex(24)' | tr -d '\r')
  set -- "$@" --control-url "tcp://127.0.0.1:$CONTROL_PORT" --control-token "$TOKEN"
fi
step "starting the server on port $PORT"
if [ -z "$WINDOWS" ]; then set -m; fi # its own process group, as the app gives it
PATH="$RUN_PATH" "$RUBY" "$@" >> "$LOG" 2>&1 &
SERVER=$!
set +m

# GET /up answers 200 within 120 seconds, while the server is still running.
up=
i=0
while [ "$i" -lt 240 ]; do
  kill -0 "$SERVER" 2>/dev/null || { echo "smoke: the server stopped during startup" >&2; exit 1; }
  if log_overflow; then exit 1; fi
  if [ "$(curl -s --max-time 5 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/up" || true)" = "200" ]; then up=1; break; fi
  sleep 0.5
  i=$((i + 1))
done
[ -n "$up" ] || { echo "smoke: GET /up did not answer 200 within 120 seconds" >&2; exit 1; }
step "GET /up answered 200"
WINPID=$(tr -d '\r\n' < "$TMP_DIR/server.pid" 2>/dev/null || true)

# One real job, enqueued from outside the server, finished by its workers.
# rails runner runs inside the executor, whose query cache would hide the
# worker's writes: every read here is uncached.
cat > "$SCRATCH/job.rb" <<'RUBY'
$stdout.sync = true
job = ResumeTasksJob.perform_later
id = job.provider_job_id or abort("smoke: the job was not enqueued")
puts "smoke: enqueued ResumeTasksJob as Solid Queue job #{id}"
deadline = Time.now + 90
loop do
  record = SolidQueue::Job.uncached { SolidQueue::Job.includes(:failed_execution).find(id) }
  abort "smoke: job #{id} failed: #{record.failed_execution.exception_class}: #{record.failed_execution.message}" if record.failed?
  break puts("smoke: job #{id} finished at #{record.finished_at.utc.iso8601}") if record.finished?
  abort "smoke: job #{id} did not finish within 90 seconds" if Time.now > deadline
  sleep 1
end
kinds = SolidQueue::Process.uncached { SolidQueue::Process.pluck(:kind) }
abort "smoke: no Solid Queue processes registered" if kinds.empty?
puts "smoke: Solid Queue processes: #{kinds.tally.map { |k, n| "#{k} x#{n}" }.join(", ")}"

# An export and a backup, which the workers write to a folder of their own.
member = Member.create!(name: "Smoke", email: "smoke@example.org", role: "owner", password: SecureRandom.hex)
exports = WorkspaceExport::KINDS.map { |kind| WorkspaceExport.start(member, kind: kind) }
deadline = Time.now + 90
until WorkspaceExport.uncached { exports.each(&:reload) }.all?(&:ready?)
  abort "smoke: not made within 90 seconds: #{exports.map { |export| "#{export.kind} #{export.state}" }.join(", ")}" if Time.now > deadline
  sleep 1
end
puts "smoke: made an export and a backup"

# Every file the app's code names by its path in the app is packaged.
named = Rails.root.glob("{app,lib,config}/**/*.{rb,erb}").flat_map do |file|
  text = file.read
  text.scan(/Rails\.root\.join\("([^"#]+)"\)/).map { |(path)| Rails.root.join(path) } +
    text.scan(/File\.expand_path\("(\.[^"#]*)", __dir__\)/).map { |(path)| file.dirname.join(path) }
end
# These hold what the app writes, and a require names a file without its .rb.
named.reject! { |path| path.cleanpath.relative_path_from(Rails.root).to_s.match?(%r{\A(tmp|storage)(/|\z)}) }
missing = named.uniq.reject { |path| path.exist? || File.exist?("#{path}.rb") }
abort "smoke: the app reads files that are not packaged: #{missing.map(&:cleanpath).join(", ")}" if missing.any?
abort "smoke: the formula editor has no help" if Computed::Help.functions.empty?
puts "smoke: the #{named.uniq.size} files the app's code names are packaged"
RUBY
run_script "$SCRATCH/job.rb"

# Stopped the way the app stops it, and gone within 10 seconds.
if [ -n "$WINDOWS" ]; then
  step "stopping through the control app"
  curl -fsS --max-time 10 "http://127.0.0.1:$CONTROL_PORT/stop?token=$TOKEN" > /dev/null
else
  step "stopping with SIGTERM"
  kill -TERM "$SERVER"
fi
i=0
while kill -0 "$SERVER" 2>/dev/null; do
  [ "$i" -lt 100 ] || { echo "smoke: the server was still running 10 seconds after it was asked to stop" >&2; exit 1; }
  if log_overflow; then exit 1; fi
  sleep 0.1
  i=$((i + 1))
done
wait "$SERVER" || true
if [ -n "$WINDOWS" ] && [ -n "$WINPID" ] && within 30 tasklist //FI "PID eq $WINPID" //NH //FO CSV | grep -q -e "\"$WINPID\""; then
  echo "smoke: process $WINPID is still running" >&2; exit 1
fi
if [ -z "$WINDOWS" ] && kill -0 -- "-$SERVER" 2>/dev/null; then
  echo "smoke: processes the server started were still running after it stopped" >&2; exit 1
fi
SERVER=
step "the server stopped"

# A supervisor that stopped with it removes its processes' registrations.
cat > "$SCRATCH/after.rb" <<'RUBY'
left = SolidQueue::Process.uncached { SolidQueue::Process.pluck(:kind) }
abort "smoke: Solid Queue processes still registered after the stop: #{left.join(", ")}" if left.any?
puts "smoke: no Solid Queue processes left registered"
RUBY
run_script "$SCRATCH/after.rb"
bundled > "$SCRATCH/bundled-after.txt"
if ! diff "$SCRATCH/bundled-before.txt" "$SCRATCH/bundled-after.txt" > "$SCRATCH/bundled.diff"; then
  echo "smoke: the app changed its own files:" >&2
  head -n 40 "$SCRATCH/bundled.diff" >&2
  exit 1
fi
step "the app's own $(grep -c '^[0-9]' "$SCRATCH/bundled-after.txt") files are as they were"
step "PASS"
finished=yes
