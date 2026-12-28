#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/copy-motion/proof.sh — P6i ITEM 4a (copy-mode word-wise motion).
#
# The gap (audit): herdr's copy mode binds w/b/e/W/B/E/{/} for word- and
# paragraph-wise motion (src/client/shell/copy_mode.rs:233-256 ->
# PaneCopyMotion::{NextWordStart,PrevWordStart,NextWordEnd,...}). venule had
# none of those bindings — only h/j/k/l arrows, g/G, ^ and $ .
#
# P6i item 4a reproduces herdr's atom-class semantics CLIENT-SIDE: venule's
# copy mode operates over the codepoint-indexed scrollback snapshot
# (render.copy_lines), so render.blood gains word_class/copy_word_motion/
# copy_paragraph_motion mirroring herdr's COPY_MODE_WORD_SEPARATORS
# (src/pane/terminal.rs:97) and the main.blood copy router binds
# w/b/e/W/B/E/{/} to them.
#
# This proof runs the real client in copy mode against the live server, moves
# to the top (g), then presses w 30 times, and verifies the cursor crosses
# line boundaries (the [COPY] rN/ status row leaves row 1 for a mid-scrollback
# row). The unit tests (render.blood: copy_word_motion w/b/e + paragraph +
# big-word) prove the atom-class logic; this proves the live bindings move it.
#
# BASH glue (NOT Python — Lucas's directive). The PTY proof runs under the
# Blood harness (harness/pty_harness + harness/render_capture). venule copy
# mode is READ-ONLY against the server (it scrolls a snapshot of the focused
# pane); it creates no scratch tab. The live config is never modified.
#
# Usage: bash evidence/p6i/copy-motion/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/copy-motion"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=34
COLS=100
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P6i ITEM 4a COPY-MODE WORD-WISE MOTION PROOF ==="
log "repo: $REPO"

# --- 1. pre-run inventory ----------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list      > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-before.json" 2>/dev/null
FOCUS_BEFORE=$(cat "$EV/pane-layout-before.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
SERVER_BEFORE=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched server' | grep -v grep | head -1)
SRV_PID_BEFORE=$(printf '%s' "$SERVER_BEFORE" | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE server_pid=$SRV_PID_BEFORE"
chk "$([ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "baseline pane count 8"

# --- 2. the PTY run (copy mode + w motion, read-only) ------------------------
log ""
log "--- PTY run (venule copy mode under the Blood harness) ---"
# prefix(ctrl+b) -> [ (copy mode) -> g (top) -> w x30 (word-wise fwd) ->
# q (exit copy) -> prefix+d (detach). Keys are staged AFTER the ~3s alt-screen
# switch so they land in the running client.
W30=$(printf 'w%.0s' $(seq 1 30))
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 11 \
  --log "$LOG" --raw "$RAW" \
  --at 4.0:key:$'\x02' --at 4.3:key:'[' --at 4.6:key:'g' --at 5.0:key:"$W30" \
  --at 8.0:key:'q' --at 8.6:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"

# --- 3. frame replay (Blood harness) -----------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 4. frame content checks --------------------------------------------------
log ""
log "--- frame content checks ---"
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
# Copy mode is active (the [COPY] status + the venule COPY border).
if printf '%s' "$STRIPPED" | grep -qa '\[COPY\]'; then chk 1 "copy mode active ([COPY] status rendered)"; else chk 0 "copy mode active ([COPY] status rendered)"; fi
if printf '%s' "$STRIPPED" | grep -qa 'venule · COPY'; then chk 1 "copy-mode frame border rendered (venule · COPY)"; else chk 0 "copy-mode frame border rendered (venule · COPY)"; fi
# The cursor row gutter marker (render.blood: the │▸ on the cursor row).
if printf '%s' "$STRIPPED" | grep -qa '│▸'; then chk 1 "cursor-row gutter marker rendered (│▸)"; else chk 0 "cursor-row gutter marker rendered (│▸)"; fi
# Extract every [COPY] rN/ row value seen across frames.
COPY_ROWS=$(printf '%s' "$STRIPPED" | grep -oaE '\[COPY\] r[0-9]+/[0-9]+' | sed -E 's/.*r([0-9]+)\/.*/\1/' | sort -un)
log "  distinct [COPY] cursor rows seen: $(printf '%s' "$COPY_ROWS" | tr '\n' ' ')"
# g moved the cursor to the TOP (row 1).
if printf '%s' "$COPY_ROWS" | grep -qa '^1$'; then chk 1 "g moved the cursor to the top row ([COPY] r1/)"; else chk 0 "g moved the cursor to the top row ([COPY] r1/)"; fi
# w moved the cursor OFF the top into a mid-scrollback row (2 <= N <= 999).
# The entry state is the bottom row (r<total>) and g is row 1, so a MID row
# can only come from the w presses — the staged g->w sequence attributes it.
MID=$(printf '%s' "$COPY_ROWS" | awk '$1>=2 && $1<=999' | head -1)
if [ -n "$MID" ]; then
  chk 1 "w crossed line boundaries — cursor reached mid-scrollback row r$MID (word-wise motion)"
else
  chk 0 "w crossed line boundaries (no mid-scrollback row after w x30)"
fi

# --- 5. restore + preservation --------------------------------------------------
log ""
log "--- restore + preservation ---"
sleep 1
herdr pane list   > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout > "$EV/pane-layout-restored.json" 2>/dev/null
FOCUS_AFTER=$(cat "$EV/pane-layout-restored.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched server' | grep -v grep | head -1)
SRV_PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
LEAKS=$(grep -c 'venule-p6i' "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER label-leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"

# --- 6. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — item 4a copy-mode word-wise motion works: g reaches the top (r1/), w x30 crosses line boundaries into the mid-scrollback (r$MID), cursor gutter + [COPY] status render; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi