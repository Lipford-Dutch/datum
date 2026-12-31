#!/usr/bin/env bash
# Run in a fresh container with one finished package mounted at /package.*.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
install=(apt-get install -y -qq -o "APT::Install-Recommends=$1")
if [[ -f /package.deb ]]; then
  "${install[@]}" /package.deb >/dev/null
  program=/usr/bin/datum-desktop
  if ldd "$program" | grep 'not found'; then
    echo "Missing library after installing the .deb" >&2
    exit 1
  fi
else
  # The AppImage bundles WebKit and expects a desktop with graphics libraries.
  "${install[@]}" libgtk-3-0t64 libgl1 libegl1 libgles2 tzdata >/dev/null
  program=/tmp/Datum.AppImage
  install -m 755 /package.AppImage "$program"
  export APPIMAGE_EXTRACT_AND_RUN=1
fi

# Supply the test display and HTTP client separately from the app.
apt-get install -y -qq --no-install-recommends xvfb xauth dbus curl >/dev/null
useradd -m checker
runuser -u checker -- xvfb-run -a dbus-run-session -- bash /scripts/desktop-start.sh "$program"
