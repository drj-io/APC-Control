#!/bin/sh
# push2-helper.sh - runs the Push 2 display helper on the MPC, as a service of its own.
#
# This file and the program (push2-helper) are copied beside the Push 2 script by the installer.
#
#   sh push2-helper.sh start      start the helper, unless it is running. Needed after each
#                                 power-on: the service exists in memory only. The Push 2
#                                 script does it through push2-helper.so; so does the installer.
#   sh push2-helper.sh restart [-theme NAME]
#                                 stop it, and start the copy beside this file. The installer
#                                 does this after copying a new one. -theme forces a look,
#                                 whatever the script asks for, until the next restart.
#   sh push2-helper.sh stop       stop it (the display goes dark)
#   sh push2-helper.sh status     say whether it is running
#
# The helper runs as a transient systemd service (push2-helper), so it is not part of the MPC
# software: it has its own log (journalctl -u push2-helper) and is restarted if it fails.
# Nothing is written to the MPC's system: the service exists in memory only, and the program
# runs from a copy in /run (memory), so that the drive this folder is on is never kept busy
# and the file here can be replaced while the helper runs.
UNIT=push2-helper
RUN="${PUSH2_HELPER_RUN:-/run/$UNIT}"     # the running copy (another place only for tests)
HERE=$(cd "$(dirname "$0")" && pwd) || exit 1
unset LD_PRELOAD                           # the MPC software's own; not for what is started here

active() { systemctl is-active --quiet "$UNIT"; }
# (pidof, not pgrep -x: the MPC's busybox pgrep finds nothing with -x.)
others() { [ -n "$(pidof "$UNIT" 2>/dev/null)" ]; }

# Stop every helper there is: the service, and any started some other way (by hand, or by an
# older deploy.sh). Two must never draw at once. A plain TERM: the helper finishes the frame it
# is sending first, and the Push must never be left with part of a frame.
stop() {
  if active; then systemctl stop "$UNIT" || return 1; fi
  others || return 0
  for pid in $(pidof "$UNIT"); do kill -TERM "$pid" 2>/dev/null; done
  n=0
  while others && [ $n -lt 6 ]; do sleep 1; n=$((n + 1)); done
  if others; then echo "push2-helper.sh: a helper is still running and did not stop" >&2; return 1; fi
}

start() {
  if active; then return 0; fi
  if [ ! -f "$HERE/$UNIT" ]; then echo "push2-helper.sh: no $UNIT beside this file" >&2; return 1; fi
  stop || return 1
  cp "$HERE/$UNIT" "$RUN.new" && chmod 755 "$RUN.new" && mv -f "$RUN.new" "$RUN" || return 1
  systemctl reset-failed "$UNIT" >/dev/null 2>&1
  systemd-run --unit="$UNIT" --quiet --collect --description="Push 2 display helper" \
    -p Restart=on-failure -p RestartSec=3 -p Nice=10 "$RUN" run "$@"
}

command="${1:-}"
[ $# -gt 0 ] && shift
case "$command" in
  start)   start ;;
  restart) # only "-theme NAME" may follow, and NAME is a plain word
           case "$#:${1:-}:${2:-}" in
             0::) ;;
             2:-theme:*[!a-z]*|2:-theme:) echo "push2-helper.sh: -theme needs a theme's name" >&2; exit 2 ;;
             2:-theme:*) ;;
             *) echo "usage: sh push2-helper.sh restart [-theme NAME]" >&2; exit 2 ;;
           esac
           stop && start "$@" ;;
  stop)    stop ;;
  status)  if active; then echo "running"; else echo "not running"; exit 1; fi ;;
  *)       echo "usage: sh push2-helper.sh start | restart [-theme NAME] | stop | status" >&2; exit 2 ;;
esac
