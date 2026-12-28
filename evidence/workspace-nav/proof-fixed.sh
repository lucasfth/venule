#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/workspace-nav"; H="$ROOT/harness/pty_harness"; R="$ROOT/harness/render_capture"; C="$ROOT/client/client"
ROWS=30 COLS=100
herdr pane list > "$EV/panes-fixed-before.json"
herdr pane layout > "$EV/layout-fixed-before.json"
herdr workspace list > "$EV/workspaces-fixed-before.json"
# In isolated cancel run begin on workspace 2; 1 previews workspace 1 then Esc.
"$H" --rows "$ROWS" --cols "$COLS" --timeout 12 --log "$EV/session-fixed.log" --raw "$EV/session-fixed.raw" \
 --at 0.3:resize:${COLS}x${ROWS} --at 1.5:key:$'\x02w' --at 3.5:key:1 --at 5.5:key:esc -- "$C" > "$EV/stdout-fixed.txt" 2>&1
printf '%s\n' "$?" > "$EV/harness-fixed-exit.txt"
"$R" --raw "$EV/session-fixed.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-fixed" --prefix frame --colors=1 > "$EV/render-fixed.log" 2>&1
herdr pane list > "$EV/panes-fixed-after.json"
herdr pane layout > "$EV/layout-fixed-after.json"
herdr workspace list > "$EV/workspaces-fixed-after.json"
