#!/usr/bin/env bash
# Run as a new desktop user under Xvfb. The first launch prepares a workspace.
set -euo pipefail
# Bash 3.2 can report success on an unset variable when an EXIT trap runs.
finished=""
pid=""
cleanup() {
  local status=$?
  if [[ -n "$pid" ]]; then
    kill "$pid" 2>/dev/null || true
    cat "$HOME/desktop.log" >&2 || true
  fi
  [[ -n "$finished" || "$status" -ne 0 ]] || status=1
  exit "$status"
}
trap cleanup EXIT

port_file="$HOME/.local/share/com.lipforddutch.datum/local-port"
"$1" >"$HOME/desktop.log" 2>&1 &
pid=$!

alive() {
  kill -0 "$pid" 2>/dev/null || { echo "Desktop exited early" >&2; exit 1; }
}

ready() {
  [[ -s "$port_file" ]] || return 1
  local base path status
  local flags=-s
  base="http://127.0.0.1:$(cat "$port_file")"
  for path in /up /; do
    if [[ "$path" == / ]]; then flags=-sL; fi
    status=$(curl "$flags" --max-time 5 -o "$HOME/page" -w '%{http_code}' "$base$path") || return 1
    if [[ "$status" != 200 ]]; then
      echo "$path returned HTTP $status" >&2
      exit 1
    fi
  done
  grep -q 'Set up datum' "$HOME/page" || { echo "Missing setup page" >&2; exit 1; }
}

until ready; do
  alive
  if (( SECONDS >= 120 )); then
    echo "Timed out waiting for the local server" >&2
    exit 1
  fi
  sleep 1
done
sleep 5
alive
ready || { echo "Local server stopped answering" >&2; exit 1; }
alive
echo "Desktop started and stayed open"
finished=yes
