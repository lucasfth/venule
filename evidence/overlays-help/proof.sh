#!/usr/bin/env bash
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/overlays-help"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; mkdir -p "$EV/frames"
herdr pane list > "$EV/panes-before.json" || exit 2
herdr pane layout > "$EV/layout-before.json" || exit 2
# Open keybind overlay, capture unfiltered. Then / focuses search, type copy.
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 --log "$EV/session.log" --raw "$EV/session.raw" \
 --at 0.3:resize:${COLS}x${ROWS} --at 1.5:key:$'\' --at 2.0:key:? --at 3.2:key:/ --at 4.2:key:c --at 4.5:key:o --at 4.8:key:p --at 5.1:key:y -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"
"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames" --prefix frame --colors=1 > "$EV/render.log" 2>&1
herdr pane list > "$EV/panes-after.json"; herdr pane layout > "$EV/layout-after.json"
echo "harness=$HRC focus_before=$(grep -o 'focused_pane_id[^,}]*' "$EV/layout-before.json" | head -1) focus_after=$(grep -o 'focused_pane_id[^,}]*' "$EV/layout-after.json" | head -1)"
