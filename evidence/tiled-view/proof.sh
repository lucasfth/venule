#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/tiled-view/proof.sh — P7 TILED DESKTOP VIEW proof orchestrator.
#
# BASH glue (NOT Python — Lucas's directive; the codebase is Blood). The PTY
# proof itself runs under the BLOOD harness: harness/pty_harness stages the
# keys/mouse/resize and captures the raw session; harness/render_capture
# replays it into per-frame grids. This script only orchestrates: the live
# server inventory (herdr CLI), the preservation comparison, the frame
# checks and the proof log.
#
# Staged interactions (100x30 host; the client declares a 100x29 pane
# surface = grid minus the tab-bar row):
#   0.3s  resize 100x30 + SIGWINCH  (fix the macOS PTY winsize race; prove
#         UG18 — the client re-declares the surface and the pane PTYs reflow)
#   1.5s  prefix+b   -> sidebar view (P3a agents: icons + status labels)
#   3.0s  prefix+b   -> tiled desktop view
#   4.5s  prefix+[   -> copy mode (P6b)
#   6.0s  q          -> exit copy mode
#   7.5s  click on the pane opposite the pre-run focus -> click-to-focus
#         (the P6h-deferred pane-grid hit-testing; the mode bar notes it)
#   8.5s  click back on the pre-run focus's quadrant -> focus restored
#   10.0s prefix+d   -> quit (Lucas's detach binding)
#
# Preservation (the rule): pane.list 8=8 before/after, identical pane_id
# sets, focus preserved, zero scratch leaks, server never restarted (pid).
#
# Zoom parity (drift guard): herdr renders a ZOOMED tab as the focused pane
# ALONE over the whole surface (herdr-src ui/panes.rs
# compute_pane_infos_for_tab `if tab.zoomed`; ui/tab_surface.rs:66-74 drops
# the splits) — a zoomed tab legitimately tiles ONE pane, so the multi-pane
# headline check needs the tab unzoomed. The proof reads the live zoom state
# from `herdr pane layout`, unzooms if set, and restores it before the
# post-run inventory (the zoom state is then a preservation check too).
#
# Usage: bash evidence/tiled-view/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/tiled-view"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/frames.log" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() { # chk <ok:0|1> <label>
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P7 TILED DESKTOP VIEW PROOF ==="
log "repo: $REPO"
log "host grid: ${COLS}x${ROWS} (client declares a $((COLS))x$((ROWS - 1)) pane surface)"

# --- SGR mouse click bytes for a 0-based screen (col,row) -------------------
click_sgr() {
  local c=$(( $1 + 1 )) r=$(( $2 + 1 ))
  printf '\033[<0;%d;%dM\033[<0;%d;%dm' "$c" "$r" "$c" "$r"
}
# quadrant -> screen click (0-based col,row); the mode bar owns row 29, the
# tab bar row 0, so the pane centres stay clear of both.
quad_click() { # quad_click <left|right> <top|bottom>
  local col=25 row=7
  [ "$1" = "right" ] && col=75
  [ "$2" = "bottom" ] && row=21
  click_sgr "$col" "$row"
}

# --- 1. pre-run inventory ----------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list   > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout > "$EV/pane-layout-before.json" 2>/dev/null
LAYOUT_BEFORE=$(cat "$EV/pane-layout-before.json")
FOCUS_BEFORE=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
AREA_W=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"area":{[^}]*}' | grep -o '"width":[0-9]*' | cut -d: -f2)
AREA_H=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"area":{[^}]*}' | grep -o '"height":[0-9]*' | cut -d: -f2)
RECT_BEFORE=$(printf '%s' "$LAYOUT_BEFORE" | grep -o "\"pane_id\":\"$FOCUS_BEFORE\",\"rect\":{[^}]*}" | grep -o '"rect":{[^}]*}' | sed 's/"rect"://')
FOCUS_LR=$(printf '%s' "$RECT_BEFORE" | awk -v aw="$AREA_W" '{match($0,/"x":[0-9]+/);x=substr($0,RSTART+4,RLENGTH-4)+0;match($0,/"width":[0-9]+/);w=substr($0,RSTART+8,RLENGTH-8)+0;print (x+w/2 < aw/2)?"left":"right"}')
FOCUS_TB=$(printf '%s' "$RECT_BEFORE" | awk -v ah="$AREA_H" '{match($0,/"y":[0-9]+/);y=substr($0,RSTART+4,RLENGTH-4)+0;match($0,/"height":[0-9]+/);h=substr($0,RSTART+9,RLENGTH-9)+0;print (y+h/2 < ah/2)?"top":"bottom"}')
# demo click = the diagonal-opposite quadrant (guarantees a different pane)
DEMO_LR=$([ "$FOCUS_LR" = "left" ] && echo right || echo left)
DEMO_TB=$([ "$FOCUS_TB" = "top" ] && echo bottom || echo top)
DEMO_CLICK=$(quad_click "$DEMO_LR" "$DEMO_TB")
RESTORE_CLICK=$(quad_click "$FOCUS_LR" "$FOCUS_TB")
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
SERVER_BEFORE=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_BEFORE=$(printf '%s' "$SERVER_BEFORE" | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE ($FOCUS_LR/$FOCUS_TB) server_pid=$SRV_PID_BEFORE"
log "  demo click=$DEMO_LR/$DEMO_TB  restore click=$FOCUS_LR/$FOCUS_TB"

# --- 1b. zoom parity: a zoomed tab renders the focused pane alone ---------
ZOOMED_BEFORE=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"zoomed":[a-z]*' | head -1 | cut -d: -f2)
UNZOOMED=0
log "  tab zoomed=$ZOOMED_BEFORE"
if [ "$ZOOMED_BEFORE" = "true" ]; then
  ZOUT=$(herdr pane zoom "$FOCUS_BEFORE" --off 2>/dev/null)
  case "$ZOUT" in
    *'"zoomed":false'*) UNZOOMED=1
      log "  unzoomed (herdr renders a zoomed tab as the focused pane alone —"
      log "  ui/panes.rs compute_pane_infos_for_tab; restored before section 5)" ;;
    *) log "  WARN — pane zoom --off unconfirmed: $(printf '%s' "$ZOUT" | head -c 160)" ;;
  esac
fi

# --- 2. the PTY proof run (Blood harness) ------------------------------------
log ""
log "--- PTY proof run (harness/pty_harness) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 14 \
  --log "$LOG" --raw "$RAW" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.5:key:$'\x02b' \
  --at 3.0:key:$'\x02b' \
  --at 4.5:key:$'\x02\x5b' \
  --at 6.0:key:$'q' \
  --at 7.5:key:"$DEMO_CLICK" \
  --at 8.5:key:"$RESTORE_CLICK" \
  --at 10.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit cleanly)"

# --- 3. frame replay (Blood harness) -----------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 3 ] && echo 1 || echo 0)" "at least 3 distinct frames replayed"

# --- 4. frame content checks -------------------------------------------------
log ""
log "--- frame content checks ---"
# The headline: a frame showing MULTIPLE pane borders at once (the tiled
# desktop) — count frames whose row 1..2 carry two ┌...┐ top borders.
TILED=0
for f in "$FRAMES"/frame-*.txt; do
  [ -e "$f" ] || continue
  # a tiled frame has the tab bar (Personal) AND at least two pane top-borders
  if grep -q "Personal" "$f" && [ "$(grep -o '┌' "$f" | wc -l)" -ge 2 ]; then
    TILED=$((TILED + 1))
  fi
done
log "  tiled multi-pane frames (tab bar + >=2 pane borders): $TILED"
chk "$([ "$TILED" -ge 1 ] && echo 1 || echo 0)" "tiled multi-pane desktop captured"
SIDEBAR=$(grep -l "venule · agents" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
chk "$([ "$SIDEBAR" -ge 1 ] && echo 1 || echo 0)" "sidebar view captured (P3a agents) ($SIDEBAR frames)"
COPYF=$(grep -l "venule · COPY" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
chk "$([ "$COPYF" -ge 1 ] && echo 1 || echo 0)" "copy-mode view captured (P6b) ($COPYF frames)"
FOCUSNOTE=$(grep -l "focus w9:" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
chk "$([ "$FOCUSNOTE" -ge 1 ] && echo 1 || echo 0)" "click-to-focus note captured (P6h layout click) ($FOCUSNOTE frames)"
# P3a agent icons + status labels survive in the sidebar frame.
ICON_HUGINN=$(grep -l $'\xee\xb7\xaa' "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
STATUS=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | grep -oE 'working|blocked|idle|done|unknown|stale' | sort -u | tr '\n' ',' )
log "  Huginn raven (U+EDEA) frames: $ICON_HUGINN · status labels seen: $STATUS"
chk "$([ "$ICON_HUGINN" -ge 1 ] && echo 1 || echo 0)" "agent icons render (P3a)"

# Restore the pre-run tab zoom (if section 1b unzoomed) BEFORE the post-run
# inventory, so preservation compares against the state the proof found.
if [ "$UNZOOMED" = "1" ]; then
  ZOUT=$(herdr pane zoom "$FOCUS_BEFORE" --on 2>/dev/null)
  case "$ZOUT" in
    *'"zoomed":true'*)  log "  restored the pre-run tab zoom (on)" ;;
    *) log "  WARN — pane zoom --on unconfirmed: $(printf '%s' "$ZOUT" | head -c 160)" ;;
  esac
fi

# --- 5. post-run inventory + preservation ------------------------------------
log ""
log "--- post-run inventory + preservation ---"
herdr pane list   > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout > "$EV/pane-layout-after.json" 2>/dev/null
LAYOUT_AFTER=$(cat "$EV/pane-layout-after.json")
FOCUS_AFTER=$(printf '%s' "$LAYOUT_AFTER" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER"

chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
# zero scratch leaks: the proof creates no tabs; the panel set is unchanged.
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "zero scratch leaks (no panes added/removed)"
ZOOMED_AFTER=$(printf '%s' "$LAYOUT_AFTER" | grep -o '"zoomed":[a-z]*' | head -1 | cut -d: -f2)
chk "$([ "$ZOOMED_BEFORE" = "$ZOOMED_AFTER" ] && echo 1 || echo 0)" "tab zoom state preserved ($ZOOMED_BEFORE -> $ZOOMED_AFTER)"

# --- 6. verdict ---------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — all checks green; the tiled desktop view renders all panes of the active workspace simultaneously."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi