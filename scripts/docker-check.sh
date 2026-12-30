#!/usr/bin/env bash
# M15: the Docker image and compose.yml, end to end, with the commands
# docs/INSTALL.md, docs/getting-started/backup.md and
# docs/getting-started/updating.md give. It builds the image, starts it with compose on a
# free port with a scratch volume and network, sets up the owner through the
# setup screen, adds a row, restarts the container and rebuilds the image and
# reads the row back each time, backs up to an archive the calling user owns
# (twice in a row) and restores it (into a brand-new volume, and over the old one), resets the owner's password,
# sends forged addresses through each setup the guide describes, checks no
# link token reaches the log, the code cannot be changed by the app, a full
# disk keeps reads working, and no key or database is in the image's layers.
# It takes a few minutes, so it runs by hand and in a manually dispatched CI
# job, never in scripts/accept.sh. Needs Docker with compose, curl and ruby.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
project="datum-check-$$"
port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
base="http://127.0.0.1:$port"
# A network range of its own, so it never clashes with a real install's.
octet=$((200 + $$ % 50))
gateway="172.31.$octet.1"
export DATUM_PORT="127.0.0.1:$port" COMPOSE_PROJECT_NAME="$project" DATUM_SUBNET="172.31.$octet.0/24"

fail() {
  echo "docker-check: FAIL: $*" >&2
  docker compose logs --no-color --tail 80 >&2 2>/dev/null || true
  exit 1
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
  docker rm -f "$project-full" >/dev/null 2>&1 || true
  compose down --volumes --rmi all >/dev/null 2>&1 || true
  rm -rf "$scratch" "backups/$project" || echo "docker-check: could not remove backups/$project" >&2
  [ -n "${made_backups:-}" ] && rmdir backups 2>/dev/null || true
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT

# The image built here gets the project's name, never a shared tag.
cat >"$scratch/compose.override.yml" <<YAML
services:
  datum:
    image: $project:latest
YAML
compose() { docker compose -f compose.yml -f "$scratch/compose.override.yml" "$@"; }

# wait_healthy: until the container answers /up.
wait_healthy() {
  tries=0
  until curl -fs -o /dev/null "$base/up"; do
    tries=$((tries + 1))
    [ "$tries" -lt 120 ] || fail "datum did not answer on $base"
    sleep 1
  done
}

jar="$scratch/cookies.txt"
request() {
  method="$1" path="$2"
  shift 2
  curl -s -o "$scratch/body.html" -w '%{http_code} %{redirect_url}' -b "$jar" -c "$jar" -X "$method" "$@" "$base$path"
}
csrf_token() { sed -n 's/.*name="authenticity_token" value="\([^"]*\)".*/\1/p' "$scratch/body.html" | head -n 1; }

api() {
  if [ $# -ge 3 ]; then
    curl -s -o "$scratch/body.json" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $token" -H "Content-Type: application/json" --data "$3" "$base$2"
  else
    curl -s -o "$scratch/body.json" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $token" "$base$2"
  fi
}
json_value() { ruby -rjson -e 'puts JSON.parse(File.read(ARGV.shift)).dig(*ARGV.map { |k| k.match?(/\A\d+\z/) ? k.to_i : k })' "$scratch/body.json" "$@"; }

# seen_as PROBE: the address datum logged for the request to /session/new?probe=PROBE.
seen_as() {
  tries=0
  until compose logs --no-color datum 2>/dev/null | grep -q "probe=$1\" for "; do
    tries=$((tries + 1)); [ "$tries" -lt 50 ] || fail "no request with probe=$1 in the log"; sleep 0.2
  done
  compose logs --no-color datum 2>/dev/null | sed -n "s/.*probe=$1\" for \([0-9a-f.:]*\) .*/\1/p" | tail -n 1
}
# The guide's backup command: an archive on standard output that this shell
# writes, named by date and time; prints the file's name.
back_up() {
  file="backups/$project/datum-$(date +%Y-%m-%d-%H%M%S).tar"
  (umask 077 && compose exec -T datum bin/datum backup - > "$file") || fail "the backup $file failed"
  echo "$file"
}

echo "== build and first run (docker compose up -d --build)"
compose up -d --build --quiet-pull 2>&1 | tail -n 3
wait_healthy
echo "ok: the container answers /up on $base"
expect "$(request GET /)" "302 $base/setup" "a fresh install sends the first visit to the setup screen"
request GET /setup >/dev/null
grep -q "Set up datum" "$scratch/body.html" || fail "the setup screen does not say Set up datum"
expect "$(request POST /setup --data-urlencode "authenticity_token=$(csrf_token)" --data-urlencode "member[name]=Owner" \
  --data-urlencode "member[email]=owner@example.com" --data-urlencode "member[password]=correct horse battery" \
  --data-urlencode "member[password_confirmation]=correct horse battery")" "302 $base/" "the setup screen makes the owner and signs them in"
expect "$(compose exec -T datum sh -c 'stat -c %a /data/secret_key_base')" "600" "the first start made the secret key in the volume, readable by datum alone"
[ "$(compose exec -T datum sh -c 'id -u')" != "0" ] || fail "the app runs as root"
echo "ok: the app runs as a user that is not root"

token="$(compose exec -T datum bin/datum agent add --name "Check bot" --owner owner@example.com --role editor 2>/dev/null | tr -d '\r')"
case "$token" in datum_*) echo "ok: docker compose exec datum bin/datum agent add prints a token" ;; *) fail "no token: $token" ;; esac
expect "$(api POST /api/v1/pages '{"title":"Survivors","kind":"table"}')" "201" "the agent adds a table"
table="$(json_value data id)"
expect "$(api POST "/api/v1/tables/$table/rows" '{"values":{"Name":"Still here"}}')" "201" "and a row"
row="$(json_value data id)"
marker="linktoken$$marker"
curl -s -o /dev/null "$base/public?token=$marker"
curl -s -o /dev/null "$base/public/form?token=$marker"
sleep 1
! compose logs --no-color datum 2>/dev/null | grep -Eq -e "$token|$marker" || fail "a token is in the container's log"
echo "ok: the container logs to standard output, and neither an API token nor a link's token is in it"
curl -s -o /dev/null -H "X-Forwarded-For: 203.0.113.66" "$base/session/new?probe=direct"
expect "$(seen_as direct)" "$gateway" "used directly, a forged X-Forwarded-For is ignored: datum logs the address the request came from"

compose exec -T datum sh -c 'test -f /rails/docs/API.md && test ! -e /rails/desktop && test ! -e /rails/site' \
  || fail "the image must include docs/API.md and exclude desktop and site"
compose exec -T datum sh -c 'touch /rails/app/written' 2>/dev/null && fail "the app could change its own code"
compose exec -T datum sh -c 'touch /rails/tmp/written && rm /rails/tmp/written' || fail "the app cannot write its tmp folder"
echo "ok: the app cannot change its own code; it writes only tmp, log and the data volume"

echo "== restart and rebuild"
compose restart datum >/dev/null 2>&1
wait_healthy
expect "$(api GET "/api/v1/rows/$row")" "200" "after docker compose restart, the row reads back"
expect "$(json_value data title)" "Still here" "with its value"
compose up -d --build --force-recreate 2>&1 | tail -n 1
wait_healthy
expect "$(api GET "/api/v1/rows/$row")" "200" "after the image is rebuilt and the container made again, the row reads back"
expect "$(request GET /)" "200 " "and the owner's session still works: the secret key is the volume's"

echo "== backup, restore and a lost password"
# The guide's commands, in backups/ beside compose.yml (made here if missing,
# and only this check's own folder in it removed afterwards).
[ -d backups ] || made_backups=1
mkdir -p "backups/$project"
first="$(back_up)"
sleep 1
second="$(back_up)"
echo "ok: the guide's backup command writes an archive beside compose.yml, and twice in a row too ($first, $second)"
# Whatever this machine's user is (uid $(id -u) here; 1001 on CI), the file is
# theirs alone: they can read it, copy it and delete it without sudo.
owner="$(stat -c %u "$second" 2>/dev/null || stat -f %u "$second")"
mode="$(stat -c %a "$second" 2>/dev/null || stat -f %Lp "$second")"
expect "$owner $mode" "$(id -u) 600" "the archive belongs to the user who ran the command (uid $(id -u)), and to them alone"
tar -xOf "$second" manifest.json | grep -q '"datum"' || fail "the archive's manifest cannot be read"
echo "ok: they can read its manifest"
cp "$first" "$scratch/copied.tar" && rm "$first" || fail "the user cannot copy or delete their own backup"
echo "ok: and copy it and delete it"

expect "$(api DELETE "/api/v1/rows/$row")" "200" "the row is deleted after the backup"
compose down --volumes >/dev/null 2>&1
compose run --rm -T datum bin/datum restore - < "$second" >/dev/null || fail "a restore into a brand-new volume was refused"
compose up -d 2>&1 | tail -n 1
wait_healthy
expect "$(api GET "/api/v1/rows/$row")" "200" "restored from the archive into a brand-new volume without --replace, the deleted row is back"
expect "$(request GET /)" "302 $base/session/new" "and the owner is signed out: a restore ends the backup's sessions"

expect "$(api DELETE "/api/v1/rows/$row")" "200" "the row is deleted again"
compose stop datum >/dev/null 2>&1
compose run --rm -T datum bin/datum restore - --replace < "$second" >/dev/null || fail "the restore with --replace failed"
compose start datum >/dev/null 2>&1
wait_healthy
expect "$(api GET "/api/v1/rows/$row")" "200" "after bin/datum restore - --replace over the old volume, the row is back"

printf 'a brand new password\n' | compose exec -T datum bin/datum member password --email owner@example.com >/dev/null
rm -f "$jar"
request GET /session/new >/dev/null
expect "$(request POST /session --data-urlencode "authenticity_token=$(csrf_token)" --data-urlencode "email=owner@example.com" \
  --data-urlencode "password=a brand new password")" "302 $base/" "docker compose exec datum bin/datum member password resets a lost owner password"

compose exec -T datum bin/datum help | grep -q "backup DIR" || fail "bin/datum help in the container does not list backup"
echo "ok: docker compose exec datum bin/datum help lists the commands"

echo "== behind a proxy or tunnel on this computer, over HTTPS"
# As the guide sets it: published on 127.0.0.1 only, the gateway trusted.
DATUM_URL="https://datum.example.test" DATUM_TRUSTED_PROXIES="$gateway" compose up -d 2>&1 | tail -n 1
wait_healthy
case "$(compose port datum 80)" in 127.0.0.1:*) echo "ok: the port is published on 127.0.0.1 only: nothing on the network reaches datum round the proxy" ;; *) fail "published on $(compose port datum 80)" ;; esac
proxy() { curl -s -o /dev/null -w '%{http_code} %{redirect_url}' -H "Host: datum.example.test" "$@"; }
expect "$(proxy -H "X-Forwarded-For: 203.0.113.77" -H "X-Forwarded-Proto: https" "$base/session/new?probe=proxied")" "200 " "the proxy passes a visitor on"
expect "$(seen_as proxied)" "203.0.113.77" "and datum logs the visitor's address the proxy names"
expect "$(proxy -H "X-Forwarded-Proto: http" "$base/session/new?x=1")" "301 https://datum.example.test/session/new?x=1" \
  "a request the proxy got over plain HTTP is sent to HTTPS"
case "$(curl -s -D - -o /dev/null -H 'Host: datum.example.test' "$base/session/new")" in
  *[Ss]trict-[Tt]ransport-[Ss]ecurity*) echo "ok: and browsers are told to keep to HTTPS" ;;
  *) fail "no Strict-Transport-Security header with DATUM_URL=https://..." ;;
esac
expect "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: elsewhere.test' "$base/session/new")" "403" "another host name is refused"
# Another machine on datum's network, not the proxy, forging the header.
docker run --rm --network "${project}_default" --entrypoint curl "$project:latest" -s -o /dev/null \
  -H "Host: datum.example.test" -H "X-Forwarded-For: 203.0.113.88" "http://datum/session/new?probe=forged" || fail "the other machine could not reach datum"
case "$(seen_as forged)" in
  203.0.113.88 | "$gateway") fail "a forged X-Forwarded-For from another machine was believed" ;;
  172.31.$octet.*) echo "ok: from another machine, a forged X-Forwarded-For is ignored: datum logs where it came from" ;;
  *) fail "unexpected address for the forged request: $(seen_as forged)" ;;
esac
DATUM_URL="" DATUM_TRUSTED_PROXIES="" compose up -d 2>&1 | tail -n 1
wait_healthy

echo "== a full disk"
# A data folder of 24 MB, filled to the last byte once datum runs on it.
full_port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
docker run -d --name "$project-full" --tmpfs /data:size=24m,uid=1000,gid=1000,mode=0700 -p "127.0.0.1:$full_port:80" "$project:latest" >/dev/null
full_base="http://127.0.0.1:$full_port"
tries=0
until curl -fs -o /dev/null "$full_base/up"; do tries=$((tries + 1)); [ "$tries" -lt 120 ] || fail "the full-disk container did not start"; sleep 1; done
printf 'correct horse battery\n' | docker exec -i "$project-full" bin/datum member add --name Owner --email owner@example.com --role owner >/dev/null
full_token="$(docker exec "$project-full" bin/datum agent add --name Bot --owner owner@example.com --role editor 2>/dev/null)"
full_api() { curl -s -o "$scratch/full.json" -w '%{http_code}' -X "$1" -H "Authorization: Bearer $full_token" -H "Content-Type: application/json" ${3:+--data "$3"} "$full_base$2"; }
expect "$(full_api POST /api/v1/pages '{"title":"Notes","kind":"table"}')" "201" "datum runs on a small volume"
full_table="$(ruby -rjson -e 'puts JSON.parse(File.read(ARGV[0]))["data"]["id"]' "$scratch/full.json")"
docker exec "$project-full" sh -c 'dd if=/dev/zero of=/data/filler bs=1M 2>/dev/null; true'
expect "$(full_api GET "/api/v1/tables/$full_table")" "200" "with the disk full, reading works"
expect "$(curl -s -o /dev/null -w '%{http_code}' "$full_base/session/new")" "200" "and the sign-in page opens"
expect "$(full_api POST "/api/v1/tables/$full_table/rows" '{"values":{"Name":"One more"}}')" "507" "a change answers 507"
grep -q "The disk datum stores its data on is full. Free some space; nothing was lost." "$scratch/full.json" || fail "the 507 does not say why: $(cat "$scratch/full.json")"
echo "ok: and says the disk is full and nothing was lost"
docker rm -f "$project-full" >/dev/null

echo "== the image holds no key or database"
docker save "$project:latest" -o "$scratch/image.tar"
mkdir "$scratch/image"
tar -xf "$scratch/image.tar" -C "$scratch/image"
found=""
for layer in $(find "$scratch/image" -type f \( -name '*.tar' -o -path '*/blobs/sha256/*' \)); do
  names="$(tar -tf "$layer" 2>/dev/null | grep -E '(\.sqlite3|master\.key|secret_key_base|local_secret\.txt|\.env)$' || true)"
  [ -z "$names" ] || found="$found $names"
done
[ -z "$found" ] || fail "the image's layers hold:$found"
echo "ok: no layer of the image holds a database, a key (the build's throwaway one too) or an .env file"

echo "docker-check: PASS"
finished=yes
