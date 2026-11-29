#!/usr/bin/env bash
# The acceptance for this repo. Worker, reviewer and CI run this exact script.
# Bash 3.2 compatible (macOS). Passes once M0 generates the Rails app; live
# checks are added by the milestone that makes them true (docs/PLAN.md §8).
set -eu

cd "$(dirname "$0")/.."
scratch="$(mktemp -d)"
cleanup() { rm -r "$scratch"; }
trap cleanup EXIT

fail() {
  echo "accept: FAIL: $*" >&2
  exit 1
}

[ -x bin/rails ] || fail "no Rails app yet; M0 generates it"

# Isolate everything that could touch real user data.
export RAILS_ENV=test DATUM_DATA="$scratch/data"
mkdir -p "$DATUM_DATA"

# A clean clone has no gems yet.
bundle check >/dev/null 2>&1 || bundle install

# System tests run headless Chrome. Use a system Chromium and its driver when
# present, so Selenium does not download one; otherwise Selenium finds Chrome.
if [ -z "${CHROME_BIN:-}" ] && [ -x /usr/bin/chromium ] && [ -x /usr/bin/chromedriver ]; then
  export CHROME_BIN=/usr/bin/chromium CHROMEDRIVER_PATH=/usr/bin/chromedriver
fi

echo "== gate"
bin/rubocop
bin/brakeman --quiet --no-pager
bin/rails db:test:prepare
bin/rails test
bin/rails test:system
bin/datum version

echo "== live checks"
# Added by milestones.

echo "accept: PASS"
