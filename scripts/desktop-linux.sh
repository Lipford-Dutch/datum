#!/usr/bin/env bash
# Check each installer on its own, with and without apt's recommended packages.
set -euo pipefail
[[ $# == 2 && $1 == /*.deb && $2 == /*.AppImage && -f $1 && -f $2 ]] || {
  echo "Expected one .deb and one AppImage, both with absolute paths" >&2
  exit 1
}
check() {
  local system=$1 package=$2 recommended
  for recommended in false true; do
    echo "Starting $package on $system (recommended=$recommended)"
    docker run --rm --init --shm-size=512m \
      -v "$PWD/scripts:/scripts:ro" -v "$package:/package.${package##*.}:ro" \
      "$system" bash /scripts/desktop-package.sh "$recommended"
  done
}

for system in ubuntu:24.04 ubuntu:26.04 debian:13; do
  check "$system" "$1"
done
check ubuntu:26.04 "$2"
