#!/usr/bin/env bash
# Audit R1 PTY proof: run the SAME scripted key session through the baseline
# (full-frame) and blit (cell-diff) binaries; capture raw PTY streams; replay
# both through harness/render_capture; compare frames + byte counts.
# Read-only against the live herdr server (pane list/layout before/after).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/redraw-diff"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"
ROWS=30 COLS=120

run_one() {
  local BIN="$1" TAG="$2"
  local DIR="$EV/$TAG"
  mkdir -p "$DIR/frames"
  herdr pane list > "$DIR/panes-before.json" || return 2
  "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
    --log "$DIR/session.log" --raw "$DIR/session.raw" \
    --at 0.4:key:$'\x02' \
    --at 0.7:key:g \
    --at 1.0:key:down --at 1.4:key:down --at 1.8:key:down --at 2.2:key:down --at 2.6:key:down \
    --at 3.0:key:up --at 3.4:key:up \
    --at 3.8:key:w --at 4.1:key:6 \
    --at 4.5:key:bs \
    --at 5.0:resize:100x25 \
    --at 6.0:key:esc \
    -- "$BIN" > "$DIR/stdout.txt" 2>&1
  echo "$?" > "$DIR/harness-exit.txt"
  herdr pane list > "$DIR/panes-after.json" || return 3
  "$RENDER" --raw "$DIR/session.raw" --rows "$ROWS" --cols "$COLS" --out "$DIR/frames" --prefix frame --colors=1 > "$DIR/render.log" 2>&1
  printf '%s: harness=%s raw-bytes=%s frames=%s\n' "$TAG" "$(cat "$DIR/harness-exit.txt")" "$(wc -c < "$DIR/session.raw" | tr -d ' ')" "$(find "$DIR/frames" -name 'frame-*.txt' | wc -l | tr -d ' ')"
}

run_one "$EV/client-baseline" baseline
run_one "$EV/client-blit" blit