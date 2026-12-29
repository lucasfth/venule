#!/usr/bin/env bash
# Mouse-parity proof (M1/S8 sidebar mouse, M2 split drag, T1 tab strip,
# T2 mode-bar suppression) — read-only live herdr state checks + a
# client-only venule PTY capture. Modeled on evidence/sidebar-detail/proof.sh
# and evidence/mouse/proof.sh. The server is NEVER restarted; pane list /
# layout are read except the scripted focus/tab cleanup below.
#
# BASH GLUE ONLY (repo rule: Blood/bash — the retired checks.py ported to
# checks.sh; jq reads the live-server JSON). The PTY proof runs under the
# BLOOD harness: harness/pty_harness stages the keys/mouse/resize and
# captures the raw session; harness/render_capture replays it into
# per-frame grids.
#
# Overflow arithmetic (the tab strip must overflow for the T1 checks): the
# desktop is 42 cols (68 - 26 sidebar). Venule tab segments are " label "
# (label + 2 spaces); a zoomed tab carries the " Z" suffix (tabs.rs:374-380).
# The live Personal tab is zoomed -> " Personal Z " = 12. FIVE "venule"
# scratch tabs (8 each) are staged: 12 + 5*8 = 52 > 42 (unzoomed Personal
# would give 10 + 40 = 50 > 42 too — the proof holds either way). The
# pre-rescue partial needed a leftover "venule-r5-copy" tab to overflow;
# this run creates its own overflow.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/mouse-parity"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
SOCK="$HOME/.config/herdr/herdr.sock"
ROWS=30 COLS=68
mkdir -p "$EV/frames"
api() { printf '%s\n' "$1" | timeout 5 nc -U "$SOCK" 2>/dev/null; }
server_ps() { ps -axo pid,etime,command | grep "herdr-patched server" | grep -v grep | head -1; }

# --- baseline: restore the pre-experiment focus (w9:p12Y), then record ---
api '{"id":"base-focus","method":"pane.focus","params":{"pane_id":"w9:p12Y"}}' > "$EV/base-focus.txt"
server_ps > "$EV/server-before.txt"
herdr pane list   > "$EV/panes-before.json"   || exit 2
herdr pane layout > "$EV/layout-before.json"  || exit 3
herdr tab list    > "$EV/tabs-before.json"    || exit 4

# --- the proof run (68x30: sidebar 26 + desktop 42) ---
#   0.3s  resize 68x30 + SIGWINCH (fix the macOS PTY winsize race)
#   2.0s  sidebar agent-row click (col 10, row 3 — the "agents" group's
#         first agent row; huginn = w9:p12Y live) -> pane.focus note (M1/S8)
#   3.0-4.4s  five ^Bc scratch tabs -> the strip overflows (52 > 42)
#   5.2s  " > " scroll-button click (col 66, row 0) -> tab strip scrolls (T1)
#   7.0s  tab-segment click (col 56, row 0) -> Down records the press,
#         Up (7.2s) completes it with tab.focus (herdr mouse.rs:1376-1386)
#   8.2s  ^B| (live-config binding probe on the focused tab)
#   9.5-10.1s  split-divider drag (col 47->38, row 12): Down grabs, drag
#         moves layout.set_split_ratio off 0.5, Up ends (M2)
#   11.5s resize 68x16 (the sidebar list overflows at 16 rows)
#   13.0/13.4s  wheel over the sidebar (col 10, row 8) -> list scrolls (S8)
#   14.6s scrollbar-track click (col 24, row 14) -> list jumps (S8)
#   16.0s ^Bd detach (quit)
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 18 \
  --log "$EV/session.log" --raw "$EV/session.raw" \
  --at 0.3:resize:68x30 --at 0.6:sigwinch \
  --at 2.0:key:$'\x1b[<0;11;4M'  --at 2.2:key:$'\x1b[<0;11;4m' \
  --at 3.0:key:$'\x02c' \
  --at 3.3:key:$'\x02c' \
  --at 3.6:key:$'\x02c' \
  --at 3.9:key:$'\x02c' \
  --at 4.2:key:$'\x02c' \
  --at 5.2:key:$'\x1b[<0;67;1M'  --at 5.4:key:$'\x1b[<0;67;1m' \
  --at 7.0:key:$'\x1b[<0;57;1M'  --at 7.2:key:$'\x1b[<0;57;1m' \
  --at 8.2:key:$'\x02|' \
  --at 9.5:key:$'\x1b[<0;48;13M' --at 9.9:key:$'\x1b[<32;39;13M' --at 10.1:key:$'\x1b[<0;39;13m' \
  --at 11.5:resize:68x16 --at 11.8:sigwinch \
  --at 13.0:key:$'\x1b[<64;11;9M' \
  --at 13.4:key:$'\x1b[<64;11;9M' \
  --at 14.6:key:$'\x1b[<0;25;15M' --at 14.8:key:$'\x1b[<0;25;15m' \
  --at 16.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"

"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix frame --colors=1 > "$EV/render.log" 2>&1

# --- mid state: the scratch tabs still exist; record the dragged ratio ---
herdr pane list   > "$EV/panes-mid.json"   || exit 5
herdr pane layout > "$EV/layout-mid.json"  || exit 5
herdr tab list    > "$EV/tabs-mid.json"    || exit 5

# --- restore: close every tab the run created (id-based — robust against
#     auto-renamed labels), restore the baseline focus ---
jq -r '.result.tabs[].tab_id' "$EV/tabs-before.json" | sort > "$EV/.tabs-before-ids"
: > "$EV/cleanup.txt"
jq -r '.result.tabs[].tab_id' "$EV/tabs-mid.json" | while read -r tid; do
  [ -n "$tid" ] || continue
  if ! grep -qxF "$tid" "$EV/.tabs-before-ids"; then
    herdr tab close "$tid" > /dev/null 2>&1
    echo "closed $tid" >> "$EV/cleanup.txt"
  fi
done
rm -f "$EV/.tabs-before-ids"
api '{"id":"post-focus","method":"pane.focus","params":{"pane_id":"w9:p12Y"}}' > "$EV/post-focus.txt"

# --- post state ---
server_ps > "$EV/server-after.txt"
herdr pane list   > "$EV/panes-after.json"   || exit 6
herdr pane layout > "$EV/layout-after.json"  || exit 6
herdr tab list    > "$EV/tabs-after.json"    || exit 6

printf 'harness=%s\n' "$HRC"
printf 'server before: '; cat "$EV/server-before.txt"
printf 'server after:  '; cat "$EV/server-after.txt"
printf 'leaked venule clients: '; pgrep -fl "client/client" | grep -v pgrep | wc -l | tr -d ' '
printf 'captured frames: '; find "$EV/frames" -name 'frame-*.txt' | wc -l | tr -d ' '
bash "$EV/checks.sh" "$EV"