#!/usr/bin/env bash
# S4 sidebar-scrolling parity — forced-overflow PTY proof.
#
# The live herdr server carries 2 agent panes + a 7-entry remote catalog, so
# the venule sidebar list (machine header + "agents" space row + 2 agent rows
# + 7 remote machine sections x 2 lines) is ~18 lines. A 14-row PTY gives a
# 12-row sidebar body -> forced overflow (max offset 6) and a live scrollbar.
#
# The sidebar renders as the LEFT COLUMN of the tiled view (default mode —
# --sidebar collapses the column when the server is tiled, see render_once).
# Wheel events are injected as SGR mouse sequences over that column (col 5 <
# sidebar width 26): scroll-down cb 65, scroll-up cb 64. herdr moves the list
# ONE row per notch (mouse.rs:1914-1930) and the offset is INDEPENDENT of the
# selection (state.rs:885) — the selection marker ([5/9] w9:p12Y) stays put
# while the window scrolls away from it.
#
# An early ESC closes the server-pushed Omni popup (which gates the mouse
# loop) so the wheel reaches the sidebar.
#
# Preservation baseline: `herdr pane list` / `herdr pane layout` are read-only;
# focused_pane_id + zoomed must be identical before/after (the client is a
# viewer — wheel scrolling never touches server focus/zoom). pid drifts.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/sidebar-scroll"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=14 COLS=100; mkdir -p "$EV/frames"

herdr pane list   > "$EV/panes-before.json"   || exit 2
herdr pane layout > "$EV/layout-before.json"  || exit 2

# Timeline: resize -> ESC (close omni) -> 4x wheel-down (offset 0->4, the
# tail remote sections are revealed and the selected agent row scrolls out of
# view) -> 2x wheel-up (offset 4->2, the selection is brought back). The
# window tracks the WHEEL, not the selection: at offset 4 the selected agent
# row is off-window and the window does NOT snap back (independent state).
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/session.log" --raw "$EV/session.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.5:key:$'\x1b' \
  --at 2.0:key:$'\x1b[<65;5;5M' \
  --at 2.6:key:$'\x1b[<65;5;5M' \
  --at 3.2:key:$'\x1b[<65;5;5M' \
  --at 3.8:key:$'\x1b[<65;5;5M' \
  --at 4.6:key:$'\x1b[<64;5;5M' \
  --at 5.2:key:$'\x1b[<64;5;5M' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"

"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix frame --colors=1 > "$EV/render.log" 2>&1

herdr pane list   > "$EV/panes-after.json"   || exit 3
herdr pane layout > "$EV/layout-after.json"  || exit 3

printf 'harness=%s\n' "$HRC"
printf 'before '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-before.json" | tr '\n' ' '; echo
printf 'after  '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-after.json" | tr '\n' ' '; echo
printf 'captured frames: '; find "$EV/frames" -name 'frame-*.txt' | wc -l