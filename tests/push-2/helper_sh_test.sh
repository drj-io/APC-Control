#!/usr/bin/env bash
# helper_sh_test.sh - push2-helper.sh (the script that runs the display helper on the MPC as a
# service) against stand-ins for systemctl, systemd-run and pidof: what it asks systemd for,
# and that it never leaves two helpers running.
#
# The stand-ins keep their state in files: "active" exists while the service runs, "strays"
# holds the PIDs of helpers started some other way, and "calls" lists what was run.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$ROOT/controllers/push-2/push2-helper.sh"
T=$(mktemp -d); trap 'kill $(cat "$T/strays" 2>/dev/null) 2>/dev/null; rm -rf "$T"' EXIT
mkdir "$T/bin" "$T/dev"
cp "$SCRIPT" "$T/dev/push2-helper.sh"
printf 'the program\n' > "$T/dev/push2-helper"

cat > "$T/bin/systemctl" <<'FAKE'
#!/bin/sh
echo "systemctl $*" >> "$T/calls"
case "$1" in
  is-active) [ -f "$T/active" ] ;;
  stop)      rm -f "$T/active" ;;
  *)         exit 0 ;;
esac
FAKE
cat > "$T/bin/systemd-run" <<'FAKE'
#!/bin/sh
echo "systemd-run $*" >> "$T/calls"
[ -f "$T/refuse" ] && exit 1
: > "$T/active"
FAKE
cat > "$T/bin/pidof" <<'FAKE'
#!/bin/sh
# only the helpers that are still alive
for pid in $(cat "$T/strays" 2>/dev/null); do kill -0 "$pid" 2>/dev/null && printf '%s ' "$pid"; done
FAKE
chmod +x "$T/bin/"*
export T PATH="$T/bin:$PATH" PUSH2_HELPER_RUN="$T/run-copy"

failed=0; count=0
ok()   { count=$((count + 1)); echo "  ok   $1"; }
fail() { count=$((count + 1)); failed=$((failed + 1)); echo "  FAIL $1"; }
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
run() { sh "$T/dev/push2-helper.sh" "$@" > "$T/out" 2>&1; }
calls() { grep -c "$1" "$T/calls" 2>/dev/null || true; }

: > "$T/calls"; run start
check "start: exits 0" "[ $? = 0 ]"
check "start: the program is copied to where it runs from" "cmp -s '$T/dev/push2-helper' '$T/run-copy'"
check "start: asks systemd for a service named push2-helper, restarted if it fails, running the copy" \
  "grep -q -- 'systemd-run --unit=push2-helper .*-p Restart=on-failure .*$T/run-copy run\$' '$T/calls'"

: > "$T/calls"; run start
check "start while running: nothing is started" "[ \$(calls systemd-run) = 0 ]"

: > "$T/calls"; printf 'a newer program\n' > "$T/dev/push2-helper"; run restart
check "restart: the service is stopped, then started" "[ \$(calls 'systemctl stop') = 1 ] && [ \$(calls systemd-run) = 1 ]"
check "restart: the new program is the one that runs" "cmp -s '$T/dev/push2-helper' '$T/run-copy'"

: > "$T/calls"; run restart -theme neon
check "restart -theme: the theme is handed to the program" "grep -q 'run-copy run -theme neon\$' '$T/calls'"
: > "$T/calls"; run restart -theme 'neon; reboot'
check "restart -theme with anything but a plain word: refused, nothing run" "[ $? = 2 ] && [ ! -s '$T/calls' ]"
: > "$T/calls"; run restart extra
check "restart with something else after it: refused" "[ $? = 2 ] && [ ! -s '$T/calls' ]"

run status; check "status while running: 'running', exit 0" "[ $? = 0 ] && grep -qx running '$T/out'"
: > "$T/calls"; run stop
check "stop: the service is stopped" "[ \$(calls 'systemctl stop') = 1 ] && [ ! -f '$T/active' ]"
run status; check "status when stopped: 'not running', exit 1" "[ $? = 1 ] && grep -qx 'not running' '$T/out'"

# A helper started some other way must be gone before the service starts: two never draw at once.
sleep 300 & stray=$!; disown
echo "$stray" > "$T/strays"
: > "$T/calls"; run start
check "start with another helper running: it is stopped first" "! kill -0 $stray 2>/dev/null"
check "start with another helper running: then the service starts" "[ \$(calls systemd-run) = 1 ]"
run stop

# One that will not stop: nothing is started beside it.
( trap '' TERM; while :; do sleep 1; done ) & stray=$!; disown
sleep 1                                   # let it set its trap
echo "$stray" > "$T/strays"
: > "$T/calls"; run start
check "a helper that won't stop: start fails and starts nothing" "[ $? != 0 ] && [ \$(calls systemd-run) = 0 ]"
kill -KILL "$stray" 2>/dev/null; : > "$T/strays"

rm -f "$T/dev/push2-helper"
: > "$T/calls"; run start
check "no program beside the script: start fails and says so" "[ $? != 0 ] && grep -q 'no push2-helper beside' '$T/out'"
printf 'the program\n' > "$T/dev/push2-helper"

: > "$T/refuse"; run start
check "systemd refusing: start fails" "[ $? != 0 ]"
rm -f "$T/refuse"

run; check "no command: usage, exit 2" "[ $? = 2 ] && grep -q usage '$T/out'"
run wibble; check "an unknown command: usage, exit 2" "[ $? = 2 ]"

echo "  $count check(s), $failed failed"
[ "$failed" = 0 ]
