#!/usr/bin/env bash
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$REPO/evidence/sidebar-content"
mkdir -p "$EV/frames"; before=$(herdr pane list); layout=$(herdr pane layout); focus=$(printf '%s' "$layout" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//;s/"$//'); pid=$(ps -p 1716 -o pid= | tr -d ' ')
printf '%s\n' "$before" > "$EV/pane-list-before.json"; printf '%s\n' "$layout" > "$EV/pane-layout-before.json"
# Attach only venule. No pane-management keys are sent; detach is client-local.
"$REPO/harness/pty_harness" --rows 30 --cols 100 --timeout 8 --log "$EV/session.log" --raw "$EV/session.raw" --at 0.3:resize:100x30 --at 5.0:key:$'\x02d' -- "$REPO/client/client" > "$EV/stdout.txt" 2>&1
rc=$?; "$REPO/harness/render_capture" --raw "$EV/session.raw" --rows 30 --cols 100 --out "$EV/frames" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
herdr pane list > "$EV/pane-list-after.json"; herdr pane layout > "$EV/pane-layout-after.json"; after_focus=$(grep -o '"focused_pane_id":"[^"]*"' "$EV/pane-layout-after.json" | head -1 | sed 's/.*:"//;s/"$//'); after_pid=$(ps -p 1716 -o pid= | tr -d ' ')
cat > "$EV/proof-log.txt" <<LOG
client exit=$rc
before focus=$focus pid=$pid
after focus=$after_focus pid=$after_pid
pane lists identical: $(cmp -s "$EV/pane-list-before.json" "$EV/pane-list-after.json" && echo yes || echo no)
LOG
cat "$EV/proof-log.txt"
