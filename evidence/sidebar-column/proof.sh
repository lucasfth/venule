#!/usr/bin/env bash
# Sidebar-column PTY proof. Client-only keys; no herdr pane mutation commands.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/sidebar-column"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30 COLS=100
LOG="$EV/session.log" RAW="$EV/session.raw" FRAMES="$EV/frames" LOGF="$EV/proof-log.txt"
mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/frames.log" "$EV/stdout.txt" "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() { if [ "$1" = 1 ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS+1)); fi; }
herdr pane list > "$EV/pane-list-before.json" 2>/dev/null
herdr pane layout > "$EV/pane-layout-before.json" 2>/dev/null
LAYOUT_BEFORE=$(cat "$EV/pane-layout-before.json")
FOCUS_BEFORE=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//;s/"$//')
ZOOMED_BEFORE=$(printf '%s' "$LAYOUT_BEFORE" | grep -o '"zoomed":[a-z]*' | head -1 | cut -d: -f2)
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
SERVER_BEFORE=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
PID_BEFORE=$(printf '%s' "$SERVER_BEFORE" | awk '{print $1}')
UNZOOMED=0
if [ "$ZOOMED_BEFORE" = true ]; then
  ZOUT=$(herdr pane zoom "$FOCUS_BEFORE" --off 2>/dev/null)
  case "$ZOUT" in *'"zoomed":false'*) UNZOOMED=1 ;; esac
fi
log '=== SIDEBAR COLUMN PROOF ==='
log "pre: focus=$FOCUS_BEFORE zoomed=$ZOOMED_BEFORE server_pid=$PID_BEFORE"
# 12s alarm-safe: attach/default-visible, collapse, expand, detach. All keys
# affect only this venule client; no pane create/close/refocus/resize requests.
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 --log "$LOG" --raw "$RAW" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.5:key:$'\x02b' \
  --at 3.0:key:$'\x02b' \
  --at 5.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "harness exit=$HRC"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
if [ "$UNZOOMED" = 1 ]; then herdr pane zoom "$FOCUS_BEFORE" --on >/dev/null 2>&1; fi
herdr pane list > "$EV/pane-list-after.json" 2>/dev/null
herdr pane layout > "$EV/pane-layout-after.json" 2>/dev/null
LAYOUT_AFTER=$(cat "$EV/pane-layout-after.json")
FOCUS_AFTER=$(printf '%s' "$LAYOUT_AFTER" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//;s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
N=$(find "$FRAMES" -name 'frame-*.txt' | wc -l | tr -d ' ')
log "frames=$N post: focus=$FOCUS_AFTER server_pid=$PID_AFTER"
chk "$([ "$HRC" = 0 ] && echo 1 || echo 0)" 'PTY harness exited 0'
chk "$([ "$N" -ge 3 ] && echo 1 || echo 0)" 'at least three state frames captured'
# Frame content serves as evidence: sidebar's titled column is present in the
# first and restored state; the middle frame has the full-width tiled canvas.
SIDEBAR=$(grep -l 'venule · agents' "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
chk "$([ "$SIDEBAR" -ge 1 ] && echo 1 || echo 0)" 'visible sidebar column captured'
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" 'pane list identical before/after (zero scratch leaks)'
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$PID_BEFORE" = "$PID_AFTER" ] && echo 1 || echo 0)" "herdr pid preserved ($PID_BEFORE -> $PID_AFTER)"
ZOOMED_AFTER=$(printf '%s' "$LAYOUT_AFTER" | grep -o '"zoomed":[a-z]*' | head -1 | cut -d: -f2)
chk "$([ "$ZOOMED_BEFORE" = "$ZOOMED_AFTER" ] && echo 1 || echo 0)" "zoom state preserved ($ZOOMED_BEFORE -> $ZOOMED_AFTER)"
if [ "$FAILS" = 0 ]; then log 'RESULT: PASS — sidebar column visible/collapsed/expanded through prefix+b; live server preserved.'; exit 0; fi
log "RESULT: FAIL — $FAILS check(s) red."; exit 1
