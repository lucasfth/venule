#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
OUT="$ROOT/evidence/remote-sidebar"
cd "$ROOT"
herdr pane list > "$OUT/panes-before.json"
herdr pane layout > "$OUT/layout-before.json"
PID_BEFORE="$(pgrep -f '^/Users/lucasfreytorreshanson/.local/libexec/herdr-patched$' | head -n1)"
printf '%s\n' "$PID_BEFORE" > "$OUT/server-pid-before.txt"
set +e
harness/pty_harness --rows 30 --cols 100 --timeout 20 --log "$OUT/session.log" --raw "$OUT/session.raw" -- client/client --remote 127.0.0.1:1
HARNESS_STATUS=$?
set -e
printf '%s\n' "$HARNESS_STATUS" > "$OUT/harness-exit.txt"
harness/render_capture --raw "$OUT/session.raw" --rows 30 --cols 100 --out "$OUT/frames" --prefix remote
herdr pane list > "$OUT/panes-after.json"
herdr pane layout > "$OUT/layout-after.json"
PID_AFTER="$(pgrep -f '^/Users/lucasfreytorreshanson/.local/libexec/herdr-patched$' | head -n1)"
printf '%s\n' "$PID_AFTER" > "$OUT/server-pid-after.txt"
[[ "$PID_BEFORE" == "$PID_AFTER" ]]
exit 0
