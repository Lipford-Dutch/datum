#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 generates the Rails app; live
# checks are added by the milestone that makes them true (docs/PLAN.md §8).
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
server_pid=""

fail() {
  echo "accept: FAIL: $*" >&2
  exit 1
}

# --- Live check helpers, reused by every milestone's checks. ---

# Runs a command against the live app's environment and scratch data
# ($live_data, M15: another folder for a server on restored data).
live_data="$scratch/live"
live_env() { env RAILS_ENV=development DATUM_DATA="$live_data" "$@"; }

# Boots the app (development: real CSRF, plain HTTP) on a free port with its
# own scratch data, and waits for /up. Sets $base. bin/dev prepares the
# databases in a new data folder itself (M15: DEVELOPMENT.md's scratch
# workspace, DATUM_DATA=<new folder> bin/dev, is this).
start_server() {
  mkdir -p "$live_data"
  port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
  base="http://127.0.0.1:$port"
  live_env PORT="$port" bin/dev -b 127.0.0.1 -P "$scratch/server-$port.pid" >"$scratch/server.log" 2>&1 &
  server_pid=$!
  tries=0
  until curl -fs -o /dev/null "$base/up"; do
    kill -0 "$server_pid" 2>/dev/null || { cat "$scratch/server.log" >&2; fail "the app exited while starting"; }
    tries=$((tries + 1))
    [ "$tries" -lt 120 ] || { cat "$scratch/server.log" >&2; fail "the app did not start on $base"; }
    sleep 0.5
  done
}

# Stops the server: Puma itself (its pid file; M15: bin/rails leaves it
# running when only its own process is stopped) and the command that ran it.
stop_server() {
  [ -n "$server_pid" ] || return 0
  puma_pid="$(cat "$scratch/server-$port.pid" 2>/dev/null || true)"
  [ -z "$puma_pid" ] || kill "$puma_pid" 2>/dev/null || true
  kill "$server_pid" 2>/dev/null || true
  wait "$server_pid" 2>/dev/null || true
  tries=0
  while [ -n "$puma_pid" ] && kill -0 "$puma_pid" 2>/dev/null && [ "$tries" -lt 100 ]; do
    tries=$((tries + 1)); sleep 0.1
  done
  server_pid=""
}

# request METHOD PATH [curl args]: prints "<status> <redirect url>", keeps
# cookies in one jar and the body in $scratch/body.html.
jar="$scratch/cookies.txt"
request() {
  method="$1" path="$2"
  shift 2
  curl -s -o "$scratch/body.html" -w '%{http_code} %{redirect_url}' -b "$jar" -c "$jar" -X "$method" "$@" "$base$path"
}

# The CSRF token of the last page fetched: a form's, or else the meta tag's.
csrf_token() {
  token="$(sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
  [ -n "$token" ] || token="$(sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
  [ -n "$token" ] || fail "no CSRF token on the last page"
  echo "$token"
}

# sign_in EMAIL PASSWORD: prints the response to the sign-in form.
sign_in() {
  request GET /session/new >/dev/null
  token="$(csrf_token)"
  request POST /session --data-urlencode "authenticity_token=$token" \
    --data-urlencode "email=$1" --data-urlencode "password=$2"
}

# The session's CSRF token from the last page fetched (the meta tag), for
# writes that do not come from a form on that page.
meta_token() {
  token="$(sed -n 's/.*name="csrf-token" content="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
  [ -n "$token" ] || fail "no CSRF meta tag on the last page"
  echo "$token"
}

# with_limit SECONDS COMMAND...: runs the command (and whatever it starts, in a
# process group of its own), and stops it all after SECONDS, exiting 124 with
# a sentence, so a hung browser or test worker can never stall a run. It
# returns only once every process of the group is gone (TERM, then KILL).
# Ruby, as macOS has no timeout(1).
with_limit() {
  ruby -e '
    limit = Integer(ARGV.shift)
    pid = Process.spawn(*ARGV, pgroup: true)
    waiter = Process.detach(pid)
    # The group is gone once no live process is left in it. macOS answers
    # EPERM for a group whose only members are zombies; these are our own
    # processes, so that too means nothing live is left.
    gone = lambda do |seconds|
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + seconds
      loop do
        begin
          Process.kill(0, -pid)
        rescue Errno::ESRCH, Errno::EPERM
          return true
        end
        return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        sleep 0.05
      end
    end
    stop = lambda do |signal|
      Process.kill(signal, -pid) rescue nil
      Process.kill("KILL", -pid) rescue nil unless gone.call(5)
      waiter.join(5)
      gone.call(5)
    end
    %w[TERM INT].each { |signal| trap(signal) { Thread.new { stop.call(signal) }.join; exit 128 + Signal.list[signal] } }
    exit(waiter.value.exitstatus || 1) if waiter.join(limit)
    warn "accept: #{ARGV.join(" ")} ran past #{limit} seconds and was stopped."
    stop.call("TERM")
    exit 124' "$@"
}

# system_tests HALF: the system test files of that half (1 or 2). The largest
# files are dealt out first, one to each half and back again, so the halves
# take about as long; every file is in one of them.
system_tests() {
  find test/system -name '*_test.rb' -exec wc -c {} \; | sort -k1,1nr -k2 |
    awk -v half="$1" 'half == (NR % 4 < 2 ? 1 : 2) { print $2 }'
}

# expect ACTUAL EXPECTED DESCRIPTION. Exactly three arguments and a
# description, or it fails: arguments that a shell split or shifted (bash 3.2
# once split a JSON body this way) must never print "ok:".
expect() {
  [ $# -eq 3 ] && [ -n "$3" ] || fail "expect takes ACTUAL EXPECTED DESCRIPTION; it got $# arguments: $*"
  [ "$1" = "$2" ] || fail "$3: expected \"$2\", got \"$1\""
  echo "ok: $3"
}

# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=""
cleanup() {
  local status=$?
  [ -z "${hook_pid:-}" ] || kill "$hook_pid" 2>/dev/null || true
  [ -z "${writer_pid:-}" ] || kill "$writer_pid" 2>/dev/null || true
  if [ -n "${system_pid:-}" ]; then
    pkill -P "$system_pid" 2>/dev/null || true
    kill "$system_pid" 2>/dev/null || true
    wait "$system_pid" 2>/dev/null || true
  fi
  stop_server
  rm -r "$scratch"
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT

# SYSTEM_HALF=1 or 2 runs that half of the system tests and all the rest (CI's
# jobs for Linux and for the Mac); unset, all of them.
half="${SYSTEM_HALF:-}"
case "$half" in "" | 1 | 2) ;; *) fail "SYSTEM_HALF is 1 or 2, not \"$half\"" ;; esac

[ -x bin/rails ] || fail "no Rails app yet; M0 generates it"

# Isolate everything that could touch real user data.
export RAILS_ENV=test DATUM_DATA="$scratch/data"
mkdir -p "$DATUM_DATA"

# A clean clone has no gems yet: bin/setup installs them and prepares the
# scratch databases (M15: the command docs/DEVELOPMENT.md gives).
bin/setup --skip-server

# System tests run headless Chrome. Use a system Chromium and its driver when
# present, so Selenium does not download one; otherwise Selenium finds Chrome.
if [ -z "${CHROME_BIN:-}" ] && [ -x /usr/bin/chromium ] && [ -x /usr/bin/chromedriver ]; then
  export CHROME_BIN=/usr/bin/chromium CHROMEDRIVER_PATH=/usr/bin/chromedriver
fi

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/rails db:test:prepare
# M15: the browser tests wait on Chrome, not the processor, so they run
# beside the unit tests and the live checks, in a data folder of their own;
# their report is printed, and decides, at the end, with how long they took.
# Past SYSTEM_LIMIT seconds they are stopped and the run fails, rather than
# hanging (PR #34's hung worker). CI gives its Macs, which are slower, more.
SYSTEM_LIMIT="${SYSTEM_LIMIT:-1200}"
system_data="$scratch/system"
mkdir -p "$system_data"
(
  export DATUM_DATA="$system_data"
  bin/rails db:test:prepare >/dev/null || exit
  from=$SECONDS status=0
  if [ -z "$half" ]; then
    with_limit "$SYSTEM_LIMIT" bin/rails test:system || status=$?
  else
    files="$(system_tests "$half")"
    [ -n "$files" ] || { echo "There are no system tests in half $half."; exit 1; }
    # shellcheck disable=SC2086 # one argument for each file
    with_limit "$SYSTEM_LIMIT" bin/rails test $files || status=$?
  fi
  echo "$((SECONDS - from))" >"$scratch/system.seconds"
  exit "$status"
) >"$scratch/system.log" 2>&1 &
system_pid=$!
bin/rails test
bin/datum version

echo "== live checks"
start_server

# M1: accounts.
email="owner@example.com" password="correct horse battery"
printf '%s\n' "$password" | live_env bin/datum member add --name Owner --email "$email" --role owner \
  || fail "bin/datum member add did not add the owner"
expect "$(request GET /)" "302 $base/session/new" "signed out, the home page redirects to sign-in"
expect "$(sign_in "$email" "$password")" "302 $base/" "sign in succeeds"
expect "$(request GET /)" "200 " "signed in, the home page answers 200"
expect "$(request DELETE /session -H "X-CSRF-Token: $(csrf_token)")" "303 $base/session/new" "sign out"
expect "$(request GET /)" "302 $base/session/new" "signed out, the home page redirects to sign-in again"
expect "$(sign_in "$email" "not the password")" "302 $base/session/new" "a wrong password is refused"
expect "$(request GET /)" "302 $base/session/new" "after the refusal, still signed out"

# M2: pages, as the owner, then signed out, then as a viewer.
expect "$(sign_in "$email" "$password")" "302 $base/" "the owner signs in again"
request GET / >/dev/null
csrf="$(meta_token)"
created="$(request POST /pages -H "X-CSRF-Token: $csrf")"
case "$created" in "302 $base/pages/"*) echo "ok: the owner creates a page" ;; *) fail "creating a page: got \"$created\"" ;; esac
parent_id="${created##*/}"
created="$(request POST /pages -H "X-CSRF-Token: $csrf" --data-urlencode "parent_id=$parent_id")"
case "$created" in "302 $base/pages/"*) echo "ok: the owner creates a child page" ;; *) fail "creating a child: got \"$created\"" ;; esac
child_id="${created##*/}"
expect "$(request GET "/pages/$child_id")" "200 " "the child page opens"
grep -q "href=\"/pages/$parent_id\"" "$scratch/body.html" || fail "the child page has no breadcrumb to its parent"
expect "$(request PATCH "/pages/$child_id" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" \
  --data-urlencode "page[title]=Site visits")" "204 " "the owner renames it without a reload"
expect "$(request PATCH "/pages/$child_id/move" -H "X-CSRF-Token: $csrf" --data-urlencode "parent_id=")" \
  "302 $base/pages/$child_id" "the owner moves it to the top level"
request GET "/pages/$child_id" >/dev/null
grep -q 'value="Site visits"' "$scratch/body.html" || fail "the rename did not stick"
! grep -q 'class="breadcrumb"' "$scratch/body.html" || fail "the moved page still has a parent"
expect "$(request DELETE "/pages/$child_id" -H "X-CSRF-Token: $csrf")" "302 $base/" "the owner moves it to the trash"
expect "$(request GET "/pages/$child_id")" "404 " "a page in the trash answers 404"
expect "$(request POST "/trash/pages/$child_id/restoration" -H "X-CSRF-Token: $csrf")" "302 $base/pages/$child_id" "the owner restores it"
expect "$(request GET "/pages/$child_id")" "200 " "the restored page opens"
expect "$(request DELETE /session -H "X-CSRF-Token: $csrf")" "303 $base/session/new" "the owner signs out"
expect "$(request GET "/pages/$child_id")" "302 $base/session/new" "signed out, the page redirects to sign-in"

viewer_email="viewer@example.com"
printf '%s\n' "$password" | live_env bin/datum member add --name Viewer --email "$viewer_email" --role viewer >/dev/null \
  || fail "bin/datum member add did not add the viewer"
expect "$(sign_in "$viewer_email" "$password")" "302 $base/pages/$child_id" \
  "the viewer signs in and lands on the page asked for while signed out"
expect "$(request GET "/pages/$child_id")" "200 " "the viewer reads the page"
csrf="$(meta_token)"
expect "$(request PATCH "/pages/$child_id" -H "X-CSRF-Token: $csrf" --data-urlencode "page[title]=Mine now")" \
  "404 " "the viewer cannot rename it"
request GET "/pages/$child_id" >/dev/null
grep -q "Site visits" "$scratch/body.html" || fail "the viewer's rename changed the title"

# M4: a table, its fields and rows through the JSON the grid uses, as the
# owner; then the viewer's write is refused.

# json METHOD PATH [JSON]: a JSON request with the session's CSRF token ($csrf).
json() {
  if [ $# -ge 3 ]; then
    request "$1" "$2" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" -H "Content-Type: application/json" --data "$3"
  else
    request "$1" "$2" -H "X-CSRF-Token: $csrf" -H "Accept: application/json"
  fi
}

# json_value KEY...: a value from the last JSON response, by keys and list indexes.
json_value() {
  ruby -rjson -e 'puts JSON.parse(File.read(ARGV.shift)).dig(*ARGV.map { |k| k.match?(/\A\d+\z/) ? k.to_i : k })' "$scratch/body.html" "$@"
}

# rows QUERY_ARGS...: the table's rows, as "title,title,..." and the total.
rows() {
  request GET "/pages/$table_id/rows.json" -G "$@" >/dev/null
  ruby -rjson -e 'body = JSON.parse(File.read(ARGV[0])); puts "#{body["rows"].map { _1["title"] }.join(",")} #{body["total"]}"' "$scratch/body.html"
}

expect "$(request DELETE /session -H "X-CSRF-Token: $csrf")" "303 $base/session/new" "the viewer signs out"
expect "$(sign_in "$email" "$password")" "302 $base/" "the owner signs in for tables"
request GET / >/dev/null
csrf="$(meta_token)"
created="$(request POST /tables -H "X-CSRF-Token: $csrf")"
case "$created" in "302 $base/pages/"*) echo "ok: the owner creates a table" ;; *) fail "creating a table: got \"$created\"" ;; esac
table_id="${created##*/}"
expect "$(json POST "/pages/$table_id/fields" '{"field":{"name":"Price","type":"number","options":{"decimals":2}}}')" \
  "201 " "the owner adds a number field"
price="$(json_value field key)"
expect "$(json POST "/pages/$table_id/fields" '{"field":{"name":"Status","type":"single_select","options":{"choices":["Open","Done"]}}}')" \
  "201 " "the owner adds a select field"
status="$(json_value field key)"
open="$(json_value field options choices 0 id)"
done_id="$(json_value field options choices 1 id)"
request GET "/pages/$table_id/rows.json" >/dev/null
name="$(json_value fields 0 key)"

for row in "Poster 1200 $open" "Banner 450.5 $done_id" "Flyer 80 $open"; do
  set -- $row
  got=$(json POST "/pages/$table_id/rows" "{\"values\":{\"$name\":\"$1\",\"$price\":$2,\"$status\":\"$3\"}}")
  expect "$got" \
    "201 " "the owner adds the row $1 through JSON"
done
gate_id="$(json_value row id)"

got=$(rows --data-urlencode "sorts=[{\"field\":\"$price\",\"direction\":\"desc\"}]")
expect "$got" "Poster,Banner,Flyer 3" \
  "the rows read back sorted by price, highest first"
got=$(rows --data-urlencode "filters=[{\"field\":\"$status\",\"op\":\"is\",\"value\":\"$open\"}]" \
  --data-urlencode "sorts=[{\"field\":\"$price\"}]")
expect "$got" "Flyer,Poster 2" "the open rows read back sorted by price"
got=$(json PATCH "/pages/$gate_id/values" "{\"values\":{\"$price\":\"95.5\"}}")
expect "$got" "200 " "the owner changes one cell"
expect "$(json_value row values "$price")" "95.5" "the changed cell reads back"
got=$(json PATCH "/pages/$gate_id/values" "{\"values\":{\"$price\":\"lots\"}}")
expect "$got" "422 " "a bad value is refused"
expect "$(json_value errors 0)" "Price is not a number: write it like 1234.5 or 1,234.5." "the refusal is a sentence naming the field"
got=$(request GET "/pages/$table_id/rows.json" -G --data-urlencode "filters=[{\"field\":\"$price\",\"op\":\"; DROP TABLE pages\"}]")
expect "$got" \
  "422 " "a filter with an operator Price does not have is refused"

expect "$(request DELETE /session -H "X-CSRF-Token: $csrf")" "303 $base/session/new" "the owner signs out"
expect "$(sign_in "$viewer_email" "$password")" "302 $base/" "the viewer signs in"
request GET / >/dev/null
csrf="$(meta_token)"
expect "$(rows)" "Poster,Banner,Flyer 3" "the viewer reads the rows"
got=$(json PATCH "/pages/$gate_id/values" "{\"values\":{\"$price\":\"1\"}}")
expect "$got" "404 " "the viewer's write is refused"
got=$(rows --data-urlencode "filters=[{\"field\":\"$price\",\"op\":\"=\",\"value\":95.5}]")
expect "$got" "Flyer 1" \
  "the viewer's write changed nothing"

# M9: sharing. The owner restricts a page to themselves; an editor gets 404
# on it and its child and does not see it in the tree, until it is shared
# with them. A public link opens it signed out until it is switched off.
# Each person keeps their own cookie jar.
owner_jar="$scratch/owner.txt" editor_jar="$scratch/editor.txt" visitor_jar="$scratch/visitor.txt"
editor_email="editor@example.com"
printf '%s\n' "$password" | live_env bin/datum member add --name Editor --email "$editor_email" --role editor >/dev/null \
  || fail "bin/datum member add did not add the editor"
jar="$owner_jar"
expect "$(sign_in "$email" "$password")" "302 $base/" "the owner signs in to share"
request GET / >/dev/null
owner_csrf="$(meta_token)"
created="$(request POST /pages -H "X-CSRF-Token: $owner_csrf")"
private_id="${created##*/}"
expect "$(request PATCH "/pages/$private_id" -H "X-CSRF-Token: $owner_csrf" -H "Accept: application/json" \
  --data-urlencode "page[title]=Private plans")" "204 " "the owner adds a page, Private plans"
created="$(request POST /pages -H "X-CSRF-Token: $owner_csrf" --data-urlencode "parent_id=$private_id")"
inner_id="${created##*/}"
expect "$(request PATCH "/pages/$private_id/sharing" -H "X-CSRF-Token: $owner_csrf" --data-urlencode "restricted=1")" \
  "302 $base/pages/$private_id/sharing" "the owner restricts it to themselves"

jar="$editor_jar"
expect "$(sign_in "$editor_email" "$password")" "302 $base/" "the editor signs in"
expect "$(request GET "/pages/$private_id")" "404 " "the editor gets 404 on the restricted page"
expect "$(request GET "/pages/$inner_id")" "404 " "the editor gets 404 on its child"
expect "$(request GET /tree/children)" "200 " "the editor's tree loads"
! grep -q "href=\"/pages/$private_id\"" "$scratch/body.html" || fail "the restricted page is in the editor's tree"
echo "ok: the restricted page is not in the editor's tree"

jar="$owner_jar"
request GET "/pages/$private_id/sharing" >/dev/null
editor_id="$(sed -n 's/.*<option value="\([0-9]*\)">Editor<\/option>.*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$editor_id" ] || fail "the share page does not offer the editor"
expect "$(request POST "/pages/$private_id/shares" -H "X-CSRF-Token: $owner_csrf" \
  --data-urlencode "member_id=$editor_id" --data-urlencode "level=view")" \
  "302 $base/pages/$private_id/sharing" "the owner shares it with the editor"
jar="$editor_jar"
expect "$(request GET "/pages/$private_id")" "200 " "the editor now gets 200 on it"
expect "$(request GET "/pages/$inner_id")" "200 " "and on its child"

jar="$owner_jar"
expect "$(request POST "/pages/$private_id/public_link" -H "X-CSRF-Token: $owner_csrf")" \
  "302 $base/pages/$private_id/sharing" "the owner creates a public link"
request GET "/pages/$private_id/sharing" >/dev/null
link="$(sed -n 's/.*readonly value="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
case "$link" in "$base/public?token="*) echo "ok: the link is shown once, to copy" ;; *) fail "no public link shown: got \"$link\"" ;; esac
link_path="${link#"$base"}"
jar="$visitor_jar"
expect "$(request GET "$link_path")" "200 " "signed out, the public link opens the page"
grep -q "Private plans" "$scratch/body.html" || fail "the public page does not show its title"
grep -q 'name="robots" content="noindex' "$scratch/body.html" || fail "the public page is not marked noindex"
! grep -qF -e "${link_path#/public?token=}" "$scratch/server.log" || fail "the raw token is in the server log"
echo "ok: the raw token is not in the server log"
jar="$owner_jar"
expect "$(request DELETE "/pages/$private_id/public_link" -H "X-CSRF-Token: $owner_csrf")" \
  "302 $base/pages/$private_id/sharing" "the owner switches the link off"
jar="$visitor_jar"
expect "$(request GET "$link_path")" "404 " "the switched-off link answers 404"
jar="$scratch/cookies.txt"

# M10: comments, mentions, the change log shown and notifications. The editor
# comments on the Flyer row mentioning the owner; the owner's bell counts 1 and
# the notification links to the row. The editor changes a cell and the row's
# activity says so in a sentence. The viewer comments, and cannot delete the
# editor's comment.
jar="$editor_jar"
request GET "/pages/$gate_id" >/dev/null
editor_csrf="$(meta_token)"
request GET "/pages/$gate_id/mentions" -G --data-urlencode "filter=Owner" >/dev/null
owner_sgid="$(sed -n 's/.*search="Owner" sgid="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$owner_sgid" ] || fail "typing @ does not offer the owner on the row"
echo "ok: typing @ on the row offers the owner"
body="<p>Can you check this, <action-text-attachment sgid=\"$owner_sgid\" content-type=\"application/vnd.actiontext.mention\"></action-text-attachment>?</p>"
posted="$(request POST "/pages/$gate_id/comments" -H "X-CSRF-Token: $editor_csrf" --data-urlencode "comment[body]=$body")"
case "$posted" in "302 $base/pages/$gate_id#comment_"*) echo "ok: the editor comments on the row, mentioning the owner" ;; *) fail "commenting: got \"$posted\"" ;; esac
editor_comment="${posted##*#comment_}"

jar="$owner_jar"
request GET /notifications/bell >/dev/null
expect "$(sed -n 's/.*data-unread="\([0-9]*\)".*/\1/p' "$scratch/body.html" | head -n 1)" "1" "the owner's unread count is 1"
request GET /notifications >/dev/null
notification="$(sed -n 's/.*href="\/notifications\/\([0-9]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$notification" ] || fail "the owner's notifications list is empty"
expect "$(request GET "/notifications/$notification")" "302 $base/pages/$gate_id#comment_$editor_comment" \
  "the notification links to the row, at the comment"

jar="$editor_jar"
csrf="$editor_csrf"
got=$(json PATCH "/pages/$gate_id/values" "{\"values\":{\"$price\":\"120\"}}")
expect "$got" "200 " "the editor changes a cell"
request GET "/pages/$gate_id/activity" >/dev/null
grep -q "Editor changed Price from 95.50 to 120.00" "$scratch/body.html" \
  || fail "the row's activity does not say \"Editor changed Price from 95.50 to 120.00\""
echo "ok: the row's activity reads \"Editor changed Price from 95.50 to 120.00\""

jar="$scratch/cookies.txt" # still the viewer's
request GET "/pages/$gate_id" >/dev/null
viewer_csrf="$(meta_token)"
posted="$(request POST "/pages/$gate_id/comments" -H "X-CSRF-Token: $viewer_csrf" --data-urlencode "comment[body]=<p>Seen it.</p>")"
case "$posted" in "302 $base/pages/$gate_id#comment_"*) echo "ok: the viewer comments" ;; *) fail "the viewer commenting: got \"$posted\"" ;; esac
expect "$(request DELETE "/pages/$gate_id/comments/$editor_comment" -H "X-CSRF-Token: $viewer_csrf")" "404 " \
  "the viewer cannot delete the editor's comment"
request GET "/pages/$gate_id/activity" -G --data-urlencode "filter=comments" >/dev/null
grep -q "Can you check this" "$scratch/body.html" || fail "the editor's comment is gone"
echo "ok: the editor's comment is still there"

# M5: views and the grid's batch of cells, as the owner.
request GET / >/dev/null
csrf="$(meta_token)"
expect "$(request DELETE /session -H "X-CSRF-Token: $csrf")" "303 $base/session/new" "the viewer signs out again"
expect "$(sign_in "$email" "$password")" "302 $base/" "the owner signs in for views"
request GET / >/dev/null
csrf="$(meta_token)"
got=$(json POST "/pages/$table_id/views" "{\"view\":{\"name\":\"Open by price\",\"filters\":[{\"field\":\"$status\",\"op\":\"is\",\"value\":\"$open\"}],\"sorts\":[{\"field\":\"$price\",\"direction\":\"desc\"}]}}")
expect "$got" \
  "201 " "the owner saves a view with a filter and a sort"
view_id="$(json_value view id)"
expect "$(rows --data-urlencode "view=$view_id")" "Poster,Flyer 2" "the rows read back through the view, filtered and sorted"
got=$(json PATCH "/pages/$table_id/views/$view_id" "{\"view\":{\"filters\":[{\"field\":\"$price\",\"op\":\"contains\",\"value\":\"1\"}]}}")
expect "$got" \
  "422 " "a view filter with an operator Price does not have is refused"
expect "$(request GET "/pages/$table_id/views/$view_id")" "200 " "the view has a page of its own"

request GET "/pages/$table_id/rows.json" >/dev/null
set -- $(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["rows"].map { _1["id"] }.join(" ")' "$scratch/body.html")
cells() { printf '{"id":%s,"values":{"%s":"%s","%s":"%s","%s":"%s"}}' "$1" "$name" "$2" "$price" "$3" "$status" "$4"; }
batch="{\"rows\":[$(cells "$1" "Poster 2" 10 Done),$(cells "$2" "Banner 2" lots Open),$(cells "$3" "Flyer 2" 30 Done)]}"
expect "$(json PATCH "/pages/$table_id/cells" "$batch")" "200 " "a 3 by 3 paste goes through the batch endpoint"
expect "$(json_value saved)" "8" "8 of the pasted values are saved"
expect "$(ruby -rjson -e 'b = JSON.parse(File.read(ARGV[0]))["refused"]; puts "#{b.size} #{b[0]["message"]}"' "$scratch/body.html")" \
  "1 Price is not a number: write it like 1234.5 or 1,234.5." "the bad value is refused with a sentence"
expect "$(rows)" "Poster 2,Banner 2,Flyer 2 3" "the pasted names read back"

# M8: forms and embedded views, as the owner. A form view is sent as a
# member and as the public through its link, signed out; a bad value comes
# back as a sentence; the link switched off answers 404. A grid view put in a
# page body is drawn when the page is read.
expect "$(json POST "/pages/$table_id/views" '{"view":{"layout":"form","name":"Requests"}}')" "201 " "the owner adds a form view"
form_id="$(json_value view id)"
expect "$(request GET "/pages/$table_id/views/$form_id")" "200 " "the form opens on its tab"
grep -q "action=\"/pages/$table_id/views/$form_id/submission\"" "$scratch/body.html" || fail "the form tab has no form to send"
expect "$(request POST "/pages/$table_id/views/$form_id/submission" -H "X-CSRF-Token: $csrf" \
  --data-urlencode "values[$name]=Porch" --data-urlencode "values[$price]=300")" \
  "303 $base/pages/$table_id/views/$form_id?sent=1" "the owner sends the form"
got=$(rows --data-urlencode "filters=[{\"field\":\"$name\",\"op\":\"is\",\"value\":\"Porch\"}]")
expect "$got" "Porch 1" "the sent row reads back"
porch_id="$(json_value rows 0 id)"
request GET "/pages/$porch_id/activity" >/dev/null
grep -q "Owner set Name to Porch" "$scratch/body.html" || fail "the sent row is not logged as the owner's"
echo "ok: the sent row is logged as the owner's"

sent="$(request POST "/pages/$table_id/views/$form_id/form_link" -H "X-CSRF-Token: $csrf")"
case "$sent" in "302 $base/pages/$table_id/views/$form_id"*) echo "ok: the owner switches on the form's public link" ;; *) fail "switching on the form link: got \"$sent\"" ;; esac
request GET "/pages/$table_id/views/$form_id" >/dev/null
form_link="$(sed -n 's/.*readonly value="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
case "$form_link" in "$base/public/form?token="*) echo "ok: the form's link is shown once, to copy" ;; *) fail "no form link shown: got \"$form_link\"" ;; esac
form_path="${form_link#"$base"}"
owner_form_jar="$jar"
jar="$scratch/form_visitor.txt"
expect "$(request GET "$form_path")" "200 " "signed out, the form's link opens the form"
grep -q 'name="robots" content="noindex' "$scratch/body.html" || fail "the public form is not marked noindex"
! grep -Eq "Owner|Viewer|Editor" "$scratch/body.html" || fail "the public form names a member"
echo "ok: the public form names no member"
expect "$(request POST "$form_path" --data-urlencode "values[$name]=Leak" --data-urlencode "values[$price]=90")" \
  "303 $base/public/form?sent=1&token=${form_path#/public/form?token=}" "signed out, the public sends the form without a session or CSRF token"
expect "$(request POST "$form_path" --data-urlencode "values[$name]=Leak 2" --data-urlencode "values[$price]=lots")" \
  "422 " "a bad value on the public form is refused"
grep -q "Price is not a number: write it like 1234.5 or 1,234.5." "$scratch/body.html" || fail "the refusal is not a sentence beside the field"
echo "ok: the refusal is a sentence beside the field"
! grep -qF -e "${form_path#/public/form?token=}" "$scratch/server.log" || fail "the form's raw token is in the server log"
echo "ok: the form's raw token is not in the server log"
jar="$owner_form_jar"
got=$(rows --data-urlencode "filters=[{\"field\":\"$name\",\"op\":\"is\",\"value\":\"Leak\"}]")
expect "$got" "Leak 1" "the public's row reads back"
leak_id="$(json_value rows 0 id)"
request GET "/pages/$leak_id/activity" >/dev/null
grep -q "Public form: Requests set Name to Leak" "$scratch/body.html" || fail "the public's row is not logged as the form"
echo "ok: the public's row is logged as \"Public form: Requests\""
switched="$(request DELETE "/pages/$table_id/views/$form_id/form_link" -H "X-CSRF-Token: $csrf")"
case "$switched" in "302 $base/pages/$table_id/views/$form_id"*) echo "ok: the owner switches the form's link off" ;; *) fail "switching off the form link: got \"$switched\"" ;; esac
jar="$scratch/form_visitor.txt"
expect "$(request GET "$form_path")" "404 " "the switched-off form link answers 404"
expect "$(request POST "$form_path" --data-urlencode "values[$name]=Late")" "404 " "and takes nothing"
jar="$owner_form_jar"

created="$(request POST /pages -H "X-CSRF-Token: $csrf")"
embed_page="${created##*/}"
request GET "/pages/$embed_page/embeds" -G --data-urlencode "table=$table_id" >/dev/null
grid_sgid="$(sed -n 's/.*data-sgid="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$grid_sgid" ] || fail "the picker offers no view of the table"
echo "ok: the picker offers the table's views"
embed_html="<p>Our jobs</p><action-text-attachment sgid=\"$grid_sgid\" content-type=\"application/vnd.datum.view\"></action-text-attachment>"
expect "$(request PATCH "/pages/$embed_page/body" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" \
  --data-urlencode "page[body]=$embed_html" --data-urlencode "page[body_version]=0")" "200 " "the owner puts a grid view in a page body"
expect "$(request GET "/pages/$embed_page")" "200 " "the page with the embed opens"
grep -q "data-grid-table-value=\"$table_id\"" "$scratch/body.html" || fail "the page does not draw the embedded grid"
echo "ok: the page draws the embedded grid of the table"

# M6: links, lookups, rollups and formulas, as the owner. Customers and Jobs;
# a job linked to a customer; the customer's phone looked up on Jobs; a
# formula Total = {Price} * {Qty}; a rollup on Customers summing the jobs'
# Total. Changing Qty changes the job's Total and the customer's rollup in
# the same write. A formula that would loop is refused with a sentence.

# new_table TITLE: adds a table with that title and prints its id.
new_table() {
  made="$(request POST /tables -H "X-CSRF-Token: $csrf")"
  case "$made" in "302 $base/pages/"*) ;; *) fail "creating the table $1: got \"$made\"" ;; esac
  made_id="${made##*/}"
  [ "$(request PATCH "/pages/$made_id" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" --data-urlencode "page[title]=$1")" = "204 " ] \
    || fail "naming the table $1"
  echo "$made_id"
}

# add_field TABLE JSON DESCRIPTION: adds a field through the grid's JSON and prints its key.
add_field() {
  got=$(json POST "/pages/$1/fields" "{\"field\":$2}")
  expect "$got" "201 " "$3" >&2
  json_value field key
}

# cell TABLE TITLE KEY: a row's value, by the row's title, as the grid reads it (JSON).
cell() {
  request GET "/pages/$1/rows.json" >/dev/null
  ruby -rjson -e 'row = JSON.parse(File.read(ARGV[0]))["rows"].find { _1["title"] == ARGV[1] } or abort("no row #{ARGV[1]}")
    puts JSON.generate(row["values"][ARGV[2]])' "$scratch/body.html" "$2" "$3"
}

customers_id="$(new_table Customers)"
jobs_id="$(new_table Jobs)"
echo "ok: the owner adds Customers and Jobs"
phone="$(add_field "$customers_id" '{"name":"Phone","type":"phone"}' "the owner adds a phone field to Customers")"
job_price="$(add_field "$jobs_id" '{"name":"Price","type":"currency"}' "the owner adds Price to Jobs")"
qty="$(add_field "$jobs_id" '{"name":"Qty","type":"number"}' "the owner adds Qty to Jobs")"
customer="$(add_field "$jobs_id" "{\"name\":\"Customer\",\"type\":\"link\",\"options\":{\"table\":$customers_id,\"many\":false}}" \
  "the owner adds a link from Jobs to Customers")"
request GET "/pages/$customers_id/rows.json" >/dev/null
partner="$(ruby -rjson -e 'f = JSON.parse(File.read(ARGV[0]))["fields"].find { _1["name"] == "Jobs" }; puts f && f["type"] == "link" ? f["key"] : ""' "$scratch/body.html")"
[ -n "$partner" ] || fail "Customers has no Jobs link field, the partner of Jobs' Customer"
echo "ok: Customers gets its partner link field, Jobs"
customer_phone="$(add_field "$jobs_id" "{\"name\":\"Customer phone\",\"type\":\"lookup\",\"options\":{\"link\":\"$customer\",\"field\":\"$phone\"}}" \
  "the owner adds a lookup of the customer's phone to Jobs")"
total="$(add_field "$jobs_id" '{"name":"Total","type":"formula","options":{"formula":"{Price} * {Qty}"}}' \
  "the owner adds the formula {Price} * {Qty} to Jobs")"
billed="$(add_field "$customers_id" "{\"name\":\"Billed\",\"type\":\"rollup\",\"options\":{\"link\":\"$partner\",\"field\":\"$total\",\"function\":\"sum\"}}" \
  "the owner adds a rollup on Customers summing the jobs' Total")"

request GET "/pages/$customers_id/rows.json" >/dev/null
customer_name="$(json_value fields 0 key)"
got=$(json POST "/pages/$customers_id/rows" "{\"values\":{\"$customer_name\":\"Acme Builders\",\"$phone\":\"555 0100\"}}")
expect "$got" \
  "201 " "the owner adds the customer Acme Builders"
acme_id="$(json_value row id)"
request GET "/pages/$jobs_id/rows.json" >/dev/null
job_name="$(json_value fields 0 key)"
got=$(json POST "/pages/$jobs_id/rows" "{\"values\":{\"$job_name\":\"Deck\",\"$job_price\":\"12.50\",\"$qty\":\"4\",\"$customer\":[$acme_id]}}")
expect "$got" \
  "201 " "the owner adds the job Deck, linked to Acme Builders"
deck_id="$(json_value row id)"

expect "$(cell "$jobs_id" Deck "$customer")" "{\"rows\":[{\"id\":$acme_id,\"title\":\"Acme Builders\"}],\"hidden\":0,\"more\":0}" \
  "the job shows its customer by title"
expect "$(cell "$customers_id" "Acme Builders" "$partner")" "{\"rows\":[{\"id\":$deck_id,\"title\":\"Deck\"}],\"hidden\":0,\"more\":0}" \
  "the customer shows the job: the link from the other side"
expect "$(cell "$jobs_id" Deck "$customer_phone")" '["555 0100"]' "the lookup shows the customer's phone"
expect "$(cell "$jobs_id" Deck "$total")" "50" "the formula reads 50"
expect "$(cell "$customers_id" "Acme Builders" "$billed")" "50" "the rollup reads 50"

got=$(json PATCH "/pages/$deck_id/values" "{\"values\":{\"$qty\":\"6\"}}")
expect "$got" "200 " "the owner changes Qty to 6"
expect "$(json_value row values "$total")" "75" "the write answers the job's new total"
expect "$(cell "$jobs_id" Deck "$total")" "75" "the formula now reads 75"
expect "$(cell "$customers_id" "Acme Builders" "$billed")" "75" "the customer's rollup now reads 75"

loop_field="$(add_field "$jobs_id" '{"name":"Doubled","type":"formula","options":{"formula":"{Total} * 2"}}' "the owner adds Doubled = {Total} * 2")"
[ -n "$loop_field" ] || fail "Doubled was not added"
expect "$(json PATCH "/pages/$jobs_id/fields/${total#f}" '{"field":{"options":{"formula":"{Doubled} + 1"}}}')" "422 " \
  "a formula that would loop is refused"
expect "$(json_value errors 0)" \
  "These formulas read each other in a loop: Total reads Doubled and Doubled reads Total. Change one of them to break the loop." \
  "the refusal names both fields"
expect "$(cell "$jobs_id" Deck "$total")" "75" "the refused formula changed nothing"

# M7: a board and a calendar, as the owner, on a table of their own so no
# earlier check's rows count: the board's columns and counts, a card moved to
# another column through the endpoint the drag uses, and one month of a
# calendar.
created="$(request POST /tables -H "X-CSRF-Token: $csrf")"
case "$created" in "302 $base/pages/"*) echo "ok: the owner creates a table for the board" ;; *) fail "creating the board's table: got \"$created\"" ;; esac
plan_id="${created##*/}"
expect "$(json POST "/pages/$plan_id/fields" '{"field":{"name":"Stage","type":"single_select","options":{"choices":["Open","Done"]}}}')" \
  "201 " "the owner adds a select field, Stage"
stage="$(json_value field key)"
stage_open="$(json_value field options choices 0 id)"
stage_done="$(json_value field options choices 1 id)"
expect "$(json POST "/pages/$plan_id/fields" '{"field":{"name":"Due","type":"date"}}')" "201 " "the owner adds a date field, Due"
due="$(json_value field key)"
request GET "/pages/$plan_id/rows.json" >/dev/null
plan_name="$(json_value fields 0 key)"
for row in "Poster $stage_open 2026-11-10" "Banner $stage_done 2026-11-29" "Flyer $stage_done"; do
  set -- $row
  values="\"$plan_name\":\"$1\",\"$stage\":\"$2\"${3:+,\"$due\":\"$3\"}"
  got=$(json POST "/pages/$plan_id/rows" "{\"values\":{$values}}")
  expect "$got" "201 " "the owner adds $1"
done
plan_gate="$(json_value row id)"
columns() {
  request GET "/pages/$plan_id/views/$1/board.json" >/dev/null
  ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["columns"].map { "#{_1["name"]} #{_1["count"]}" }.join(", ")' "$scratch/body.html"
}
got=$(json POST "/pages/$plan_id/views" "{\"view\":{\"layout\":\"board\",\"group_by\":{\"field\":\"$stage\",\"direction\":\"asc\"}}}")
expect "$got" \
  "201 " "the owner adds a board grouped by Stage"
board_id="$(json_value view id)"
expect "$(columns "$board_id")" "Open 1, Done 2, No value 0" "the board's columns read back with their counts"
got=$(json PATCH "/pages/$plan_gate/values" "{\"values\":{\"$stage\":\"$stage_open\"},\"expected\":{\"$stage\":\"$stage_done\"}}")
expect "$got" \
  "200 " "the owner moves Flyer to Open through the endpoint the drag uses"
expect "$(json_value row values "$stage")" "$stage_open" "the moved card's value reads back"
expect "$(columns "$board_id")" "Open 2, Done 1, No value 0" "the counts follow the move"
got=$(json POST "/pages/$plan_id/views" "{\"view\":{\"layout\":\"calendar\",\"date_field\":\"$due\"}}")
expect "$got" \
  "201 " "the owner adds a calendar by Due"
calendar_id="$(json_value view id)"
request GET "/pages/$plan_id/views/$calendar_id/calendar.json" -G --data-urlencode "from=2026-11-01" --data-urlencode "to=2026-12-01" >/dev/null
expect "$(ruby -rjson -e 'b = JSON.parse(File.read(ARGV[0])); puts "#{b["rows"].map { _1["title"] }.join(",")} #{b["total"]}"' "$scratch/body.html")" \
  "Poster,Banner 2" "November reads back Poster and Banner, in date order"
request GET "/pages/$plan_id/views/$calendar_id/calendar.json" -G --data-urlencode "from=2026-12-01" --data-urlencode "to=2027-01-01" >/dev/null
expect "$(json_value total)" "0" "December reads back no rows"

# M11: agents, the API, MCP and webhooks. An agent and its token from the
# command line; with the token, a table of its own through the API: rows
# added, changed, read filtered and sorted; 401 without a token; a page
# restricted by the owner is 404 to the agent until shared with it; MCP's
# initialize, tools/list and a tools/call; and a webhook to a listener this
# script starts receives a signed row.created, whose signature is checked.
agent_token="$(live_env bin/datum agent add --name "Live bot" --owner "$email" --role editor 2>/dev/null)" \
  || fail "bin/datum agent add did not add the agent"
case "$agent_token" in datum_*) echo "ok: bin/datum agent add prints a token" ;; *) fail "no token printed: got \"$agent_token\"" ;; esac

# api METHOD PATH [JSON]: a request with the agent's token; prints the status.
api() {
  if [ $# -ge 3 ]; then
    curl -s -o "$scratch/body.html" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $agent_token" \
      -H "Content-Type: application/json" --data "$3" "$base$2"
  else
    curl -s -o "$scratch/body.html" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $agent_token" "$base$2"
  fi
}

expect "$(curl -s -o "$scratch/body.html" -w '%{http_code}' "$base/api/v1/pages")" "401" "the API without a token answers 401"
expect "$(json_value error message)" "Send an API token: Authorization: Bearer <token>." "the 401 is a sentence"
expect "$(api GET "/api/v1/pages?limit=500")" "200" "the agent lists the pages"
expect "$(api POST /api/v1/pages '{"title":"Agent shifts","kind":"table"}')" "201" "the agent adds a table"
shifts_id="$(json_value data id)"
expect "$(api POST "/api/v1/tables/$shifts_id/fields" '{"name":"Rate","type":"number"}')" "201" "the agent adds a field"
expect "$(api POST "/api/v1/tables/$shifts_id/fields" '{"name":"Shift","type":"single_select","options":{"choices":["Day","Night"]}}')" "201" \
  "the agent adds a select field"

# A webhook on the agent's table, to a listener on a free port, before any row is added.
hook_port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
ruby -rsocket -e '
  server = TCPServer.new("127.0.0.1", Integer(ARGV[0]))
  File.write(ARGV[1] + ".ready", "")
  socket = server.accept
  head = []
  while (line = socket.gets) && line != "\r\n" do head << line end
  length = head.find { _1 =~ /\Acontent-length:/i }.split(":", 2).last.to_i
  body = socket.read(length)
  socket.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok")
  socket.close
  File.write(ARGV[1] + ".headers", head.join)
  File.write(ARGV[1], body)
' "$hook_port" "$scratch/hook" &
hook_pid=$!
tries=0
until [ -f "$scratch/hook.ready" ]; do
  tries=$((tries + 1)); [ "$tries" -lt 100 ] || fail "the webhook listener did not start"; sleep 0.1
done
jar="$scratch/m11-owner.txt"
expect "$(sign_in "$email" "$password")" "302 $base/" "the owner signs in for webhooks"
request GET /webhooks >/dev/null
owner_csrf="$(meta_token)"
added="$(request POST /webhooks -H "X-CSRF-Token: $owner_csrf" \
  --data-urlencode "webhook[url]=http://127.0.0.1:$hook_port/hook" --data-urlencode "webhook[events][]=row.created" \
  --data-urlencode "webhook[tables]=some" --data-urlencode "webhook[table_ids][]=$shifts_id" --data-urlencode "webhook[allow_private]=1")"
case "$added" in "302 $base/webhooks/"*) echo "ok: the owner adds a webhook to a local listener, allowing a private address" ;; *) fail "adding a webhook: got \"$added\"" ;; esac
request GET "${added#"302 $base"}" >/dev/null
hook_secret="$(sed -n 's/.*readonly value="\(whsec_[^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$hook_secret" ] || fail "the webhook's secret is not shown once"
echo "ok: the webhook's secret is shown once"

expect "$(api POST "/api/v1/tables/$shifts_id/rows" '{"rows":[{"values":{"Name":"Ann","Rate":40,"Shift":"Day"}},{"values":{"Name":"Bo","Rate":55,"Shift":"Night"}},{"values":{"Name":"Cy","Rate":35,"Shift":"Day"}}]}')" \
  "201" "the agent adds three rows"
ann_id="$(json_value data 0 id)"
expect "$(api PATCH "/api/v1/rows/$ann_id" '{"values":{"Rate":45},"expected":{"Rate":40}}')" "200" "the agent changes Ann's rate"
expect "$(json_value data values "$(json_value fields 1 key)")" "45" "the change reads back"
expect "$(api PATCH "/api/v1/rows/$ann_id" '{"values":{"Rate":50},"expected":{"Rate":40}}')" "409" "a change from a stale read answers 409"
api GET "/api/v1/tables/$shifts_id/rows?sort=-Rate&filter=%5B%7B%22field%22%3A%22Shift%22%2C%22op%22%3A%22is%22%2C%22value%22%3A%22Day%22%7D%5D" >/dev/null
expect "$(ruby -rjson -e 'b = JSON.parse(File.read(ARGV[0])); puts "#{b["data"].map { _1["title"] }.join(",")} #{b["total"]}"' "$scratch/body.html")" \
  "Ann,Cy 2" "the agent reads the day shift sorted by rate, highest first"

tries=0
until [ -s "$scratch/hook" ]; do
  tries=$((tries + 1)); [ "$tries" -lt 100 ] || fail "the webhook listener got nothing"; sleep 0.1
done
wait "$hook_pid" 2>/dev/null || true
expect "$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["event"]' "$scratch/hook")" "row.created" "the listener receives row.created"
signature="$(sed -n 's/^[Xx]-[Dd]atum-[Ss]ignature: *\([^[:space:]]*\).*/\1/p' "$scratch/hook.headers")"
expect "$(ruby -ropenssl -e 'puts "sha256=" + OpenSSL::HMAC.hexdigest("SHA256", ARGV[0], File.binread(ARGV[1]))' "$hook_secret" "$scratch/hook")" \
  "$signature" "the delivery's signature is the HMAC of its body with the secret"

created="$(request POST /pages -H "X-CSRF-Token: $owner_csrf")"
secret_id="${created##*/}"
expect "$(request PATCH "/pages/$secret_id/sharing" -H "X-CSRF-Token: $owner_csrf" --data-urlencode "restricted=1" | cut -d' ' -f1)" "302" \
  "the owner restricts a page to themselves"
expect "$(api GET "/api/v1/pages/$secret_id")" "404" "the restricted page is 404 to the agent"
request GET "/pages/$secret_id/sharing" >/dev/null
bot_id="$(sed -n 's/.*<option value="\([0-9]*\)">Live bot (agent of Owner)<\/option>.*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$bot_id" ] || fail "the share page does not offer the agent, marked with its owner"
echo "ok: the share page offers the agent, marked with its owner"
expect "$(request POST "/pages/$secret_id/shares" -H "X-CSRF-Token: $owner_csrf" --data-urlencode "member_id=$bot_id" --data-urlencode "level=view" | cut -d' ' -f1)" \
  "302" "the owner shares it with the agent"
expect "$(api GET "/api/v1/pages/$secret_id")" "200" "now the agent reads it"
jar="$scratch/cookies.txt"

expect "$(api POST /mcp '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"accept","version":"1"}}}')" \
  "200" "MCP initialize"
expect "$(json_value result serverInfo name)" "datum" "MCP names the server"
expect "$(api POST /mcp '{"jsonrpc":"2.0","method":"notifications/initialized"}')" "202" "MCP takes the initialized notification"
expect "$(api POST /mcp '{"jsonrpc":"2.0","id":2,"method":"tools/list"}')" "200" "MCP tools/list"
expect "$(ruby -rjson -e 'tools = JSON.parse(File.read(ARGV[0]))["result"]["tools"].map { _1["name"] }; puts %w[list_pages read_page update_page_body read_table list_rows read_row create_row update_row batch_rows add_comment list_events list_members search].all? { tools.include?(_1) } && tools.size >= 27' "$scratch/body.html")" \
  "true" "MCP lists the expanded v0.2.0 toolset"
got=$(api POST /mcp "{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"read_row\",\"arguments\":{\"id\":$ann_id}}}")
expect "$got" \
  "200" "MCP calls read_row"
expect "$(json_value result structuredContent data title)" "Ann" "the tool reads the row"
expect "$(curl -s -o /dev/null -w '%{http_code}' -X POST -H "Content-Type: application/json" --data '{"jsonrpc":"2.0","id":4,"method":"tools/list"}' "$base/mcp")" \
  "401" "MCP without a token answers 401"
! grep -qF -e "$agent_token" "$scratch/server.log" || fail "the agent's token is in the server log"
echo "ok: the agent's token is not in the server log"

# M14: the installable web app, signed out (a browser fetches the manifest
# without cookies). The manifest and the service worker are served with
# their own types; the service worker keeps only the offline page and the
# files it shows with, never a page, a row or an answer from the app.
served() { curl -s -o "$scratch/served" -w '%{http_code} %{content_type}' "$base$1"; }
case "$(served /manifest.webmanifest)" in "200 application/manifest+json"*) echo "ok: the manifest is served as a web app manifest" ;; *) fail "the manifest: got \"$(served /manifest.webmanifest)\"" ;; esac
expect "$(ruby -rjson -e 'm = JSON.parse(File.read(ARGV[0])); puts [ m["name"], m["display"], m["icons"].size ].join(" ")' "$scratch/served")" \
  "datum standalone 4" "the manifest names the app, opens it without browser chrome and lists its icons"
for icon in $(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["icons"].map { _1["src"] }' "$scratch/served"); do
  case "$(served "$icon")" in "200 image/"*) echo "ok: the icon $icon is served" ;; *) fail "the icon $icon: got \"$(served "$icon")\"" ;; esac
done
case "$(served /service-worker.js)" in "200 text/javascript"*) echo "ok: the service worker is served as JavaScript" ;; *) fail "the service worker: got \"$(served /service-worker.js)\"" ;; esac
grep -Eq 'cache\.put|\.put\(' "$scratch/served" && fail "the service worker stores answers as they pass"
offline_files="$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0])[/OFFLINE_FILES = (\[.*?\])/, 1])' "$scratch/served")"
[ -n "$offline_files" ] || fail "the service worker lists no offline files"
for file in $offline_files; do
  case "$file" in
    /offline | /icon.svg | /assets/*.css) ;;
    *) fail "the service worker keeps $file, which may hold a member's data" ;;
  esac
  case "$(served "$file")" in "200 "*) ;; *) fail "the offline file $file is not served" ;; esac
done
echo "ok: the service worker keeps only the offline page and its files"
served /offline >/dev/null
grep -q "You are offline" "$scratch/served" || fail "the offline page does not say it is offline"
grep -q 'csrf-token' "$scratch/served" && fail "the offline page carries a CSRF token"
echo "ok: the offline page holds nothing of a member's"

# M13: import, export and search. The owner imports a small CSV with one bad
# cell and reads the table and the report; exports the table's view and
# compares it with the expected text (a value starting with = or @ gets a ');
# and finds a word in a page restricted to them, which the editor cannot.
jar="$owner_jar"
request GET / >/dev/null
csrf="$(meta_token)"
printf 'Name,Price,Note\nPoster,1200,=SUM(1+1)\nFlyer,lots,@all\nDeck,12.5,plain\n' >"$scratch/m13 jobs.csv"
uploaded="$(request POST /imports -H "X-CSRF-Token: $csrf" -F "file=@$scratch/m13 jobs.csv;type=text/csv")"
case "$uploaded" in "302 $base/imports/"*) echo "ok: the owner uploads a CSV" ;; *) fail "uploading the CSV: got \"$uploaded\"" ;; esac
import_path="${uploaded#"302 $base"}"
tries=0
until request GET "$import_path" >/dev/null && grep -q 'name="import\[name\]"' "$scratch/body.html"; do
  tries=$((tries + 1))
  [ "$tries" -lt 120 ] || fail "the file was not read: $(sed -n 's/.*role="status">\([^<]*\).*/\1/p' "$scratch/body.html")"
  sleep 0.5
done
echo "ok: the file is read in the background and its preview shows"
expect "$(request PATCH "$import_path" -H "X-CSRF-Token: $csrf" --data-urlencode "import[name]=Imported jobs" \
  --data-urlencode "import[columns][1][type]=number")" "302 $base$import_path" "the owner names the table and makes Price a number"
expect "$(request POST "$import_path/start" -H "X-CSRF-Token: $csrf")" "302 $base$import_path" "the owner starts the import"
tries=0
until request GET "$import_path?frame=progress" >/dev/null && grep -q "Imported 3 rows into Imported jobs" "$scratch/body.html"; do
  tries=$((tries + 1))
  [ "$tries" -lt 120 ] || fail "the import did not finish: $(sed -n 's/.*role="status">\([^<]*\).*/\1/p' "$scratch/body.html")"
  sleep 0.5
done
echo "ok: the import finishes in the background"
imported_id="$(sed -n 's/.*href="\/pages\/\([0-9]*\)".*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$imported_id" ] || fail "the finished import does not link to its table"
request GET "/pages/$imported_id/rows.json" >/dev/null
expect "$(ruby -rjson -e 'body = JSON.parse(File.read(ARGV[0])); keys = body["fields"].map { _1["key"] }
  puts body["rows"].map { |row| keys.map { row["values"][_1] }.join(":") }.join(" ")' "$scratch/body.html")" \
  "Poster:1200:=SUM(1+1) Flyer::@all Deck:12.5:plain" "the table holds the good values, the bad cell blank, the formula as text"
request GET "$import_path/report.csv" >/dev/null
expect "$(ruby -e 'print File.read(ARGV[0]).dump' "$scratch/body.html")" \
  '"\uFEFFLine,Field,Value,Problem\n3,Price,lots,\"Price is not a number: write it like 1234.5 or 1,234.5.\"\n"' \
  "the report lists the bad cell by line and field, with the sentence"
request GET "/pages/$imported_id" >/dev/null
export_path="$(sed -n "s/.*href=\"\(\/pages\/$imported_id\/views\/[0-9]*\/export\)\".*/\1/p" "$scratch/body.html" | head -n 1)"
[ -n "$export_path" ] || fail "the table page offers no export"
expect "$(request GET "$export_path")" "200 " "the owner exports the view"
expect "$(ruby -e 'print File.read(ARGV[0]).dump' "$scratch/body.html")" \
  '"\uFEFFName,Price,Note\nPoster,1200,'"'"'=SUM(1+1)\nFlyer,,'"'"'@all\nDeck,12.5,plain\n"' \
  "the CSV matches the view, with = and @ neutralised"

created="$(request POST /pages -H "X-CSRF-Token: $csrf")"
vault_id="${created##*/}"
expect "$(request PATCH "/pages/$vault_id" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" \
  --data-urlencode "page[title]=Vault notes")" "204 " "the owner adds a page, Vault notes"
expect "$(request PATCH "/pages/$vault_id/body" -H "X-CSRF-Token: $csrf" -H "Accept: application/json" \
  --data-urlencode "page[body]=<p>The quartzite samples are here.</p>" --data-urlencode "page[body_version]=0")" "200 " "and writes in it"
expect "$(request PATCH "/pages/$vault_id/sharing" -H "X-CSRF-Token: $csrf" --data-urlencode "restricted=1")" \
  "302 $base/pages/$vault_id/sharing" "the owner restricts it to themselves"
expect "$(request GET /search -G --data-urlencode "q=quartz")" "200 " "the owner searches for quartz"
grep -q "href=\"/pages/$vault_id\"" "$scratch/body.html" || fail "the owner's search does not find Vault notes"
grep -q "<mark>quartzite</mark>" "$scratch/body.html" || fail "the owner's result has no snippet"
echo "ok: the owner finds the restricted page, with a snippet"
jar="$editor_jar"
expect "$(request GET /search -G --data-urlencode "q=quartz")" "200 " "the editor searches for quartz"
! grep -Eq "Vault notes|quartzite|/pages/$vault_id" "$scratch/body.html" || fail "the editor's search shows the restricted page"
grep -q "Nothing found" "$scratch/body.html" || fail "the editor's search does not say nothing was found"
expect "$(request GET /search -G --data-urlencode "q=quartz" --data-urlencode "frame=1")" "200 " "and in the header's box"
! grep -Eq "Vault notes|quartzite" "$scratch/body.html" || fail "the editor's header search shows the restricted page"
echo "ok: the editor finds nothing"
jar="$owner_jar"

# M12: rules, on a table and with an agent of their own, so nothing above
# counts: "when Status becomes Done, set Paid" fires when the agent changes
# Status through the API, and the change log names the rule; a rule that
# notifies the owner reaches their notifications; and two rules that set
# each other off stop at the depth limit with an error on the rule.
# Sign-ins are limited to 10 in 3 minutes from one address, which the checks
# above use up: an owner's session from them is reused when there is one.
jar="$scratch/m12-owner.txt"
[ ! -f "$scratch/m11-owner.txt" ] || cp "$scratch/m11-owner.txt" "$jar"
if [ "$(request GET /members)" = "200 " ]; then
  echo "ok: the owner's session carries on for rules"
else
  signed="$(sign_in "$email" "$password")"
  case "$signed" in "302 $base/session/new"*) fail "the owner could not sign in for rules" ;; "302 $base/"*) echo "ok: the owner signs in for rules" ;; *) fail "signing in for rules: got \"$signed\"" ;; esac
fi
request GET / >/dev/null
csrf="$(meta_token)"
created="$(request POST /tables -H "X-CSRF-Token: $csrf")"
case "$created" in "302 $base/pages/"*) echo "ok: the owner creates a table for rules" ;; *) fail "creating the rules' table: got \"$created\"" ;; esac
rules_table="${created##*/}"
rule_status="$(add_field "$rules_table" '{"name":"Status","type":"single_select","options":{"choices":["Open","Done"]}}' "the owner adds Status")"
rule_paid="$(add_field "$rules_table" '{"name":"Paid","type":"checkbox"}' "the owner adds Paid")"
rule_count="$(add_field "$rules_table" '{"name":"Count","type":"number"}' "the owner adds Count")"

# add_rule NAME KEY=VALUE...: sends the rule form as the owner; prints the new rule's id.
add_rule() {
  rule_name="$1"
  shift
  request GET "/pages/$rules_table/rules" >/dev/null
  rule_args=(--data-urlencode "authenticity_token=$(meta_token)" --data-urlencode "rule[name]=$rule_name")
  for pair in "$@"; do rule_args+=(--data-urlencode "rule[${pair%%=*}]=${pair#*=}"); done
  added="$(request POST "/pages/$rules_table/rules" "${rule_args[@]}")"
  case "$added" in "302 $base/pages/$rules_table/rules/"*) echo "ok: the owner adds the rule $rule_name" >&2 ;; *) fail "adding the rule $rule_name: got \"$added\"" ;; esac
  echo "${added##*/}"
}
request GET "/pages/$rules_table/rules" >/dev/null
owner_choice="$(sed -n 's/.*<option value="\(member:[0-9]*\)">Owner<\/option>.*/\1/p' "$scratch/body.html" | head -n 1)"
[ -n "$owner_choice" ] || fail "the rule form does not offer the owner to notify"
add_rule "Paid when done" trigger=changed "watch_field=$rule_status" op=is value=Done action=set_field "set_field=$rule_paid" set_value=ticked >/dev/null
add_rule "Tell the owner" trigger=changed "watch_field=$rule_status" op=is value=Done action=notify "notify=$owner_choice" "message={Name} is done" >/dev/null
add_rule "One to two" trigger=changed "watch_field=$rule_count" op== value=1 action=set_field "set_field=$rule_count" set_value=2 >/dev/null
two_to_one="$(add_rule "Two to one" trigger=changed "watch_field=$rule_count" op== value=2 action=set_field "set_field=$rule_count" set_value=1)"

rules_token="$(live_env bin/datum agent add --name "Rules bot" --owner "$email" --role editor 2>/dev/null)" || fail "bin/datum agent add did not add the rules' agent"
# rules_api METHOD PATH [JSON]: a request with the rules' agent's token; prints the status.
rules_api() {
  if [ $# -ge 3 ]; then
    curl -s -o "$scratch/body.html" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $rules_token" -H "Content-Type: application/json" --data "$3" "$base$2"
  else
    curl -s -o "$scratch/body.html" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $rules_token" "$base$2"
  fi
}
# eventually DESCRIPTION COMMAND...: tries the command for up to 20 seconds (the rules run in a job after the write).
eventually() {
  what="$1"
  shift
  tries=0
  until "$@" >/dev/null 2>&1; do
    tries=$((tries + 1)); [ "$tries" -lt 100 ] || fail "$what"; sleep 0.2
  done
  echo "ok: $what"
}
expect "$(rules_api POST "/api/v1/tables/$rules_table/rows" '{"values":{"Name":"Porch","Status":"Open","Count":0}}')" "201" "the agent adds Porch, Open"
porch="$(json_value data id)"
expect "$(rules_api PATCH "/api/v1/rows/$porch" '{"values":{"Status":"Done"}}')" "200" "the agent changes Status to Done through the API"
paid_now() { rules_api GET "/api/v1/rows/$porch" >/dev/null && [ "$(json_value data values "$rule_paid")" = "true" ]; }
eventually "Paid reads true: the rule set it" paid_now
request GET "/pages/$porch/activity" >/dev/null
grep -q "Rule: Paid when done ticked Paid" "$scratch/body.html" || fail "the change log does not name the rule"
echo "ok: the change log names the rule"
notified() { request GET /notifications >/dev/null && grep -q "Porch is done" "$scratch/body.html"; }
eventually "the owner's notifications have the rule's message" notified

expect "$(rules_api PATCH "/api/v1/rows/$porch" '{"values":{"Count":1}}')" "200" "the agent sets Count to 1, setting off two rules that set each other off"
stopped() { request GET "/pages/$rules_table/rules/$two_to_one" >/dev/null && grep -q "Stopped: the rule One to two set this rule off in a chain of rules setting each other off, 6 deep." "$scratch/body.html"; }
eventually "the chain stops at depth 5, with the error on the rule that would have run next" stopped
rules_api GET "/api/v1/rows/$porch" >/dev/null
expect "$(json_value data values "$rule_count")" "2" "Count holds the last write before the stop"
jar="$scratch/cookies.txt"

# M15: the v1 walk-through. The small-business hub (docs/PLAN.md §8) built
# through the API with the agent's token: three tables, their links, a
# lookup, three rollups, formulas, a board, a calendar and a public lead
# form, then rows, and two rules: an enquiry starts at Lead, and a deal's
# owner is told when it is won; the computed values, the board's columns,
# the calendar's month, an enquiry sent by the public and put at Lead, the
# won rule's notification, a search hit and a CSV export are read back; a
# viewer agent and a stranger are refused. Then a backup taken while rows
# are written restores into a new folder, and a second server started on it
# reads every row there when the backup began.

# api_table TITLE: a table added through the API; prints its id.
api_table() {
  got=$(api POST /api/v1/pages "{\"title\":\"$1\",\"kind\":\"table\"}")
  [ "$got" = 201 ] || fail "adding the table $1: $(cat "$scratch/body.html")"
  json_value data id
}
# api_field TABLE JSON: a field added through the API; prints its key.
api_field() {
  [ "$(api POST "/api/v1/tables/$1/fields" "$2")" = 201 ] || fail "adding the field $2: $(cat "$scratch/body.html")"
  json_value data key
}
# field_key TABLE NAME: a field's key, by its name.
field_key() {
  api GET "/api/v1/tables/$1" >/dev/null
  ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["data"]["fields"].find { _1["name"] == ARGV[1] }&.fetch("key")' "$scratch/body.html" "$2"
}
# api_rows TABLE JSON: rows added through the API; prints their ids.
api_rows() {
  got=$(api POST "/api/v1/tables/$1/rows" "{\"rows\":$2}")
  [ "$got" = 201 ] || fail "adding rows to $1: $(cat "$scratch/body.html")"
  ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["data"].map { _1["id"] }.join(" ")' "$scratch/body.html"
}
# value ROW NAME: a row's value of the field named NAME, as JSON.
value() {
  api GET "/api/v1/rows/$1" >/dev/null
  ruby -rjson -e 'b = JSON.parse(File.read(ARGV[0])); key = b["fields"].find { _1["name"] == ARGV[1] }["key"]; puts JSON.generate(b["data"]["values"][key])' "$scratch/body.html" "$2"
}
# titles: the titles and the total of the last list answered.
titles() { ruby -rjson -e 'b = JSON.parse(File.read(ARGV[0])); puts "#{b["data"].map { _1["title"] }.join(",")} #{b["total"]}"' "$scratch/body.html"; }

w_customers="$(api_table Customers)" w_deals="$(api_table Deals)" w_tasks="$(api_table Tasks)"
echo "ok: the agent adds the tables Customers, Deals and Tasks"
w_industry="$(api_field "$w_customers" '{"name":"Industry","type":"single_select","options":{"choices":["Software","Retail","Auto","Home services","Professional services","Health","Hospitality","Other"]}}')"
api_field "$w_customers" '{"name":"Phone","type":"phone"}' >/dev/null
w_customer="$(api_field "$w_deals" "{\"name\":\"Customer\",\"type\":\"link\",\"options\":{\"table\":$w_customers,\"many\":false}}")"
api_field "$w_deals" '{"name":"Stage","type":"single_select","options":{"choices":["Lead","Qualified","Proposal","Negotiation","Won","Lost"]}}' >/dev/null
api_field "$w_deals" '{"name":"Value","type":"currency"}' >/dev/null
api_field "$w_deals" '{"name":"Probability","type":"percent"}' >/dev/null
api_field "$w_deals" '{"name":"Expected close","type":"date"}' >/dev/null
api_field "$w_deals" '{"name":"Owner","type":"person"}' >/dev/null
api_field "$w_deals" '{"name":"Enquiry","type":"long_text"}' >/dev/null
api_field "$w_tasks" "{\"name\":\"Deal\",\"type\":\"link\",\"options\":{\"table\":$w_deals,\"many\":false}}" >/dev/null
api_field "$w_tasks" '{"name":"Due","type":"date"}' >/dev/null
api_field "$w_tasks" '{"name":"Done","type":"checkbox"}' >/dev/null
echo "ok: the agent adds the typed fields and two links"
api_field "$w_deals" '{"name":"Weighted value","type":"formula","options":{"formula":"{Value} * {Probability} / 100"}}' >/dev/null
api_field "$w_deals" "{\"name\":\"Industry\",\"type\":\"lookup\",\"options\":{\"link\":\"$w_customer\",\"field\":\"$w_industry\"}}" >/dev/null
w_won="$(api_field "$w_deals" '{"name":"Won value","type":"formula","options":{"formula":"IF({Stage} = \"Won\", {Value}, 0)"}}')"
w_open="$(api_field "$w_deals" '{"name":"Open","type":"formula","options":{"formula":"IF(OR({Stage} = \"Won\", {Stage} = \"Lost\"), 0, 1)"}}')"
w_task_open="$(api_field "$w_tasks" '{"name":"Open","type":"formula","options":{"formula":"IF({Done}, 0, 1)"}}')"
api_field "$w_deals" "{\"name\":\"Open tasks\",\"type\":\"rollup\",\"options\":{\"link\":\"$(field_key "$w_deals" Tasks)\",\"field\":\"$w_task_open\",\"function\":\"sum\"}}" >/dev/null
api_field "$w_customers" "{\"name\":\"Won value\",\"type\":\"rollup\",\"options\":{\"link\":\"$(field_key "$w_customers" Deals)\",\"field\":\"$w_won\",\"function\":\"sum\"}}" >/dev/null
api_field "$w_customers" "{\"name\":\"Open deals\",\"type\":\"rollup\",\"options\":{\"link\":\"$(field_key "$w_customers" Deals)\",\"field\":\"$w_open\",\"function\":\"sum\"}}" >/dev/null
echo "ok: the agent adds Weighted value = {Value} * {Probability} / 100, the customer's industry looked up on Deals, won value and open deals rolled up onto Customers, and open tasks onto Deals"

expect "$(api POST "/api/v1/tables/$w_deals/views" '{"layout":"board","name":"Pipeline","group_by":{"field":"Stage"}}')" "201" "the agent adds a board of Deals by stage"
w_board="$(json_value data id)"
expect "$(api POST "/api/v1/tables/$w_tasks/views" '{"layout":"calendar","name":"Calendar","date_field":"Due"}')" "201" "the agent adds a calendar of Tasks by due date"
w_calendar="$(json_value data id)"
expect "$(api POST "/api/v1/tables/$w_deals/views" '{"layout":"form","name":"New lead"}')" "201" "the agent adds a lead form"
w_form="$(json_value data id)"
expect "$(api PATCH "/api/v1/views/$w_form" '{"form":{"field":{"key":"Name","label":"What can we help with?","required":true}}}')" "200" "the agent words the form's first question"
expect "$(api POST "/api/v1/views/$w_form/form_link")" "201" "the agent switches on the form's public link"
w_form_path="$(json_value data url)"
w_form_path="${w_form_path#"$base"}"
# The rules: rules have no API in v1, so the owner adds them on the rule
# screen (the M12 checks' add_rule, with the owner's session from them).
jar="$scratch/m12-owner.txt"
rules_table="$w_deals"
add_rule "Enquiries start as leads" trigger=changed "watch_field=$(field_key "$w_deals" Enquiry)" op=is_not_empty \
  action=set_field "set_field=$(field_key "$w_deals" Stage)" set_value=Lead >/dev/null
add_rule "Tell the owner when a deal is won" trigger=changed "watch_field=$(field_key "$w_deals" Stage)" op=is value=Won \
  action=notify "notify=field:$(field_key "$w_deals" Owner)" "message={Name} is won, says the walk-through" >/dev/null
jar="$scratch/cookies.txt"

set -- $(api_rows "$w_customers" "[{\"values\":{\"Name\":\"Quillfeather Apps\",\"Industry\":\"Software\",\"Phone\":\"555-0100\"}},{\"values\":{\"Name\":\"Copperkettle Bakery\",\"Industry\":\"Retail\",\"Phone\":\"555-0101\"}}]")
w_quill="$1" w_bakery="$2"
set -- $(api_rows "$w_deals" "[{\"values\":{\"Name\":\"Website refresh\",\"Stage\":\"Proposal\",\"Value\":6000,\"Probability\":50,\"Expected close\":\"2026-12-10\",\"Owner\":\"$email\",\"Customer\":[$w_quill]}},
  {\"values\":{\"Name\":\"IT support plan\",\"Stage\":\"Won\",\"Value\":2400,\"Probability\":100,\"Expected close\":\"2026-11-20\",\"Owner\":\"$email\",\"Customer\":[$w_quill]}},
  {\"values\":{\"Name\":\"Point-of-sale setup\",\"Stage\":\"Lead\",\"Value\":3500,\"Probability\":10,\"Expected close\":\"2027-01-15\",\"Owner\":\"$email\",\"Customer\":[$w_bakery]}}]")
w_website="$1" w_support="$2" w_till="$3"
set -- $(api_rows "$w_tasks" "[{\"values\":{\"Name\":\"Send the proposal\",\"Deal\":[$w_website],\"Due\":\"2026-11-25\",\"Done\":true}},
  {\"values\":{\"Name\":\"Follow up on the proposal\",\"Deal\":[$w_website],\"Due\":\"2026-12-03\"}},{\"values\":{\"Name\":\"Kickoff meeting\",\"Deal\":[$w_support],\"Due\":\"2026-11-27\"}}]")
w_follow_up="$2"
echo "ok: the agent adds 2 customers, 3 deals and 3 tasks"

expect "$(value "$w_website" "Weighted value")" "3000" "Website refresh is weighted 6000 × 50% = 3000"
expect "$(value "$w_website" Industry)" "[$(value "$w_quill" Industry)]" "Website refresh looks up its customer's industry"
expect "$(value "$w_website" "Open tasks")" "1" "Website refresh has 1 open task"
expect "$(value "$w_quill" "Won value")" "2400" "Quillfeather Apps' won value rolls up to 2400"
expect "$(value "$w_quill" "Open deals")" "1" "and it has 1 open deal"
expect "$(api PATCH "/api/v1/rows/$w_website" '{"values":{"Probability":75}}')" "200" "the agent raises Website refresh to 75%"
expect "$(value "$w_website" "Weighted value")" "4500" "and its weighted value follows: 6000 × 75% = 4500"
expect "$(api PATCH "/api/v1/rows/$w_follow_up" '{"values":{"Done":true}}')" "200" "the agent ticks the follow-up done"
expect "$(value "$w_website" "Open tasks")" "0" "and Website refresh has no open tasks"

api GET "/api/v1/views/$w_board/board" >/dev/null
expect "$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["data"]["columns"].map { "#{_1["name"]} #{_1["count"]}" }.join(", ")' "$scratch/body.html")" \
  "Lead 1, Qualified 0, Proposal 1, Negotiation 0, Won 1, Lost 0, No value 0" "the board's columns read back with their counts"
api GET "/api/v1/views/$w_calendar/calendar?from=2026-11-01&to=2026-12-01" >/dev/null
expect "$(titles)" "Send the proposal,Kickoff meeting 2" "the calendar's November holds Send the proposal and Kickoff meeting"

jar="$scratch/public.txt"
expect "$(request POST "$w_form_path" --data-urlencode "values[$(field_key "$w_deals" Name)]=Online booking for a salon" \
  --data-urlencode "values[$(field_key "$w_deals" Enquiry)]=Rhea, 555-0150: we want clients to book online.")" \
  "303 $base/public/form?sent=1&token=${w_form_path#/public/form?token=}" "signed out, the public sends an enquiry"
jar="$scratch/cookies.txt"
api GET "/api/v1/tables/$w_deals/rows?filter=%5B%7B%22field%22%3A%22Name%22%2C%22op%22%3A%22is%22%2C%22value%22%3A%22Online%20booking%20for%20a%20salon%22%7D%5D" >/dev/null
expect "$(titles)" "Online booking for a salon 1" "the enquiry is a new deal"
w_enquiry="$(json_value data 0 id)"
w_lead="$(value "$w_till" Stage)"
is_lead() { [ "$(value "$w_enquiry" Stage)" = "$w_lead" ]; }
eventually "the rule puts the enquiry at the stage Lead" is_lead
expect "$(api PATCH "/api/v1/rows/$w_website" '{"values":{"Stage":"Won"}}')" "200" "the agent marks Website refresh Won"
expect "$(value "$w_quill" "Won value")" "8400" "Quillfeather Apps' won value follows: 2400 + 6000 = 8400"
expect "$(value "$w_quill" "Open deals")" "0" "and it has no open deals"
jar="$scratch/m12-owner.txt"
eventually "the rule tells the deal's owner: Website refresh is won" \
  sh -c 'curl -s -b "$1" "$2/notifications" | grep -q "Website refresh is won, says the walk-through"' sh "$jar" "$base"
jar="$scratch/cookies.txt"

expect "$(api GET "/api/v1/search?q=quillfeath")" "200" "the agent searches for quillfeath"
expect "$(titles)" "Quillfeather Apps 1" "the search finds Quillfeather Apps"
api GET "/api/v1/tables/$w_tasks" >/dev/null
w_tasks_view="$(json_value data views 0 id)"
expect "$(api GET "/api/v1/views/$w_tasks_view/export")" "200" "the agent exports Tasks as CSV"
expect "$(ruby -e 'print File.read(ARGV[0]).dump' "$scratch/body.html")" \
  '"\uFEFFName,Deal,Due,Done,Open\nSend the proposal,Website refresh,2026-11-25,Yes,0\nFollow up on the proposal,Website refresh,2026-12-03,Yes,0\nKickoff meeting,IT support plan,2026-11-27,,1\n"' \
  "the CSV holds the tasks with their deals and due dates"

reader_token="$(live_env bin/datum agent add --name "Reader bot" --owner "$email" --role viewer 2>/dev/null)" || fail "bin/datum agent add did not add the viewer agent"
# as_reader METHOD PATH [JSON]: api, with the viewer agent's token.
as_reader() {
  own_token="$agent_token" agent_token="$reader_token"
  api "$@"
  agent_token="$own_token"
}
expect "$(as_reader GET "/api/v1/rows/$w_website")" "200" "a viewer agent reads a deal"
expect "$(as_reader PATCH "/api/v1/rows/$w_website" '{"values":{"Value":1}}')" "404" "but cannot change it"
expect "$(as_reader POST "/api/v1/tables/$w_deals/views" '{"layout":"grid"}')" "404" "nor add a view"
expect "$(curl -s -o /dev/null -w '%{http_code}' "$base/api/v1/tables/$w_deals")" "401" "a stranger without a token gets 401"
expect "$(curl -s -o /dev/null -w '%{http_code}' -H "Authorization: Bearer datum_not_a_token" "$base/api/v1/tables/$w_deals")" "401" "and with a made-up token"
expect "$(api DELETE "/api/v1/views/$w_form/form_link")" "200" "the agent switches the form's link off"
expect "$(curl -s -o /dev/null -w '%{http_code}' "$base$w_form_path")" "404" "and a stranger holding it gets 404"
expect "$(value "$w_website" Value)" "6000" "nothing the refused requests sent was written"

# Backup and restore: rows written in a loop while bin/datum backup runs.
w_log="$(api_table "Backup log")"
writer_token="$(live_env bin/datum agent add --name "Writer bot" --owner "$email" --role editor 2>/dev/null)" || fail "bin/datum agent add did not add the writer"
( i=0
  while [ ! -f "$scratch/stop-writing" ]; do
    curl -s -o /dev/null -X POST -H "Authorization: Bearer $writer_token" -H "Content-Type: application/json" \
      --data "{\"values\":{\"Name\":\"Entry $i\"}}" "$base/api/v1/tables/$w_log/rows"
    i=$((i + 1))
    sleep 0.1 # under the token's rate limit, so it is still writing when the backup runs
  done ) &
writer_pid=$!
tries=0
until api GET "/api/v1/tables/$w_log/rows?limit=1" >/dev/null && [ "$(json_value total)" -ge 20 ]; do
  tries=$((tries + 1)); [ "$tries" -lt 100 ] || fail "the writer added no rows"; sleep 0.1
done
api GET "/api/v1/tables/$w_log/rows?limit=1" >/dev/null
at_start="$(json_value total)"
live_env bin/datum backup "$scratch/backup" >/dev/null || fail "bin/datum backup failed"
echo "ok: bin/datum backup copies the data while rows are being written ($at_start rows when it began)"
touch "$scratch/stop-writing"
wait "$writer_pid" 2>/dev/null || true
! live_env bin/datum restore "$scratch/backup" >/dev/null 2>"$scratch/restore.err" || fail "a restore into the live data folder was not refused"
grep -q "already holds data" "$scratch/restore.err" || fail "the refusal does not say why: $(cat "$scratch/restore.err")"
echo "ok: a restore into a folder that holds data is refused"
env RAILS_ENV=development DATUM_DATA="$scratch/restored" bin/datum restore "$scratch/backup" >/dev/null || fail "bin/datum restore failed"
echo "ok: bin/datum restore checks the backup's checksums and puts it into a new folder"
stop_server
live_data="$scratch/restored"
start_server
echo "ok: a second server starts on the restored folder"
api GET "/api/v1/tables/$w_log/rows?limit=1" >/dev/null
[ "$(json_value total)" -ge "$at_start" ] || fail "the restored table has $(json_value total) rows, fewer than the $at_start there when the backup began"
api GET "/api/v1/tables/$w_log/rows?filter=%5B%7B%22field%22%3A%22Name%22%2C%22op%22%3A%22is%22%2C%22value%22%3A%22Entry%20$((at_start - 1))%22%7D%5D" >/dev/null
expect "$(titles)" "Entry $((at_start - 1)) 1" "the restored data holds every row there when the backup began"
expect "$(value "$w_website" "Weighted value")" "4500" "and the walk-through's deals, with their computed values"

stop_server

echo "== system tests"
system_status=0
wait "$system_pid" || system_status=$?
system_pid=""
cat "$scratch/system.log"
[ ! -f "$scratch/system.seconds" ] || echo "The system tests took $(cat "$scratch/system.seconds") seconds; their limit is $SYSTEM_LIMIT."
[ "$system_status" -ne 124 ] || fail "the system tests did not finish within $SYSTEM_LIMIT seconds"
[ "$system_status" -eq 0 ] || fail "the system tests failed"

echo "accept: PASS${half:+ (half $half of 2 of the system tests)}"
finished=yes
