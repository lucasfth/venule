#!/usr/bin/env bash
# Read-only live herdr state checks + client-only venule PTY capture.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/sidebar-detail"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=120; mkdir -p "$EV/frames"
herdr pane list > "$EV/panes-before.json" || exit 2
herdr pane layout > "$EV/layout-before.json" || exit 2
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 --log "$EV/session.log" --raw "$EV/session.raw" \
  --at 0.3:resize:${COLS}x${ROWS} --at 1.5:key:$'\x02b' --at 3.0:key:$'\x02b' --at 5.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"
"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames" --prefix frame --colors=1 > "$EV/render.log" 2>&1
herdr pane list > "$EV/panes-after.json" || exit 3
herdr pane layout > "$EV/layout-after.json" || exit 3
printf 'harness=%s\n' "$HRC"
printf 'before '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-before.json" | tr '\n' ' '; echo
printf 'after  '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-after.json" | tr '\n' ' '; echo
printf 'captured frames: '; find "$EV/frames" -name 'frame-*.txt' | wc -l
