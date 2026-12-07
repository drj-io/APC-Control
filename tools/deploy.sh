#!/usr/bin/env bash
# deploy.sh - copy the signed APC mini mk2 controller script to a standalone MPC.
#
# Usage:   tools/deploy.sh [host]
#   host   SSH target of the MPC (default: mpc-xl.local). The MPC must have its
#          "Developer" SSH access on (Menu > Preferences > Enhancements, then
#          SHIFT+MENU > Developer); login is root with no password.
#
# It creates the device folder on the MPC's internal storage and copies the two
# files there. It does NOT restart the MPC - scripts load at app start, and a
# restart discards unsaved work. Save your project, then restart the MPC yourself.
#
# Gen2 path note: on Gen2 hardware (MPC XL, Live III, One+ ...) the user documents
# live on /nvme, so the device folder is /nvme/MPC Documents/Devices/<folder>/.
# The community README's /storage/... path is for other models and is wrong here.
set -euo pipefail

HOST="${1:-mpc-xl.local}"
FOLDER="APC mini mk2"                 # any name; this is just the on-device folder
DEST="/nvme/MPC Documents/Devices/${FOLDER}"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../controllers/apc-mini-mk2" && pwd)"
INI="$SRC_DIR/apcMiniMk2.ini"
LUA="$SRC_DIR/apcMiniMk2.lua"

for f in "$INI" "$LUA"; do
  [ -f "$f" ] || { echo "error: missing $f" >&2; exit 1; }
done
if ! grep -q '^checksum=' "$INI"; then
  echo "error: $INI has no checksum= line - sign it first with tools/sign_scripts.py" >&2
  exit 1
fi

echo "Deploying to root@${HOST}:${DEST}/"
ssh "root@${HOST}" "mkdir -p \"${DEST}\""
scp "$INI" "$LUA" "root@${HOST}:${DEST}/"

echo "Verifying on device..."
want=$(shasum -a 256 "$LUA" | awk '{print $1}')
got=$(ssh "root@${HOST}" "sha256sum \"${DEST}/apcMiniMk2.lua\"" | awk '{print $1}')
if [ "$want" = "$got" ]; then
  echo "  apcMiniMk2.lua sha256 OK ($want)"
else
  echo "  WARNING: sha256 mismatch (local $want vs device $got)" >&2
fi

cat <<EOF

Done. Files are in place and persist across reboots (internal /nvme storage).

Next: SAVE your project on the MPC, then restart the MPC app so it loads the
script. After restart, plug/replug the APC - all pads flash white, then show the
clip matrix. Check the log with:

  ssh root@${HOST} 'journalctl -u acvs | grep apcMiniMk2'   # expect "ready"
EOF
