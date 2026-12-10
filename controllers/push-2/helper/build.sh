#!/usr/bin/env bash
# build.sh - build the Push 2 display helper for the MPC.
#
# Usage:
#   controllers/push-2/helper/build.sh              build it
#   controllers/push-2/helper/build.sh --hash       only print the hash of the program's sources
#   controllers/push-2/helper/build.sh --hash-lib   only print the hash of the library's source
#
# Writes these files beside the Push 2 script (controllers/push-2/):
#   push2-helper          the program, for the MPC (Linux, arm64, one static file). The
#                         installers copy it to the MPC; they don't build anything.
#   push2-helper.from     a hash of the sources it was built from. tests/run.sh compares it
#                         with the sources as they are now, so a program left behind by a
#                         change fails the tests.
#   push2-helper.so       the library the Push 2 script loads to start the program on the MPC
#                         (starter/starter.c), and push2-helper.so.from, its hash.
#
# Needs Go (https://go.dev; macOS: brew install go). Run it after changing anything in this
# folder. The library also needs Zig, as a C compiler for the MPC (https://ziglang.org; macOS:
# brew install zig; or "pip install ziglang"; or ZIG=/path/to/zig). Without Zig the program is
# built and the library is left as it is.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="$HERE/../push2-helper"

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }

# The sources: every Go file but the tests, the module files and the fonts.
sources_hash() {
  (cd "$HERE" && find . -type f \( -name '*.go' ! -name '*_test.go' -o -name go.mod -o -name go.sum -o -path './fonts/*' \) \
     | LC_ALL=C sort | while IFS= read -r f; do sha256 "$f"; done | sha256 | awk '{print $1}')
}

# The library: one C file, built for the oldest C library that has what it calls (2.34; the
# MPC's is 2.39). The flags are part of the hash.
LIB="$OUT.so"
LIB_FLAGS="-target aarch64-linux-gnu.2.34 -std=c11 -O2 -fPIC -shared -fvisibility=hidden -Wall -Wextra -Werror -Wl,-z,relro,-z,now -Wl,--no-undefined -s"
lib_hash() { { sha256 < "$HERE/starter/starter.c"; echo "$LIB_FLAGS"; } | sha256 | awk '{print $1}'; }
# Prints the command that runs Zig, or nothing.
find_zig() {
  if [ -n "${ZIG:-}" ]; then echo "$ZIG"
  elif command -v zig >/dev/null 2>&1; then echo zig
  elif command -v python3 >/dev/null 2>&1 && python3 -c 'import ziglang' >/dev/null 2>&1; then echo "python3 -m ziglang"
  fi
}

case "${1:-}" in
  --hash)    sources_hash; exit 0 ;;
  --hash-lib) lib_hash; exit 0 ;;
  -h|--help) sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
  "")        ;;
  *)         echo "error: unknown option: $1 (try --help)" >&2; exit 1 ;;
esac

command -v go >/dev/null 2>&1 || { echo "error: Go not found - install it from https://go.dev (macOS: brew install go)" >&2; exit 1; }
echo "Building $(basename "$OUT") for the MPC (linux/arm64) ..."
(cd "$HERE" && GOOS=linux GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" -o "$OUT.new" .)
mv -f "$OUT.new" "$OUT"
sources_hash > "$OUT.from"
echo "Wrote $OUT ($(wc -c < "$OUT" | tr -d ' ') bytes)"

zig=$(find_zig)
if [ -z "$zig" ]; then
  if [ -f "$LIB" ] && [ "$(cat "$LIB.from" 2>/dev/null)" = "$(lib_hash)" ]; then
    echo "$(basename "$LIB") is up to date (Zig not found, and not needed)"
  else
    echo "warning: $(basename "$LIB") was not built: Zig not found (see --help). Without it the MPC" >&2
    echo "         can't start the helper after a power-on; the installer still can." >&2
  fi
else
  echo "Building $(basename "$LIB") for the MPC (linux/arm64) ..."
  # shellcheck disable=SC2086  # $zig and $LIB_FLAGS are lists of words
  $zig cc $LIB_FLAGS -o "$LIB.new" "$HERE/starter/starter.c"
  mv -f "$LIB.new" "$LIB"
  lib_hash > "$LIB.from"
  echo "Wrote $LIB ($(wc -c < "$LIB" | tr -d ' ') bytes)"
fi
