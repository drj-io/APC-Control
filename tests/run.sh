#!/usr/bin/env bash
# tests/run.sh - check one device, several, or all of them, on this computer (no MPC needed).
#
# Usage:
#   tests/run.sh                 every device under controllers/
#   tests/run.sh push-2          one device
#   tests/run.sh push-2 apc-mini-mk2
#
# For each device it checks that
#   - the script is valid Lua,
#   - the signed <script>.ini is there and names the script,
#   - the script still matches tests/<id>/pin.sha256, if the device has one (a pin marks a
#     script that was validated on hardware: change it only after re-signing and re-testing),
#   - the checksum in the .ini is right for the .lua, if MPC_IMG is set to a stock
#     MPC OS 3.10.1 Gen2 firmware image (this is the only check that needs the image),
#   - every tests/<id>/*_test.lua and *_test.sh passes,
#   - a device's helper program for the MPC, if it has one, is built from its current sources.
#
# Needs lua and luac. The MPC runs Lua 5.4, so lua5.4 / luac5.4 are used when installed
# (macOS: brew install lua@5.4); otherwise whatever "lua" is, with a warning: on 2026-12-10 a
# script that Lua 5.5 accepted was refused by the MPC for having too many local variables.
set -uo pipefail   # pipefail: a failing check piped through sed still counts as failed

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT" || exit 1

pick() { local c; for c in "$@"; do command -v "$c" >/dev/null 2>&1 && { echo "$c"; return; }; done; return 1; }
# Homebrew doesn't put lua@5.4 on the PATH: look in its own folder too.
for keg in /opt/homebrew/opt/lua@5.4/bin /usr/local/opt/lua@5.4/bin; do
  [ -x "$keg/lua5.4" ] && PATH="$PATH:$keg"
done
LUA=$(pick lua5.4 lua-5.4 lua) || { echo "error: lua not found" >&2; exit 1; }
LUAC=$(pick luac5.4 luac-5.4 luac) || { echo "error: luac not found" >&2; exit 1; }
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}
conf() { sed -n "s/^$2=//p" "$1" | head -n 1 | tr -d '\r'; }

if [ $# -gt 0 ]; then IDS="$*"; else
  IDS=""
  for d in controllers/*/; do [ -f "${d}device.conf" ] && IDS="$IDS $(basename "$d")"; done
fi

echo "lua: $("$LUA" -v 2>&1 | awk '{print $1, $2}')"
case "$("$LUAC" -v 2>&1)" in
  "Lua 5.4"*) ;;
  *) echo "WARNING: this is not Lua 5.4, which the MPC runs. Another version can accept a script the MPC"
     echo "         refuses (Lua 5.5 allows a function more local variables). Install Lua 5.4:"
     echo "         macOS: brew install lua@5.4" ;;
esac
failed=0
for id in $IDS; do
  dir="controllers/$id"
  echo "== $id"
  if [ ! -f "$dir/device.conf" ]; then echo "  FAIL no $dir/device.conf"; failed=1; continue; fi
  script=$(conf "$dir/device.conf" script)
  lua="$dir/$script.lua"; ini="$dir/$script.ini"
  bad=0

  if "$LUAC" -p "$lua" 2>&1 | sed 's/^/  /'; then echo "  ok   $script.lua is valid Lua"
  else echo "  FAIL $script.lua doesn't compile"; bad=1; fi

  if LC_ALL=C grep -q $'\r' "$lua" 2>/dev/null; then echo "  FAIL $script.lua has CRLF line endings"; bad=1; fi

  if [ ! -f "$ini" ]; then echo "  FAIL no signed $script.ini (see tools/README.md)"; bad=1
  elif ! grep -q '^checksum=[0-9a-f]\{64\}$' "$ini"; then echo "  FAIL $script.ini has no checksum= line"; bad=1
  elif ! grep -q "^script=$script\.lua\$" "$ini"; then echo "  FAIL $script.ini doesn't name $script.lua"; bad=1
  else echo "  ok   $script.ini is signed"; fi

  if [ -f "tests/$id/pin.sha256" ]; then
    want=$(tr -d ' \r\n' < "tests/$id/pin.sha256"); got=$(sha256 "$lua")
    if [ "$want" = "$got" ]; then echo "  ok   $script.lua matches its pin"
    else echo "  FAIL $script.lua changed (pin $want, now $got)"; bad=1; fi
  fi

  if [ -n "${MPC_IMG:-}" ] && [ -f "$ini" ]; then
    if python3 -I tools/sign_scripts.py --check --img "$MPC_IMG" "$dir" 2>&1 | sed 's/^/  /'; then
      echo "  ok   checksum matches the script"
    else echo "  FAIL checksum check"; bad=1; fi
  fi

  ran=0
  for t in tests/"$id"/*_test.lua; do
    [ -f "$t" ] || continue
    ran=1
    echo "  -- $(basename "$t")"
    if ! "$LUA" "$t" 2>&1 | sed 's/^/  /'; then bad=1; echo "  FAIL $(basename "$t")"; fi
  done
  for t in tests/"$id"/*_test.sh; do
    [ -f "$t" ] || continue
    ran=1
    echo "  -- $(basename "$t")"
    if ! bash "$t" 2>&1; then bad=1; echo "  FAIL $(basename "$t")"; fi
  done
  [ "$ran" = 1 ] || echo "  note: no tests in tests/$id/"

  # A device's helper program for the MPC (helper= in device.conf): the script that runs it must
  # be valid, and the built program, if it is here, must be built from the sources as they are.
  helper=$(conf "$dir/device.conf" helper)
  if [ -n "$helper" ]; then
    if sh -n "$dir/$helper.sh" 2>&1 | sed 's/^/  /'; then echo "  ok   $helper.sh is valid sh"
    else echo "  FAIL $helper.sh"; bad=1; fi
    if [ ! -f "$dir/$helper" ]; then
      echo "  note: $helper is not built (helper/build.sh): the installers would install without it"
    elif [ "$(cat "$dir/$helper.from" 2>/dev/null)" = "$("$dir/helper/build.sh" --hash)" ]; then
      echo "  ok   $helper is built from the helper's sources as they are"
    else
      echo "  FAIL $helper is older than the helper's sources: run $dir/helper/build.sh"; bad=1
    fi
    # The library the script loads to start the helper, where the helper has one.
    if [ -f "$dir/helper/starter/starter.c" ]; then
      if [ ! -f "$dir/$helper.so" ]; then
        echo "  note: $helper.so is not built (helper/build.sh, needs Zig): the installers would install without it"
      elif [ "$(cat "$dir/$helper.so.from" 2>/dev/null)" = "$("$dir/helper/build.sh" --hash-lib)" ]; then
        echo "  ok   $helper.so is built from its source as it is"
      else
        echo "  FAIL $helper.so is older than its source: run $dir/helper/build.sh"; bad=1
      fi
    fi
  fi

  # A device's helper program (Go), if it has one and Go is installed.
  if [ -f "$dir/helper/go.mod" ]; then
    if command -v go >/dev/null 2>&1; then
      echo "  -- helper (go vet, go test)"
      if ! (cd "$dir/helper" && go vet ./... && GOOS=linux GOARCH=arm64 go vet ./... && go test ./...) 2>&1 | sed 's/^/  /'; then
        bad=1; echo "  FAIL helper"
      fi
    else
      echo "  note: helper not tested (Go is not installed)"
    fi
  fi

  [ "$bad" = 0 ] && echo "  PASS $id" || { echo "  FAILED $id"; failed=1; }
done
exit $failed
