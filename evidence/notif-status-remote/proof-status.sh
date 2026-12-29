#!/usr/bin/env bash
# P-AUDIT V5 proof: the unified status model in the live agent panel.
# Venule against the LIVE server (never restarted); render_capture with
# --colors=1 records the SGR the client emits. The client.patch
# render_product_row model (audit V5) must show:
#   working  -> blue icon/label (137;180;250), text title (205;214;244)
#   blocked  -> yellow icon/label (249;226;175), yellow BOLD title
#   done     -> green icon/label (166;227;161)
#   idle     -> overlay0 icon/label (108;112;134)
#   unknown  -> overlay0 + DIM (\x1b[2m)
#   stale    -> overlay0 + DIM
# The pre-V5 styling keyed status_color (shell.rs map) off the LABEL:
# working was YELLOW (249;226;175) with no DIM on unknown — the frames
# below must not carry that combination for a working row.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/notif-status-remote"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; mkdir -p "$EV/frames-status"
herdr pane list > "$EV/panes-status-before.json" || exit 2
herdr agent list > "$EV/agents-status-before.json" 2>/dev/null || true

"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 10 --log "$EV/status-session.log" --raw "$EV/status-session.raw" \
  -- "$CLIENT" > "$EV/status-stdout.txt" 2>&1
echo "$?" > "$EV/status-harness-exit.txt"
"$RENDER" --raw "$EV/status-session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-status" --prefix frame --colors=1 > "$EV/status-render.log" 2>&1

herdr pane list > "$EV/panes-status-after.json" || exit 3
printf 'harness=%s frames=%s\n' "$(cat "$EV/status-harness-exit.txt")" "$(find "$EV/frames-status" -name 'frame-*.txt' | wc -l | tr -d ' ')"
exit 0