#!/usr/bin/env bash
# R7 (audit R1 / image paste): prove the clipboard-image wiring runs in the
# live binary. The bridge itself is REMOTE-only (herdr main.rs:165 "only
# active in herdr --remote"; endpoint_accepts_local_images gates it), so on
# the local socket ctrl+v must PASS THROUGH to the pane exactly like herdr's
# local path. This proof: (1) launches venule against the live server,
# (2) sends ctrl+v (the remote_image_paste default), (3) verifies venule
# stays alive and keeps rendering, (4) preserves panes/focus/zoom.
# Read-mostly: the only pane mutation is the pass-through keystroke itself.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/residuals-verify"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; mkdir -p "$EV/frames-r7"
herdr pane list > "$EV/r7-panes-before.json" || exit 2
herdr pane layout > "$EV/r7-layout-before.json" || exit 2
# ctrl+v = $'\x16' (VERBATIN / quoted-insert in readline). Sent bare (a direct
# binding, no prefix). A second ctrl+v+v then a benign key keeps the pane
# app in a known state; the frame capture proves venule kept rendering.
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 --log "$EV/r7-session.log" --raw "$EV/r7-session.raw" \
 --at 0.3:resize:${COLS}x${ROWS} \
 --at 1.2:key:$'\x16' \
 --at 3.0:key:$'\x16' --at 3.4:key:v \
 --at 5.0:key:$'\x16' \
 --at 7.0:key:$'\x03' \
 -- "$CLIENT" > "$EV/r7-stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/r7-harness-exit.txt"
"$RENDER" --raw "$EV/r7-session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-r7" --prefix frame --colors=1 > "$EV/r7-render.log" 2>&1
herdr pane list > "$EV/r7-panes-after.json"; herdr pane layout > "$EV/r7-layout-after.json"
echo "harness=$HRC focus_before=$(grep -o 'focused_pane_id[^,}]*' "$EV/r7-layout-before.json" | head -1) focus_after=$(grep -o 'focused_pane_id[^,}]*' "$EV/r7-layout-after.json" | head -1) frames=$(ls "$EV/frames-r7"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')"