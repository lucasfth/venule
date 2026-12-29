#!/usr/bin/env bash
# R6 (audit R7 / O3 follow-up): prove the popup geometry over the live server.
#   1. help overlay  (prefix+?)  -> 76x22 popup centered over the desktop
#   2. omni popup    (prefix+g)  -> server popup FLOATING over the desktop
#   3. confirm-close (prefix+D)  -> 64x6 popup centered, cancelled with n
# Read-mostly: the omni command + popup close are the only server mutations
# (the P6g command-invocation path); panes/focus/zoom preserved (before/after).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/residuals-verify"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; mkdir -p "$EV/frames-r6"
herdr pane list > "$EV/r6-panes-before.json" || exit 2
herdr pane layout > "$EV/r6-layout-before.json" || exit 2
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 16 --log "$EV/r6-session.log" --raw "$EV/r6-session.raw" \
 --at 0.3:resize:${COLS}x${ROWS} \
 --at 1.0:key:$'\x02' --at 1.3:key:? \
 --at 3.5:key:$'\x1b' \
 --at 4.5:key:$'\x02' --at 4.8:key:g \
 --at 9.0:key:$'\x1b' \
 --at 10.5:key:$'\x02' --at 10.8:key:D \
 --at 13.0:key:n \
 -- "$CLIENT" > "$EV/r6-stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/r6-harness-exit.txt"
"$RENDER" --raw "$EV/r6-session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-r6" --prefix frame --colors=1 > "$EV/r6-render.log" 2>&1
herdr pane list > "$EV/r6-panes-after.json"; herdr pane layout > "$EV/r6-layout-after.json"
echo "harness=$HRC focus_before=$(grep -o 'focused_pane_id[^,}]*' "$EV/r6-layout-before.json" | head -1) focus_after=$(grep -o 'focused_pane_id[^,}]*' "$EV/r6-layout-after.json" | head -1)"