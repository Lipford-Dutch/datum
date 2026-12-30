#!/usr/bin/env bash
# Every native file in the desktop app's staged Ruby and app links only to
# files inside the bundle or to what every machine it runs on has. A gem
# compiled on the build machine can keep a path to a library only that
# machine has (Puma linked Homebrew's OpenSSL, #131); the installer then
# works where it was built and nowhere else.
#
#   bash scripts/desktop-links.sh [resources dir]
#
# macOS: otool -L; allowed are the bundle, /usr/lib and /System, and paths
# relative to the file (@rpath, @loader_path, @executable_path).
# Linux: ldd; nothing "not found", and outside the bundle only glibc, the
# GCC runtime and zlib: libraries AppImage's own excludelist counts on every
# host having (the AppImage carries no libraries of its own for Ruby; the
# precompiled sqlite3 gem links zlib). OpenSSL, libffi, libyaml and the rest
# differ by distribution and version, so a link to them fails here.
set -euo pipefail

RES_DIR=$(cd "${1:-desktop/src-tauri/resources}" && pwd)
SYSTEM_LIBS=" linux-vdso.so.1 ld-linux-x86-64.so.2 ld-linux-aarch64.so.1 libc.so.6 libm.so.6 libpthread.so.0 libdl.so.2 librt.so.1 libutil.so.1 libresolv.so.2 libanl.so.1 libgcc_s.so.1 libstdc++.so.6 libz.so.1 "

REPORT=$(mktemp "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/datum-links.XXXXXX")
# The bash of macOS ends with 0 when a variable is not set and there is a trap,
# so only a script that got to its last line has passed.
finished=""
cleanup() {
  local status=$?
  rm -f "$REPORT"
  [ -n "$finished" ] || [ "$status" -ne 0 ] || status=1
  exit "$status"
}
trap cleanup EXIT
checked=0

native_files() {
  find "$RES_DIR" -type f \( -name '*.bundle' -o -name '*.dylib' -o -name '*.so' -o -name '*.so.*' -o -perm -u+x \)
}

echo "links: checking the native files under $RES_DIR"
case "$(uname -s)" in
Darwin)
  while IFS= read -r f; do
    case "$(file -b "$f")" in *Mach-O*) ;; *) continue ;; esac
    checked=$((checked + 1))
    own=$(otool -D "$f" | sed -n 2p)
    { otool -L "$f" || true; } | sed 1d | tr -d '\t' | sed 's/ (compatibility.*//' | while IFS= read -r lib; do
      [ "$lib" = "$own" ] && continue
      case "$lib" in
      /usr/lib/* | /System/* | @rpath/* | @loader_path/* | @executable_path/* | "$RES_DIR"/*) ;;
      *) echo "links: ${f#"$RES_DIR"/} -> $lib" ;;
      esac
    done
  done < <(native_files) > "$REPORT"
  ;;
Linux)
  while IFS= read -r f; do
    [ "$(head -c 4 "$f" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
    checked=$((checked + 1))
    { ldd "$f" 2>/dev/null || true; } | while IFS= read -r line; do
      name=$(printf '%s\n' "$line" | awk '{print $1}')
      case "$line" in
      *"not found"*) echo "links: ${f#"$RES_DIR"/} -> $name not found"; continue ;;
      *"=> $RES_DIR/"*) continue ;;
      esac
      base=$(basename "$name")
      case "$SYSTEM_LIBS" in *" $base "*) continue ;; esac
      case "$line" in *"statically linked"* | *"not a dynamic executable"*) continue ;; esac
      echo "links: ${f#"$RES_DIR"/} -> $(printf '%s\n' "$line" | tr -d '\t' | sed 's/ (0x.*//')"
    done
  done < <(native_files) > "$REPORT"
  ;;
*)
  echo "links: only macOS and Linux are checked here" >&2
  finished=yes
  exit 0
  ;;
esac

bad=$(wc -l < "$REPORT" | tr -d ' ')
cat "$REPORT"
echo "links: $checked native files checked"
if [ "$bad" -ne 0 ]; then
  echo "links: FAIL: $bad links outside the bundle and the system" >&2
  exit 1
fi
echo "links: PASS"
finished=yes
