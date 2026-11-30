#!/usr/bin/env bash
# M15: the Docker image and compose.yml, end to end, with the commands
# docs/INSTALL.md gives. It builds the image, starts it with compose on a
# free port with a scratch volume, sets up the owner through the setup
# screen, adds a row, restarts the container and rebuilds the image and reads
# the row back each time, backs up and restores, resets the owner's password,
# and checks that no key or database is in the image's layers. It takes a few
# minutes, so it runs by hand and in a manually dispatched CI job, never in
# scripts/accept.sh. Needs Docker with compose, curl and ruby.
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
project="datum-check-$$"
port="$(ruby -rsocket -e 'puts TCPServer.new("127.0.0.1", 0).addr[1]')"
base="http://127.0.0.1:$port"
export DATUM_PORT="127.0.0.1:$port" COMPOSE_PROJECT_NAME="$project"

fail() {
  echo "docker-check: FAIL: $*" >&2
  docker compose logs --no-color --tail 80 >&2 2>/dev/null || true
  exit 1
}

expect() {
  [ "$1" = "$2" ] || fail "$3: expected \"$2\", got \"$1\""
  echo "ok: $3"
}

cleanup() {
  compose down --volumes --rmi all >/dev/null 2>&1 || true
  rm -rf "$scratch" "backups/$project"
  [ -n "${made_backups:-}" ] && rmdir backups 2>/dev/null || true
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
! compose logs --no-color datum 2>/dev/null | grep -q "$token" || fail "the token is in the container's log"
echo "ok: the container logs to standard output without the token"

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
mkdir -p backups
mkdir -p "backups/$project"
chmod 777 "backups/$project" # the container's user writes here, whatever this machine's user is
compose run --rm -T -v ./backups:/backups datum bin/datum backup "/backups/$project/$(date +%Y-%m-%d)" >/dev/null
nightly="$(date +%Y-%m-%d)"
[ -f "backups/$project/$nightly/manifest.json" ] || fail "the backup has no manifest"
echo "ok: docker compose run --rm -v ./backups:/backups datum bin/datum backup writes a backup beside compose.yml"
expect "$(api DELETE "/api/v1/rows/$row")" "200" "the row is deleted after the backup"
compose stop datum >/dev/null 2>&1
compose run --rm -T -v ./backups:/backups datum bin/datum restore "/backups/$project/$nightly" --replace >/dev/null
compose start datum >/dev/null 2>&1
wait_healthy
expect "$(api GET "/api/v1/rows/$row")" "200" "after bin/datum restore --replace, the deleted row is back"

printf 'a brand new password\n' | compose exec -T datum bin/datum member password --email owner@example.com >/dev/null
rm -f "$jar"
request GET /session/new >/dev/null
expect "$(request POST /session --data-urlencode "authenticity_token=$(csrf_token)" --data-urlencode "email=owner@example.com" \
  --data-urlencode "password=a brand new password")" "302 $base/" "docker compose exec datum bin/datum member password resets a lost owner password"

compose exec -T datum bin/datum help | grep -q "backup DIR" || fail "bin/datum help in the container does not list backup"
echo "ok: docker compose exec datum bin/datum help lists the commands"

echo "== behind HTTPS (DATUM_URL, DATUM_TRUSTED_PROXIES)"
DATUM_URL="https://datum.example.test" DATUM_TRUSTED_PROXIES=private compose up -d 2>&1 | tail -n 1
wait_healthy
expect "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: datum.example.test' "$base/session/new")" "200" "with DATUM_URL, its host is served (the proxy ends TLS)"
case "$(curl -s -D - -o /dev/null -H 'Host: datum.example.test' "$base/session/new")" in
  *[Ss]trict-[Tt]ransport-[Ss]ecurity*) echo "ok: and browsers are told to keep to HTTPS" ;;
  *) fail "no Strict-Transport-Security header with DATUM_URL=https://..." ;;
esac
expect "$(curl -s -o /dev/null -w '%{http_code}' -H 'Host: elsewhere.test' "$base/session/new")" "403" "another host name is refused"
DATUM_URL="" DATUM_TRUSTED_PROXIES="" compose up -d 2>&1 | tail -n 1
wait_healthy

echo "== the image holds no key or database"
docker save "$project:latest" -o "$scratch/image.tar"
mkdir "$scratch/image"
tar -xf "$scratch/image.tar" -C "$scratch/image"
found=""
for layer in $(find "$scratch/image" -type f \( -name '*.tar' -o -path '*/blobs/sha256/*' \)); do
  names="$(tar -tf "$layer" 2>/dev/null | grep -E '(\.sqlite3|master\.key|secret_key_base|\.env)$' || true)"
  [ -z "$names" ] || found="$found $names"
done
[ -z "$found" ] || fail "the image's layers hold:$found"
echo "ok: no layer of the image holds a database, a key or an .env file"

echo "docker-check: PASS"
