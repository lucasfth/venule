#!/usr/bin/env bash
# Client-only Navigate-mode PTY proof. Does not issue pane/workspace mutations via CLI.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/workspace-nav"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; LOG="$EV/session.log"; RAW="$EV/session.raw"; FRAMES="$EV/frames"
mkdir -p "$FRAMES"
herdr pane list > "$EV/panes-before.json" 2>&1 || exit 2
herdr pane layout > "$EV/layout-before.json" 2>&1 || exit 2
herdr workspace list > "$EV/workspaces-before.json" 2>&1 || exit 2
# Timeline: ctrl+b w opens Navigate, 1 previews workspace 1, Enter accepts.
# Second run: ctrl+b w, 1 previews workspace 1, Escape cancels.
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 --log "$LOG" --raw "$RAW" \
 --at 0.3:resize:${COLS}x${ROWS} --at 1.5:key:$'\x02w' --at 3.0:key:1 --at 4.5:key:enter \
 --at 6.0:key:$'\x02w' --at 7.5:key:1 --at 9.0:key:esc -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; printf '%s\n' "$HRC" > "$EV/harness-exit.txt"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/render.log" 2>&1
herdr pane list > "$EV/panes-after.json" 2>&1
herdr pane layout > "$EV/layout-after.json" 2>&1
herdr workspace list > "$EV/workspaces-after.json" 2>&1
