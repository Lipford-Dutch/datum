#!/usr/bin/env bash
# Run in a fresh container with one finished package mounted at /package.*.
set -euo pipefail
expected=$2
if [[ -f /package.deb ]]; then
  actual=$(dpkg-deb -f /package.deb Version)
  if [[ "$actual" != "$expected" ]]; then
    echo ".deb version: expected $expected, got $actual" >&2
    exit 1
  fi
else
  program=/tmp/Datum.AppImage
  install -m 755 /package.AppImage "$program"
  # Run the bundled command before starting a display.
  (cd /tmp && "$program" --appimage-extract >/dev/null)
  resources=/tmp/squashfs-root/usr/lib/Datum/resources
  actual=$("$resources/ruby/bin/ruby" "$resources/app/bin/datum" version)
  if [[ "$actual" != "datum $expected" ]]; then
    echo "AppImage version: expected datum $expected, got $actual" >&2
    exit 1
  fi
fi

export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
install=(apt-get install -y -qq -o "APT::Install-Recommends=$1")
if [[ -f /package.deb ]]; then
  "${install[@]}" /package.deb >/dev/null
  program=/usr/bin/datum-desktop
  libraries=$(ldd "$program")
  if grep 'not found' <<<"$libraries"; then
    echo "Missing library after installing the .deb" >&2
    exit 1
  fi
else
  # The AppImage bundles WebKit and expects a desktop with graphics libraries.
  # Debian 13 minimal images lack libgpg-error0, which the bundled WebKit needs.
  "${install[@]}" libgtk-3-0t64 libgl1 libegl1 libgles2 libgpg-error0 tzdata >/dev/null
  export APPIMAGE_EXTRACT_AND_RUN=1
fi

# Supply the test display and HTTP client separately from the app.
apt-get install -y -qq --no-install-recommends xvfb xauth dbus curl >/dev/null
useradd -m checker
runuser -u checker -- xvfb-run -a dbus-run-session -- bash /scripts/desktop-start.sh "$program"
