#!/usr/bin/env bash
# install.sh - install the APC mini mk2 controller script on an Akai MPC.
#
# For macOS and Linux. (Windows: use install.bat / install.ps1.)
#   macOS: tested.   Linux: UNTESTED - it uses only bash, ssh and scp, so it should
#   work, but nobody has run it yet. Please report how it goes.
#
# Usage:
#   ./install.sh [options] [mpc-address]
#
#   mpc-address    the MPC's network name or IP, e.g. mpc-xl.local, mpc-live-iii.local
#                  or 192.168.1.50. Asked for if not given.
#   --uninstall    remove the script from the MPC instead of installing it
#   --restart      restart the MPC software afterwards without asking
#                  (UNSAVED WORK ON THE MPC IS LOST - save first)
#   --no-restart   don't restart and don't ask
#   -y, --yes      answer "yes" to the other questions (untested OS version, uninstall)
#   -h, --help     show this help
#
# The MPC must have Developer SSH access turned on (see README.md). The script copies
# two files to /nvme/MPC Documents/Devices/APC mini mk2/ on the MPC and changes
# nothing else. The MPC loads it the next time its software starts.
set -euo pipefail

# ---- settings ---------------------------------------------------------------------
FOLDER="APC mini mk2"                                   # folder name on the MPC
DEST="/nvme/MPC Documents/Devices/${FOLDER}"
STAGE="/tmp/apc-control-install"                        # upload area (path has no spaces)
TESTED_VERSIONS="3.10.1.12"                             # MPC OS builds it's verified on
TESTED_MODELS="MPC XL, MPC Live III"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/controllers/apc-mini-mk2"
INI="$SRC_DIR/apcMiniMk2.ini"
LUA="$SRC_DIR/apcMiniMk2.lua"

# ---- helpers ----------------------------------------------------------------------
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'warning: %s\n' "$*" >&2; }
usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; }

# ask "question" -> returns 0 for yes. Default is no. Non-interactive = no.
ask() {
  local reply
  [ -t 0 ] || return 1
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case "$reply" in [yY]|[yY][eE][sS]) return 0 ;; *) return 1 ;; esac
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

# ---- arguments --------------------------------------------------------------------
HOST="${MPC_HOST:-}"; UNINSTALL=0; RESTART=ask; YES=0
while [ $# -gt 0 ]; do
  case "$1" in
    --uninstall)  UNINSTALL=1 ;;
    --restart)    RESTART=yes ;;
    --no-restart) RESTART=no ;;
    -y|--yes)     YES=1 ;;
    -h|--help)    usage; exit 0 ;;
    -*)           die "unknown option: $1 (try --help)" ;;
    *)            HOST="$1" ;;
  esac
  shift
done

case "$(uname -s)" in
  Darwin) ;;
  Linux)  echo "Note: this installer hasn't been tested on Linux yet - please report how it goes." ;;
  *)      warn "untested OS ($(uname -s)); continuing" ;;
esac

command -v ssh >/dev/null 2>&1 || die "ssh not found - install the OpenSSH client"
command -v scp >/dev/null 2>&1 || die "scp not found - install the OpenSSH client"

if [ -z "$HOST" ]; then
  [ -t 0 ] || die "no MPC address given (usage: ./install.sh mpc-xl.local)"
  printf 'MPC address (e.g. mpc-xl.local, mpc-live-iii.local or an IP): '
  read -r HOST
  [ -n "$HOST" ] || die "no MPC address given"
fi
TARGET="root@${HOST}"
SSH_OPTS=(-o ConnectTimeout=10)

# ---- check the local files (install only) -----------------------------------------
if [ "$UNINSTALL" = 0 ]; then
  for f in "$INI" "$LUA"; do [ -f "$f" ] || die "missing $f - run this from the APC-Control folder"; done
  grep -q '^checksum=' "$INI" || die "$INI has no checksum= line (see tools/README.md)"
  if LC_ALL=C grep -q $'\r' "$LUA"; then
    die "apcMiniMk2.lua has Windows (CRLF) line endings, so the MPC would refuse it.
       Download the project again (git clone, or the GitHub ZIP) without converting line endings."
  fi
fi

# ---- talk to the MPC --------------------------------------------------------------
echo "Connecting to ${TARGET} ..."
probe=$(ssh "${SSH_OPTS[@]}" "$TARGET" "
  printf 'version=%s\n' \"\$(cat /usr/share/Akai/SME0/VERSION 2>/dev/null)\"
  printf 'model=%s\n' \"\$(tr -d '\\000' < /sys/firmware/devicetree/base/model 2>/dev/null)\"
  if [ -d '/nvme/MPC Documents' ]; then echo docs=yes; else echo docs=no; fi
  if [ -d '$DEST' ]; then echo installed=yes; else echo installed=no; fi
") || die "couldn't connect to ${TARGET}. Check the address, that the MPC is on the
       same network, and that Developer SSH is on (see README.md)."

field() { printf '%s\n' "$probe" | sed -n "s/^$1=//p" | head -n 1; }
VERSION=$(field version); MODEL=$(field model)
echo "Found: ${MODEL:-unknown model}, MPC OS ${VERSION:-unknown}"

if [ -z "$VERSION" ]; then
  die "${HOST} doesn't look like an Akai MPC (no MPC OS version found)."
fi
if [ "$(field docs)" != yes ]; then
  die "no '/nvme/MPC Documents' on this MPC. Only Gen2 MPCs (e.g. MPC XL, Live III) are
       supported so far."
fi

# ---- uninstall --------------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  if [ "$(field installed)" != yes ]; then echo "Nothing to remove: '$DEST' isn't there."; exit 0; fi
  [ "$YES" = 1 ] || ask "Remove '$DEST' from the MPC?" || { echo "Cancelled."; exit 1; }
  ssh "${SSH_OPTS[@]}" "$TARGET" "rm -rf '$DEST' && sync" || die "couldn't remove '$DEST'"
  echo "Removed. The APC stops working with the MPC after the MPC software restarts."
fi

# ---- install ----------------------------------------------------------------------
if [ "$UNINSTALL" = 0 ]; then
  case " $TESTED_VERSIONS " in
    *" $VERSION "*) ;;
    *)
      warn "this script has only been tested on MPC OS ${TESTED_VERSIONS}.
         The MPC checks a signature tied to its OS version, so on ${VERSION} it may
         silently refuse to load the script (nothing breaks; the APC just won't respond)."
      [ "$YES" = 1 ] || ask "Install anyway?" || { echo "Cancelled."; exit 1; }
      ;;
  esac
  case ", $TESTED_MODELS, " in
    *", ${MODEL#Akai Professional }, "*) ;;
    *) echo "Note: ${MODEL:-this model} hasn't been tested yet (tested: $TESTED_MODELS)." ;;
  esac

  echo "Copying files ..."
  ssh "${SSH_OPTS[@]}" "$TARGET" "rm -rf $STAGE && mkdir -p $STAGE" || die "couldn't prepare $STAGE on the MPC"
  scp -q "${SSH_OPTS[@]}" "$INI" "$LUA" "$TARGET:$STAGE/" || die "copy to the MPC failed"
  got=$(ssh "${SSH_OPTS[@]}" "$TARGET" "
    set -e
    mkdir -p '$DEST'
    cp $STAGE/apcMiniMk2.ini $STAGE/apcMiniMk2.lua '$DEST/'
    rm -rf $STAGE
    sync
    sha256sum '$DEST/apcMiniMk2.lua'
  " | awk '{print $1}') || die "couldn't install into '$DEST'"
  want=$(sha256 "$LUA")
  [ "$got" = "$want" ] || die "the copy on the MPC doesn't match (local $want, MPC ${got:-none})"
  echo "Installed to '$DEST' (verified)."
fi

# ---- restart the MPC software -----------------------------------------------------
if [ "$RESTART" = ask ]; then
  echo
  echo "The MPC loads device scripts when its software starts. Restarting it now"
  echo "LOSES ANY UNSAVED WORK on the MPC. (Or skip this and power-cycle the MPC later.)"
  if ask "Have you saved, and should I restart the MPC software now?"; then RESTART=yes; else RESTART=no; fi
fi

if [ "$RESTART" = yes ]; then
  echo "Restarting the MPC software (takes ~20 s) ..."
  log=$(ssh "${SSH_OPTS[@]}" "$TARGET" '
    t=@$(date +%s)
    systemctl restart acvs || exit 1
    i=0
    while [ $i -lt 20 ]; do
      sleep 2; i=$((i + 1))
      journalctl -u acvs --since $t --no-pager 2>/dev/null | grep -qi "apcminimk2.*ready" && break
    done
    journalctl -u acvs --since $t --no-pager 2>/dev/null | grep -i apcminimk2 | tail -n 5
  ') || die "restart failed - restart or power-cycle the MPC yourself"
  [ -n "$log" ] && printf '%s\n' "$log" | sed 's/^/  log: /'
  if [ "$UNINSTALL" = 1 ]; then
    echo "Done."
  elif printf '%s' "$log" | grep -qi 'failed'; then
    warn "the MPC reported a problem loading the script (see the log lines above)."
  elif printf '%s' "$log" | grep -qi 'ready'; then
    echo "Done - the script is running and has found the APC."
  elif printf '%s' "$log" | grep -qi 'loaded'; then
    echo "Done - the script is loaded. Plug in (or replug) the APC mini mk2."
  else
    echo "The MPC restarted, but hasn't logged the script yet. Plug in the APC; if it stays"
    echo "dark, check with:  ssh ${TARGET} 'journalctl -u acvs | grep -i apcMiniMk2'"
  fi
elif [ "$UNINSTALL" = 0 ]; then
  echo
  echo "Next: save your work, then restart the MPC (power-cycle it, or run"
  echo "  ./install.sh --restart ${HOST}"
  echo "again), and plug in the APC mini mk2. All pads flash white, then show the clip matrix."
fi
