#!/usr/bin/env bash
# install.sh - install controller scripts (APC mini mk2, Push 2, ...) on an Akai MPC.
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
#   -d, --device ID[,ID...]
#                  which device(s) to install (or, with --uninstall, to remove). Can be
#                  given more than once. Without it you are asked, unless there is only
#                  one choice. See --list for the IDs.
#   --all          every device (with --uninstall: every device that is on the MPC)
#   --list         list the devices this installer knows, and exit
#   --takeover MODE
#                  APC mini mk2 only: the fader takeover, i.e. what a fader does while it
#                  isn't where the MPC's value is. Asked for if not given. MODE is one of
#                    pickup  nothing, until the fader passes the value (no jump)
#                    scaled  moves the value at once, catching up with the fader
#                            gradually (no jump)
#                    jump    snaps the value to the fader's position
#                  Given without --device, it means --device apc-mini-mk2.
#   --theme NAME   Push 2 only: the look of its lights and display. NAME is one of
#                    studio (the default), arc, vintage, neon, neondark, terminal, darknet, redroom,
#                    pulsar, refinement, paper, aurora, slowops, brutalism, retrofuture, afrofuture,
#                    swisspunk, technoindustrial, zine, renaissance, artificer
#                  (pictures: controllers/push-2/README.md). The Setup button on the Push
#                  steps through the same themes.
#   --play-colour VALUE
#                  Push 2 only: the colour a pad pulses to while its clip plays. One of
#                    theme   the theme's own (the default; white in studio)
#                    white, green
#                    clip    none: the clip's own colour, pulsing dim to bright
#                    RRGGBB  any colour, as six hex digits, e.g. FF8800
#                  Without --theme / --play-colour the Push 2's settings on the MPC are left
#                  as they are. Given without --device, they mean --device push-2.
#   --uninstall    remove device scripts from the MPC instead of installing them
#   --restart      restart the MPC software afterwards without asking
#                  (UNSAVED WORK ON THE MPC IS LOST - save first)
#   --no-restart   don't restart and don't ask
#   -y, --yes      don't ask anything that has a safe answer: go ahead on an untested OS
#                  version, go ahead with an uninstall, keep the MPC's current fader
#                  takeover (pickup on a first install). With no --device it then updates
#                  the devices that are already on the MPC.
#   -h, --help     show this help
#
# The MPC must have Developer SSH access turned on (see README.md). For each device the
# script copies two files to /nvme/MPC Documents/Devices/<device folder>/ on the MPC
# (for the APC mini mk2 also a small settings.txt holding the fader takeover; for the
# Push 2 its settings.txt, if --theme or --play-colour is given). The MPC loads them the
# next time its software starts.
#
# The Push 2 also gets its display helper: a program and the script that runs it, copied
# into the same folder and started at once as a service (in memory only; the MPC software
# is not touched, and the Push 2 script starts it again whenever the MPC is switched on).
# Nothing else on the MPC is changed.
set -euo pipefail

# ---- settings ---------------------------------------------------------------------
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONTROLLERS="$ROOT/controllers"                         # one folder per device
DEVICES_DIR="/nvme/MPC Documents/Devices"               # where the MPC looks for scripts
STAGE="/tmp/mpc-devices-install"                        # upload area (path has no spaces)
TESTED_VERSIONS="3.10.1.12"                             # MPC OS builds it's verified on
TESTED_MODELS="MPC XL, MPC Live III"
DEFAULT_TAKEOVER="pickup"                               # fader takeover on a first install

# ---- helpers ----------------------------------------------------------------------
die()  { printf 'error: %s\n' "$*" >&2; exit 1; }
warn() { printf 'warning: %s\n' "$*" >&2; }
usage() { sed -n '2,/^set -euo/p' "${BASH_SOURCE[0]}" | sed '$d' | sed 's/^# \{0,1\}//'; }
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }

# ask "question" -> returns 0 for yes. Default is no. Non-interactive = no.
ask() {
  local reply
  [ -t 0 ] || return 1
  printf '%s [y/N] ' "$1"
  read -r reply || return 1
  case "$reply" in [yY]|[yY][eE][sS]) return 0 ;; *) return 1 ;; esac
}

# play_colour "word" -> prints a play colour as it is written in settings.txt (lower-case
# word, or six upper-case hex digits); fails if it isn't one
play_colour() {
  local v
  v=$(lower "${1#\#}")
  case "$v" in
    theme|white|green|clip) printf '%s\n' "$v"; return 0 ;;
  esac
  [ ${#v} = 6 ] || return 1
  case "$v" in *[!0-9a-f]*) return 1 ;; esac
  printf '%s\n' "$v" | tr '[:lower:]' '[:upper:]'
}

# valid_takeover "word" -> 0 if it is a fader takeover the script knows
valid_takeover() { case "$1" in pickup|scaled|jump) return 0 ;; *) return 1 ;; esac; }

# choose_takeover "default" -> prints the chosen takeover. Asks on the terminal; Enter
# (or no terminal) gives the default.
choose_takeover() {
  local default="$1" reply
  [ -t 0 ] || { printf '%s\n' "$default"; return; }
  {
    echo
    echo "Fader takeover: what should a fader do while it isn't where the MPC's value is?"
    echo "  1) pickup  nothing, until the fader passes the value (no jump)"
    echo "  2) scaled  move the value at once, catching up with the fader gradually (no jump)"
    echo "  3) jump    snap the value to the fader's position"
  } >&2
  while :; do
    printf 'Choose 1-3, or press Enter for %s: ' "$default" >&2
    read -r reply || reply=""
    reply=$(lower "$reply")
    case "$reply" in
      "")       printf '%s\n' "$default"; return ;;
      1|pickup) echo pickup; return ;;
      2|scaled) echo scaled; return ;;
      3|jump)   echo jump; return ;;
      *)        echo "Please type 1, 2 or 3." >&2 ;;
    esac
  done
}

sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  else shasum -a 256 "$1" | awk '{print $1}'; fi
}

# ---- the devices ------------------------------------------------------------------
# Each controllers/<id>/ with a device.conf is a device. The lists below are parallel:
# entry i of each describes device i. (Plain indexed arrays: macOS ships bash 3.2.)
D_ID=(); D_NAME=(); D_FOLDER=(); D_SCRIPT=(); D_SETTINGS=(); D_HINT=()
D_THEMES=()      # the device's theme names, space-separated; empty if it has no themes
D_HELPER=()      # the name of the device's helper program for the MPC; empty if it has none
D_HELPER_BUILT=()  # yes/no: the program itself is in the device's folder here (it is built, not written)
D_READY=()       # "yes", or why it can't be installed from this copy of the project
D_INSTALLED=()   # yes/no, from the MPC
D_SEL=()         # 1 = chosen for this run
N=0

# conf FILE KEY -> the value of KEY= in a device.conf (first match; trailing blanks dropped)
conf() { sed -n "s/^$2=//p" "$1" | head -n 1 | tr -d '\r' | sed 's/[[:space:]]*$//'; }

load_devices() {
  local dir id file name folder script settings hint ready i themes helper built
  for dir in "$CONTROLLERS"/*/; do
    file="${dir}device.conf"
    [ -f "$file" ] || continue
    id=$(basename "$dir")
    name=$(conf "$file" name); folder=$(conf "$file" folder); script=$(conf "$file" script)
    settings=$(conf "$file" settings); hint=$(conf "$file" hint); themes=$(conf "$file" themes)
    helper=$(conf "$file" helper)
    # The folder name ends up in "rm -rf" on the MPC, and the script name in file names and
    # log searches: refuse anything but plain names.
    case "$id" in ""|*[!a-z0-9-]*) die "controllers/$id: a device folder's name may only have a-z, 0-9 and -" ;; esac
    case "$folder" in
      ""|.|..|" "*) die "$file: folder= is missing or not a plain folder name" ;;
      *[!A-Za-z0-9\ ._-]*) die "$file: folder= may only have letters, digits, space, . _ and -" ;;
    esac
    case "$script" in
      ""|[0-9]*|*[!A-Za-z0-9_]*) die "$file: script= must be the script's name without .lua (letters, digits, _)" ;;
    esac
    [ -n "$name" ] || die "$file: name= is missing"
    case "$settings" in ""|faderTakeover) ;; *) die "$file: settings= knows only faderTakeover" ;; esac
    # A theme's name goes into a command on the MPC: plain words only.
    case "$themes" in *[!a-z0-9\ -]*) die "$file: themes= may only have names of a-z, 0-9 and -, with spaces between" ;; esac
    # The helper's name is a file name and a service name on the MPC.
    case "$helper" in *[!a-z0-9-]*|-*) die "$file: helper= may only have a-z, 0-9 and -" ;; esac
    built=no
    if [ -n "$helper" ]; then
      [ -f "${dir}${helper}.sh" ] || die "$file: helper=$helper, but there is no ${dir}${helper}.sh"
      [ -f "${dir}${helper}" ] && built=yes
    fi
    i=0
    while [ $i -lt $N ]; do
      [ "${D_FOLDER[$i]}" != "$folder" ] || die "$file: folder '$folder' is also used by ${D_ID[$i]}"
      [ "${D_SCRIPT[$i]}" != "$script" ] || die "$file: script '$script' is also used by ${D_ID[$i]}"
      i=$((i + 1))
    done
    if [ -f "${dir}device.ini" ] && ! grep -q "^script=${script}\.lua[[:space:]]*\$" "${dir}device.ini"; then
      die "$file: script=$script doesn't match script= in ${dir}device.ini"
    fi
    ready=yes
    if [ ! -f "${dir}${script}.lua" ]; then ready="no ${script}.lua"
    elif [ ! -f "${dir}${script}.ini" ]; then ready="not signed yet: no ${script}.ini"
    elif ! grep -q '^checksum=' "${dir}${script}.ini"; then ready="not signed: ${script}.ini has no checksum= line"
    fi
    D_ID[$N]="$id"; D_NAME[$N]="$name"; D_FOLDER[$N]="$folder"; D_SCRIPT[$N]="$script"
    D_SETTINGS[$N]="$settings"; D_HINT[$N]="$hint"; D_READY[$N]="$ready"; D_THEMES[$N]="$themes"
    D_HELPER[$N]="$helper"; D_HELPER_BUILT[$N]="$built"
    D_INSTALLED[$N]=no; D_SEL[$N]=0
    N=$((N + 1))
  done
  [ $N -gt 0 ] || die "no devices found in $CONTROLLERS - run this from the project folder"
}

# index_of ID -> prints the device's index; fails if there is no such device
index_of() {
  local i=0
  while [ $i -lt $N ]; do
    if [ "${D_ID[$i]}" = "$1" ]; then echo $i; return 0; fi
    i=$((i + 1))
  done
  return 1
}

id_list() { local i=0 out=""; while [ $i -lt $N ]; do out="$out ${D_ID[$i]}"; i=$((i + 1)); done; echo "${out# }"; }
count_selected() { local i=0 n=0; while [ $i -lt $N ]; do [ "${D_SEL[$i]}" = 1 ] && n=$((n + 1)); i=$((i + 1)); done; echo $n; }
takes_takeover() { [ "${D_SETTINGS[$1]}" = faderTakeover ]; }
has_themes() { [ -n "${D_THEMES[$1]}" ]; }
has_helper() { [ -n "${D_HELPER[$1]}" ]; }
helper_built() { [ "${D_HELPER_BUILT[$1]}" = yes ]; }
# <helper>.so: the library the device's script loads to start the helper on the MPC by itself.
helper_lib() { has_helper "$1" && [ -f "$CONTROLLERS/${D_ID[$1]}/${D_HELPER[$1]}.so" ]; }
# has_theme INDEX NAME -> 0 if the device has a theme of that name
has_theme() { case " ${D_THEMES[$1]} " in *" $2 "*) return 0 ;; *) return 1 ;; esac; }

list_devices() {
  local i=0
  echo "Devices:"
  while [ $i -lt $N ]; do
    if [ "${D_READY[$i]}" = yes ]; then printf '  %-14s %s\n' "${D_ID[$i]}" "${D_NAME[$i]}"
    else printf '  %-14s %s   (%s)\n' "${D_ID[$i]}" "${D_NAME[$i]}" "${D_READY[$i]}"; fi
    if has_themes $i; then printf '  %-14s   themes: %s\n' "" "${D_THEMES[$i]}"; fi
    if has_helper $i && ! helper_built $i; then
      printf '  %-14s   (its helper program, %s, is not built: it would be installed without)\n' "" "${D_HELPER[$i]}"
    fi
    i=$((i + 1))
  done
}

# choose_devices "install"|"remove": a tick list on the terminal. Sets D_SEL. For install
# it lists the devices that can be installed, those already on the MPC ticked; for remove,
# the devices on the MPC, none ticked.
choose_devices() {
  local what="$1" i n reply word shown
  local M_IDX=()
  i=0; n=0
  while [ $i -lt $N ]; do
    if [ "$what" = install ] && [ "${D_READY[$i]}" = yes ]; then
      M_IDX[$n]=$i; n=$((n + 1)); D_SEL[$i]=0
      [ "${D_INSTALLED[$i]}" = yes ] && D_SEL[$i]=1
    elif [ "$what" = remove ] && [ "${D_INSTALLED[$i]}" = yes ]; then
      M_IDX[$n]=$i; n=$((n + 1)); D_SEL[$i]=0
    fi
    i=$((i + 1))
  done
  while :; do
    echo
    echo "Which devices do you want to $what?"
    i=0
    while [ $i -lt $n ]; do
      shown="${D_NAME[${M_IDX[$i]}]}"
      [ "$what" = install ] && [ "${D_INSTALLED[${M_IDX[$i]}]}" = yes ] && shown="$shown  (on the MPC now)"
      if [ "${D_SEL[${M_IDX[$i]}]}" = 1 ]; then printf '  %d) [x] %s\n' $((i + 1)) "$shown"
      else printf '  %d) [ ] %s\n' $((i + 1)) "$shown"; fi
      i=$((i + 1))
    done
    printf 'Type a number to tick or untick it (a = all), or press Enter to go on: '
    read -r reply || reply=""
    reply=$(lower "$reply" | tr ',' ' ')
    [ -n "$reply" ] || return 0
    for word in $reply; do
      case "$word" in
        a|all) i=0; while [ $i -lt $n ]; do D_SEL[${M_IDX[$i]}]=1; i=$((i + 1)); done ;;
        *[!0-9]*) echo "Please type a number from the list." ;;
        *) if [ "$word" -ge 1 ] && [ "$word" -le $n ]; then
             i=${M_IDX[$((word - 1))]}
             if [ "${D_SEL[$i]}" = 1 ]; then D_SEL[$i]=0; else D_SEL[$i]=1; fi
           else echo "Please type a number from the list."; fi ;;
      esac
    done
  done
}

# ---- arguments --------------------------------------------------------------------
HOST="${MPC_HOST:-}"; UNINSTALL=0; RESTART=ask; YES=0; TAKEOVER=""; TAKEOVER_GIVEN=0
WANT_IDS=""; ALL=0; LIST=0; THEME=""; PLAY=""; PLAY_GIVEN=0
while [ $# -gt 0 ]; do
  case "$1" in
    -d|--device)  [ $# -ge 2 ] || die "$1 needs a device ID (see --list)"
                  WANT_IDS="$WANT_IDS $(printf '%s' "$2" | tr ',' ' ')"; shift ;;
    --device=*)   WANT_IDS="$WANT_IDS $(printf '%s' "${1#--device=}" | tr ',' ' ')" ;;
    --all)        ALL=1 ;;
    --list)       LIST=1 ;;
    --takeover)   [ $# -ge 2 ] || die "--takeover needs a value: pickup, scaled or jump"
                  TAKEOVER="$2"; TAKEOVER_GIVEN=1; shift ;;
    --takeover=*) TAKEOVER="${1#--takeover=}"; TAKEOVER_GIVEN=1 ;;
    --theme)      [ $# -ge 2 ] || die "--theme needs a name (see --list)"
                  THEME="$2"; [ -n "$THEME" ] || die "--theme needs a name (see --list)"; shift ;;
    --theme=*)    THEME="${1#--theme=}"; [ -n "$THEME" ] || die "--theme needs a name (see --list)" ;;
    --play-colour|--play-color)
                  [ $# -ge 2 ] || die "$1 needs a value: theme, white, green, clip or RRGGBB"
                  PLAY="$2"; PLAY_GIVEN=1; shift ;;
    --play-colour=*|--play-color=*) PLAY="${1#*=}"; PLAY_GIVEN=1 ;;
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

load_devices
if [ "$LIST" = 1 ]; then list_devices; exit 0; fi

if [ "$TAKEOVER_GIVEN" = 1 ]; then
  TAKEOVER=$(lower "$TAKEOVER")
  valid_takeover "$TAKEOVER" || die "unknown fader takeover '$TAKEOVER' (use pickup, scaled or jump)"
fi

THEME=$(lower "$THEME")
if [ "$PLAY_GIVEN" = 1 ]; then
  play=$(play_colour "$PLAY") || die "unknown play colour '$PLAY' (use theme, white, green, clip or six hex digits like FF8800)"
  PLAY="$play"
fi
if [ -n "$THEME" ]; then
  found=0; all_themes=""
  i=0; while [ $i -lt $N ]; do has_theme $i "$THEME" && found=1; all_themes="$all_themes ${D_THEMES[$i]}"; i=$((i + 1)); done
  [ "$found" = 1 ] || die "unknown theme '$THEME'. Themes:$(printf ' %s' $all_themes)"
fi
LOOK_GIVEN=0
if [ -n "$THEME" ] || [ "$PLAY_GIVEN" = 1 ]; then LOOK_GIVEN=1; fi
[ "$LOOK_GIVEN" = 0 ] || [ "$UNINSTALL" = 0 ] || die "--theme and --play-colour can't be used with --uninstall"

# --device: every ID must be a device; to install, it must also be signed.
EXPLICIT=0
for id in $WANT_IDS; do
  i=$(index_of "$id") || die "unknown device '$id'. Devices: $(id_list)"
  if [ "$UNINSTALL" = 0 ] && [ "${D_READY[$i]}" != yes ]; then
    die "$id can't be installed from this copy of the project (${D_READY[$i]})"
  fi
  D_SEL[$i]=1; EXPLICIT=1
done
[ "$EXPLICIT" = 0 ] || [ "$ALL" = 0 ] || die "use --device or --all, not both"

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

# ---- talk to the MPC --------------------------------------------------------------
# One connection asks everything: the MPC's version and model, which devices are on it,
# and the APC's current fader takeover.
probe_script="
  printf 'version=%s\n' \"\$(cat /usr/share/Akai/SME0/VERSION 2>/dev/null)\"
  printf 'model=%s\n' \"\$(tr -d '\\000' < /sys/firmware/devicetree/base/model 2>/dev/null)\"
  if [ -d '/nvme/MPC Documents' ]; then echo docs=yes; else echo docs=no; fi"
i=0
while [ $i -lt $N ]; do
  dest="$DEVICES_DIR/${D_FOLDER[$i]}"
  probe_script="$probe_script
  if [ -d '$dest' ]; then echo 'installed.${D_ID[$i]}=yes'; else echo 'installed.${D_ID[$i]}=no'; fi"
  if takes_takeover $i; then
    probe_script="$probe_script
  printf 'takeover.${D_ID[$i]}=%s\n' \"\$(grep -i -o -E '^ *faderTakeover *= *.?(pickup|scaled|jump)' '$dest/settings.txt' 2>/dev/null | grep -i -o -E '(pickup|scaled|jump)\$' | head -n 1)\""
  fi
  i=$((i + 1))
done

echo "Connecting to ${TARGET} ..."
probe=$(ssh -n "${SSH_OPTS[@]}" "$TARGET" "$probe_script") || die "couldn't connect to ${TARGET}. Check the address, that the MPC is on the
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

N_INSTALLED=0; N_READY=0; ONLY_READY=-1; ONLY_INSTALLED=-1
i=0
while [ $i -lt $N ]; do
  if [ "$(field "installed.${D_ID[$i]}")" = yes ]; then
    D_INSTALLED[$i]=yes; N_INSTALLED=$((N_INSTALLED + 1)); ONLY_INSTALLED=$i
  fi
  if [ "${D_READY[$i]}" = yes ]; then N_READY=$((N_READY + 1)); ONLY_READY=$i; fi
  i=$((i + 1))
done

# ---- which devices ----------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  if [ "$EXPLICIT" = 1 ]; then
    :
  elif [ "$N_INSTALLED" = 0 ]; then
    echo "Nothing to remove: none of these devices is on the MPC."; exit 0
  elif [ "$ALL" = 1 ]; then
    i=0; while [ $i -lt $N ]; do [ "${D_INSTALLED[$i]}" = yes ] && D_SEL[$i]=1; i=$((i + 1)); done
  elif [ "$N_INSTALLED" = 1 ]; then
    D_SEL[$ONLY_INSTALLED]=1
  elif [ -t 0 ] && [ "$YES" = 0 ]; then
    choose_devices remove
  else
    die "more than one device is on the MPC: say which to remove with --device (or --all).
       Devices: $(id_list)"
  fi
else
  [ "$N_READY" -gt 0 ] || die "none of the devices in this copy of the project is signed (see tools/README.md)"
  if [ "$EXPLICIT" = 1 ]; then
    :
  elif [ "$ALL" = 1 ]; then
    i=0; while [ $i -lt $N ]; do [ "${D_READY[$i]}" = yes ] && D_SEL[$i]=1; i=$((i + 1)); done
  elif [ "$N_READY" = 1 ]; then
    D_SEL[$ONLY_READY]=1
  elif [ "$TAKEOVER_GIVEN" = 1 ] || [ "$LOOK_GIVEN" = 1 ]; then
    # --takeover alone means the device that has a fader takeover; --theme and --play-colour
    # alone, the device that has themes.
    i=0; while [ $i -lt $N ]; do
      if [ "${D_READY[$i]}" = yes ]; then
        if [ "$TAKEOVER_GIVEN" = 1 ] && takes_takeover $i; then D_SEL[$i]=1; fi
        if [ "$LOOK_GIVEN" = 1 ] && has_themes $i; then D_SEL[$i]=1; fi
      fi
      i=$((i + 1))
    done
  elif [ -t 0 ] && [ "$YES" = 0 ]; then
    choose_devices install
  else
    # Nobody to ask: update what is already there.
    i=0; while [ $i -lt $N ]; do
      [ "${D_INSTALLED[$i]}" = yes ] && [ "${D_READY[$i]}" = yes ] && D_SEL[$i]=1
      i=$((i + 1))
    done
    [ "$(count_selected)" -gt 0 ] || die "no device chosen, and none is on the MPC yet: say which with --device (or --all).
       Devices: $(id_list)"
  fi
fi
if [ "$(count_selected)" = 0 ]; then echo "Nothing chosen."; exit 1; fi

# ---- uninstall --------------------------------------------------------------------
if [ "$UNINSTALL" = 1 ]; then
  remove_script="set -e"; names=""; removed=0
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      dest="$DEVICES_DIR/${D_FOLDER[$i]}"
      if [ "${D_INSTALLED[$i]}" != yes ]; then
        echo "${D_NAME[$i]}: nothing to remove, '$dest' isn't there."
      else
        if has_helper $i; then
          # Stop the helper first (its own script knows how; else the service by name), and
          # take away the copy it ran from.
          remove_script="$remove_script
  { sh '$dest/${D_HELPER[$i]}.sh' stop || systemctl stop '${D_HELPER[$i]}'; } >/dev/null 2>&1 || true
  rm -f '/run/${D_HELPER[$i]}'"
        fi
        remove_script="$remove_script
  rm -rf '$dest'"
        names="$names
  ${D_NAME[$i]}: '$dest'"
        removed=$((removed + 1))
      fi
    fi
    i=$((i + 1))
  done
  [ "$removed" -gt 0 ] || exit 0
  echo "To remove from the MPC:$names"
  [ "$YES" = 1 ] || ask "Remove?" || { echo "Cancelled."; exit 1; }
  ssh -n "${SSH_OPTS[@]}" "$TARGET" "$remove_script
  sync" || die "couldn't remove the device folder(s)"
  echo "Removed. A removed device stops working with the MPC after the MPC software restarts."
fi

# ---- install ----------------------------------------------------------------------
if [ "$UNINSTALL" = 0 ]; then
  case " $TESTED_VERSIONS " in
    *" $VERSION "*) ;;
    *)
      warn "these scripts have only been tested on MPC OS ${TESTED_VERSIONS}.
         The MPC checks a signature tied to its OS version, so on ${VERSION} it may
         silently refuse to load them (nothing breaks; the device just won't respond)."
      [ "$YES" = 1 ] || ask "Install anyway?" || { echo "Cancelled."; exit 1; }
      ;;
  esac
  case ", $TESTED_MODELS, " in
    *", ${MODEL#Akai Professional }, "*) ;;
    *) echo "Note: ${MODEL:-this model} hasn't been tested yet (tested: $TESTED_MODELS)." ;;
  esac

  # Check the local files of each chosen device.
  ASK_TAKEOVER=-1; LOOK_DEVICE=-1
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      lua="$CONTROLLERS/${D_ID[$i]}/${D_SCRIPT[$i]}.lua"
      [ "${D_READY[$i]}" = yes ] || die "${D_ID[$i]} can't be installed (${D_READY[$i]})"
      if LC_ALL=C grep -q $'\r' "$lua"; then
        die "${D_SCRIPT[$i]}.lua has Windows (CRLF) line endings, so the MPC would refuse it.
       Download the project again (git clone, or the GitHub ZIP) without converting line endings."
      fi
      if takes_takeover $i && [ "$ASK_TAKEOVER" = -1 ]; then ASK_TAKEOVER=$i; fi
      if has_themes $i && [ "$LOOK_DEVICE" = -1 ]; then LOOK_DEVICE=$i; fi
    fi
    i=$((i + 1))
  done

  # Theme and play colour: only written when asked for, into the settings the MPC has.
  if [ "$LOOK_GIVEN" = 1 ]; then
    [ "$LOOK_DEVICE" != -1 ] || die "--theme and --play-colour are for a device with themes: none of the chosen devices has any"
    if [ -n "$THEME" ]; then
      has_theme $LOOK_DEVICE "$THEME" || die "${D_ID[$LOOK_DEVICE]} has no theme '$THEME'. Themes: ${D_THEMES[$LOOK_DEVICE]}"
    fi
  fi

  # Fader takeover: --takeover, else ask, offering what the MPC has now (or the default).
  if [ "$ASK_TAKEOVER" = -1 ]; then
    [ "$TAKEOVER_GIVEN" = 0 ] || warn "--takeover ignored: none of the chosen devices has faders"
  elif [ -z "$TAKEOVER" ]; then
    CURRENT=$(lower "$(field "takeover.${D_ID[$ASK_TAKEOVER]}")")
    valid_takeover "$CURRENT" || CURRENT="$DEFAULT_TAKEOVER"
    if [ "$YES" = 1 ]; then TAKEOVER="$CURRENT"; else TAKEOVER=$(choose_takeover "$CURRENT"); fi
  fi

  echo "Copying files ..."
  stage_script="rm -rf $STAGE"
  install_script="set -e"
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      id="${D_ID[$i]}"; script="${D_SCRIPT[$i]}"; dest="$DEVICES_DIR/${D_FOLDER[$i]}"
      stage_script="$stage_script && mkdir -p $STAGE/$id"
      install_script="$install_script
  mkdir -p '$dest'
  cp $STAGE/$id/$script.ini $STAGE/$id/$script.lua '$dest/'"
      if has_helper $i; then
        install_script="$install_script
  cp $STAGE/$id/${D_HELPER[$i]}.sh '$dest/'"
        if helper_built $i; then
          install_script="$install_script
  cp $STAGE/$id/${D_HELPER[$i]} '$dest/'"
        else
          warn "${D_NAME[$i]}: its helper program (${D_HELPER[$i]}) is not built, so it is installed without.
         Build it with controllers/$id/helper/build.sh (needs Go) and run this again."
        fi
        if helper_lib $i; then
          install_script="$install_script
  cp $STAGE/$id/${D_HELPER[$i]}.so '$dest/'"
        fi
      fi
      if takes_takeover $i; then
        install_script="$install_script
  printf '%s\n' '-- ${D_FOLDER[$i]} settings, written by the installer (see the README).' \\
    '-- faderTakeover: pickup, scaled or jump' 'faderTakeover = $TAKEOVER' > '$dest/settings.txt'"
      fi
      if [ "$LOOK_GIVEN" = 1 ] && [ "$i" = "$LOOK_DEVICE" ]; then
        # Take out the lines that set what is being changed, keep every other line, add the
        # new ones. (No file yet: start one with a line saying what it is.)
        drop=""; add=""
        if [ -n "$THEME" ]; then drop="$drop|theme"; add="$add 'theme = $THEME'"; fi
        if [ "$PLAY_GIVEN" = 1 ]; then drop="$drop|playColou?r"; add="$add 'playColour = \"$PLAY\"'"; fi
        install_script="$install_script
  f='$dest/settings.txt'
  [ -f \"\$f\" ] || printf '%s\n' '-- ${D_FOLDER[$i]} settings (see the README). The installer and the display helper write this file.' > \"\$f\"
  { grep -v -E '^[[:space:]]*(${drop#|})[[:space:]]*=' \"\$f\" || true; printf '%s\n'$add; } > \"\$f.new\"
  mv \"\$f.new\" \"\$f\""
      fi
    fi
    i=$((i + 1))
  done
  install_script="$install_script
  rm -rf $STAGE
  sync"
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      id="${D_ID[$i]}"; script="${D_SCRIPT[$i]}"; dest="$DEVICES_DIR/${D_FOLDER[$i]}"
      install_script="$install_script
  printf 'sum.$id.lua=%s\n' \"\$(sha256sum '$dest/$script.lua' | awk '{print \$1}')\"
  printf 'sum.$id.ini=%s\n' \"\$(sha256sum '$dest/$script.ini' | awk '{print \$1}')\""
      if has_helper $i; then
        install_script="$install_script
  printf 'sum.$id.helper.sh=%s\n' \"\$(sha256sum '$dest/${D_HELPER[$i]}.sh' | awk '{print \$1}')\""
        if helper_built $i; then
          install_script="$install_script
  printf 'sum.$id.helper=%s\n' \"\$(sha256sum '$dest/${D_HELPER[$i]}' | awk '{print \$1}')\""
        fi
        if helper_lib $i; then
          install_script="$install_script
  printf 'sum.$id.helper.so=%s\n' \"\$(sha256sum '$dest/${D_HELPER[$i]}.so' | awk '{print \$1}')\""
        fi
      fi
    fi
    i=$((i + 1))
  done

  ssh -n "${SSH_OPTS[@]}" "$TARGET" "$stage_script" || die "couldn't prepare $STAGE on the MPC"
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      src="$CONTROLLERS/${D_ID[$i]}/${D_SCRIPT[$i]}"
      files=("$src.ini" "$src.lua")
      if has_helper $i; then
        files+=("$CONTROLLERS/${D_ID[$i]}/${D_HELPER[$i]}.sh")
        if helper_built $i; then files+=("$CONTROLLERS/${D_ID[$i]}/${D_HELPER[$i]}"); fi
        if helper_lib $i; then files+=("$CONTROLLERS/${D_ID[$i]}/${D_HELPER[$i]}.so"); fi
      fi
      scp -q "${SSH_OPTS[@]}" "${files[@]}" "$TARGET:$STAGE/${D_ID[$i]}/" </dev/null \
        || die "copying ${D_NAME[$i]} to the MPC failed"
    fi
    i=$((i + 1))
  done
  probe=$(ssh -n "${SSH_OPTS[@]}" "$TARGET" "$install_script") || die "couldn't install into '$DEVICES_DIR'"

  # The MPC's copies must be byte-for-byte the local files (field reads $probe).
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      src="$CONTROLLERS/${D_ID[$i]}/${D_SCRIPT[$i]}"
      for ext in lua ini; do
        want=$(sha256 "$src.$ext"); got=$(field "sum.${D_ID[$i]}.$ext")
        [ "$got" = "$want" ] || die "${D_SCRIPT[$i]}.$ext on the MPC doesn't match (local $want, MPC ${got:-none})"
      done
      if has_helper $i; then
        helper="${D_HELPER[$i]}"
        for ext in .sh "" .so; do
          [ -n "$ext" ] || helper_built $i || continue
          [ "$ext" != .so ] || helper_lib $i || continue
          want=$(sha256 "$CONTROLLERS/${D_ID[$i]}/$helper$ext"); got=$(field "sum.${D_ID[$i]}.helper$ext")
          [ "$got" = "$want" ] || die "$helper$ext on the MPC doesn't match (local $want, MPC ${got:-none})"
        done
      fi
      if takes_takeover $i; then
        echo "${D_NAME[$i]}: installed to '$DEVICES_DIR/${D_FOLDER[$i]}' (verified). Fader takeover: $TAKEOVER."
      elif [ "$LOOK_GIVEN" = 1 ] && [ "$i" = "$LOOK_DEVICE" ]; then
        look=""
        [ -z "$THEME" ] || look="$look Theme: $THEME."
        [ "$PLAY_GIVEN" = 0 ] || look="$look Play colour: $PLAY."
        echo "${D_NAME[$i]}: installed to '$DEVICES_DIR/${D_FOLDER[$i]}' (verified).$look"
      else
        echo "${D_NAME[$i]}: installed to '$DEVICES_DIR/${D_FOLDER[$i]}' (verified)."
      fi
    fi
    i=$((i + 1))
  done

  # Helper programs: start the copy just installed, in place of the one running. This is not
  # the MPC software, and nothing of the MPC's own is restarted. Without a new program (it
  # isn't built here) one that is already on the MPC is started, if it isn't running.
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ] && has_helper $i; then
      helper="${D_HELPER[$i]}"; dest="$DEVICES_DIR/${D_FOLDER[$i]}"
      if helper_built $i; then verb=restart; else verb=start; fi
      if ssh -n "${SSH_OPTS[@]}" "$TARGET" "sh '$dest/$helper.sh' $verb && sleep 2 && sh '$dest/$helper.sh' status >/dev/null"; then
        if helper_lib $i; then
          echo "${D_NAME[$i]}: its helper program ($helper) is running. After a power-on its script starts it."
        else
          echo "${D_NAME[$i]}: its helper program ($helper) is running. Without $helper.so (not built) the MPC"
          echo "  can't start it: after the MPC has been switched off and on, run this again with --no-restart."
        fi
      elif helper_built $i; then
        warn "${D_NAME[$i]}: its helper program ($helper) did not start. See:
         ssh ${TARGET} 'journalctl -u $helper -n 20 --no-pager'"
      else
        echo "${D_NAME[$i]}: no helper program ($helper) is running on the MPC."
      fi
    fi
    i=$((i + 1))
  done
fi

# ---- restart the MPC software -----------------------------------------------------
# The arguments that repeat this run's choice of devices, for the "run again" hint.
AGAIN=""
i=0; while [ $i -lt $N ]; do [ "${D_SEL[$i]}" = 1 ] && AGAIN="$AGAIN,${D_ID[$i]}"; i=$((i + 1)); done
AGAIN="--device ${AGAIN#,}"

if [ "$RESTART" = ask ]; then
  echo
  echo "The MPC loads device scripts when its software starts. Restarting it now"
  echo "LOSES ANY UNSAVED WORK on the MPC. (Or skip this and power-cycle the MPC later.)"
  if [ "$UNINSTALL" = 0 ] && [ "$ASK_TAKEOVER" != -1 ]; then
    echo "If you only changed the fader takeover, answer no: unplugging and replugging the ${D_FOLDER[$ASK_TAKEOVER]} applies it."
  fi
  if [ "$UNINSTALL" = 0 ] && [ "$LOOK_GIVEN" = 1 ]; then
    echo "If you only changed the theme or the play colour, answer no: unplugging and replugging the ${D_FOLDER[$LOOK_DEVICE]} applies it."
  fi
  if ask "Have you saved, and should I restart the MPC software now?"; then RESTART=yes; else RESTART=no; fi
fi

if [ "$RESTART" = yes ] && [ "$UNINSTALL" = 1 ]; then
  echo "Restarting the MPC software (takes ~20 s) ..."
  ssh -n "${SSH_OPTS[@]}" "$TARGET" 'systemctl restart acvs' || die "restart failed - restart or power-cycle the MPC yourself"
  echo "Done."
elif [ "$RESTART" = yes ]; then
  # Each script logs "<script>: script file loaded" when the MPC accepts it, and
  # "<script>: ready" when it finds its device. Wait for the first from every chosen
  # script, then a little longer for the second.
  TAGS=""
  i=0; while [ $i -lt $N ]; do [ "${D_SEL[$i]}" = 1 ] && TAGS="$TAGS ${D_SCRIPT[$i]}"; i=$((i + 1)); done
  echo "Restarting the MPC software (takes ~20 s) ..."
  log=$(ssh -n "${SSH_OPTS[@]}" "$TARGET" "tags='${TAGS# }'"'
    t=@$(date +%s)
    systemctl restart acvs || exit 1
    journal() { journalctl -u acvs --since $t --no-pager 2>/dev/null; }
    all() { for s in $tags; do journal | grep -qi "$s: $1" || return 1; done; }
    i=0
    while [ $i -lt 20 ]; do sleep 2; i=$((i + 1)); all "script file loaded" && break; done
    i=0
    while [ $i -lt 4 ]; do all "ready" && break; sleep 2; i=$((i + 1)); done
    for s in $tags; do
      journal | grep -i "$s: " | tail -n 5 | sed "s/^/$s|/"
      if journal | grep -i "$s: " | grep -qi "failed"; then echo "status.$s=failed"
      elif journal | grep -qi "$s: ready"; then echo "status.$s=ready"
      elif journal | grep -qi "$s: script file loaded"; then echo "status.$s=loaded"
      else echo "status.$s=none"; fi
    done
  ') || die "restart failed - restart or power-cycle the MPC yourself"
  i=0
  while [ $i -lt $N ]; do
    if [ "${D_SEL[$i]}" = 1 ]; then
      script="${D_SCRIPT[$i]}"; name="${D_NAME[$i]}"
      # The last few log lines are shown; the verdict comes from the whole log (status.*).
      lines=$(printf '%s\n' "$log" | sed -n "s/^$script|//p")
      status=$(printf '%s\n' "$log" | sed -n "s/^status\.$script=//p" | head -n 1)
      [ -n "$lines" ] && printf '%s\n' "$lines" | sed 's/^/  log: /'
      if [ "$status" = failed ]; then
        warn "$name: the MPC reported a problem with the script. See:
         ssh ${TARGET} 'journalctl -u acvs | grep -i \"$script: \"'"
      elif [ "$status" = ready ]; then
        echo "$name: done - the script is running and has found the device."
      elif [ "$status" = loaded ]; then
        echo "$name: done - the script is loaded. Plug it in (or replug it). ${D_HINT[$i]}"
      else
        echo "$name: the MPC restarted, but hasn't logged the script yet. Plug the device in; if"
        echo "  nothing happens, check with:  ssh ${TARGET} 'journalctl -u acvs | grep -i \"$script: \"'"
      fi
    fi
    i=$((i + 1))
  done
elif [ "$UNINSTALL" = 0 ]; then
  echo
  echo "Next: save your work, then restart the MPC (power-cycle it, or run"
  echo "  ./install.sh --restart ${AGAIN} ${HOST}"
  echo "again), and plug the device in."
  i=0
  while [ $i -lt $N ]; do
    [ "${D_SEL[$i]}" = 1 ] && [ -n "${D_HINT[$i]}" ] && echo "  ${D_NAME[$i]}: ${D_HINT[$i]}"
    i=$((i + 1))
  done
  if [ "$ASK_TAKEOVER" != -1 ]; then
    echo "(If you only changed the fader takeover, unplugging and replugging the ${D_FOLDER[$ASK_TAKEOVER]} is enough.)"
  fi
  if [ "$LOOK_GIVEN" = 1 ]; then
    echo "(If you only changed the theme or the play colour, unplugging and replugging the ${D_FOLDER[$LOOK_DEVICE]} is enough.)"
  fi
fi
