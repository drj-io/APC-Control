#!/usr/bin/env bash
# deploy.sh - for working on the Push 2 display helper: build it, copy it to the MPC and
# start it in place of the one running.
#
# Usage:
#   controllers/push-2/helper/deploy.sh [--theme NAME] mpc-address
#
#   --theme NAME   show this theme whatever the Push 2 script asks for (to try a look), until
#                  the helper is next restarted. Without it the helper follows the script: its
#                  settings.txt and the Setup button.
#
# To install the Push 2 with its helper, use install.sh in the project root: it copies the
# helper that build.sh made and needs no Go. This is the shortcut after a change to the
# helper: build.sh, then the two helper files to the Push 2's folder on the MPC, then
# "push2-helper.sh restart" there.
#
# Needs Go (https://go.dev) on this computer, Developer SSH on the MPC, and the Push 2
# installed on the MPC. It does not touch the MPC software: nothing restarts, no project is
# lost.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVICE="$HERE/.."
die() { printf 'error: %s\n' "$*" >&2; exit 1; }
conf() { sed -n "s/^$1=//p" "$DEVICE/device.conf" | head -n 1 | tr -d '\r' | sed 's/[[:space:]]*$//'; }

THEME=""; HOST="${MPC_HOST:-}"
while [ $# -gt 0 ]; do
  case "$1" in
    --theme)   [ $# -ge 2 ] || die "--theme needs a name"; THEME="$2"; shift ;;
    --theme=*) THEME="${1#--theme=}" ;;
    -h|--help) sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)        die "unknown option: $1 (try --help)" ;;
    *)         HOST="$1" ;;
  esac
  shift
done
[ -n "$HOST" ] || die "no MPC address given (usage: deploy.sh [--theme NAME] mpc-xl.local)"

# The theme's name goes into a command on the MPC: take only one from the list.
ARGS=""
if [ -n "$THEME" ]; then
  known=0
  for t in $(conf themes); do [ "$t" = "$THEME" ] && known=1; done
  [ "$known" = 1 ] || die "no theme '$THEME'. Themes: $(conf themes)"
  ARGS="-theme $THEME"
fi

HELPER=$(conf helper); FOLDER=$(conf folder)
[ -n "$HELPER" ] && [ -n "$FOLDER" ] || die "device.conf has no helper= or folder="
DEST="/nvme/MPC Documents/Devices/$FOLDER"

"$HERE/build.sh"

TARGET="root@${HOST}"
SSH_OPTS=(-o ConnectTimeout=10)
ssh -n "${SSH_OPTS[@]}" "$TARGET" "[ -d '$DEST' ]" \
  || die "no '$DEST' on ${HOST} (or no connection): install the Push 2 first, with install.sh"
echo "Copying to ${TARGET}:${DEST} ..."
# Under another name first, so that a copy that breaks off leaves the old program whole.
scp -q "${SSH_OPTS[@]}" "$DEVICE/$HELPER" "$TARGET:/tmp/$HELPER.new" </dev/null || die "couldn't copy to ${TARGET}"
scp -q "${SSH_OPTS[@]}" "$DEVICE/$HELPER.sh" "$TARGET:/tmp/$HELPER.sh.new" </dev/null || die "couldn't copy to ${TARGET}"
ssh -n "${SSH_OPTS[@]}" "$TARGET" "
  mv -f /tmp/$HELPER.new '$DEST/$HELPER' && mv -f /tmp/$HELPER.sh.new '$DEST/$HELPER.sh' || exit 1
  sh '$DEST/$HELPER.sh' restart $ARGS || exit 1
  sleep 2
  if sh '$DEST/$HELPER.sh' status >/dev/null; then echo 'The helper is running. Its log (journalctl -u $HELPER):'
  else echo 'The helper stopped again. Its log (journalctl -u $HELPER):' >&2; fi
  journalctl -u $HELPER -n 5 --no-pager -o cat
  sh '$DEST/$HELPER.sh' status >/dev/null
" || die "the helper is not running on ${HOST}"
