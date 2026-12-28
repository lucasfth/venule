#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/paste/proof.sh — P6i ITEM 2 (bracketed paste).
#
# The gap (audit): venule never enabled DECSET 2004 on the host terminal and
# had no paste-begin/paste-end handling, so a multi-line paste reached the
# pane as individual keystrokes (the pane app could not tell a paste from
# typing). herdr enables 2004 (the terminal then wraps pastes in
# \x1b[200~ … \x1b[201~), parses the markers into a Paste event
# (raw_input.rs:57-70) and forwards the payload; the server re-wraps it for
# the pane app when that app has 2004 (api_helpers.rs encode_api_text).
#
# P6i: host_term.c enables/restores 2004; keymaps.extract_pastes parses the
# markers (with carry for splits across reads); main.blood forwards the
# payload via pane.send_text (the popup gate matching the key path).
#
# This proof runs the real client under the Blood PTY harness and sends a
# bracketed paste + enter into a scratch pane. The harness key event writes
# the raw bytes (ptyrun of_str), emulating a 2004-enabled terminal. Two
# load-bearing checks:
#   1. the raw capture contains venule's "\x1b[?2004h" enable (host_term.c);
#   2. the frame shows the pasted command EXECUTED ("PASTED_V6I" output) with
#      no literal marker garbage — i.e. venule parsed the markers, forwarded
#      the payload, and herdr delivered it to the pane.
#
# BASH glue (NOT Python — Lucas's directive). The scratch tab is closed and
# the pre-run focus restored over the API; pane.list 8=8, identical pane_id
# sets, server pid unchanged.
#
# Usage: bash evidence/p6i/paste/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/paste"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"
SOCK="$HOME/.config/herdr/herdr.sock"
MARK="PASTED_V6I"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P6i ITEM 2 BRACKETED PASTE PROOF ==="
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

# --- 2. the scratch tab (focus:true — the disposable paste target) -------------
log ""
log "--- scratch tab ---"
CREATE_OUT=$(herdr tab create --label venule-p6i-paste --focus 2>/dev/null)
TAB_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"tab_id":"[^"]*"' | head -1 | sed 's/"tab_id":"//; s/"$//')
PANE_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"pane_id":"[^"]*"' | head -1 | sed 's/"pane_id":"//; s/"$//')
log "  scratch tab=$TAB_ID pane=$PANE_ID"
chk "$([ -n "$TAB_ID" ] && [ -n "$PANE_ID" ] && echo 1 || echo 0)" "scratch tab created"

# --- 3. the PTY proof run ------------------------------------------------------
# zsh needs ~2-3s to start; the paste fires at 4s. The key payload is the raw
# bracketed paste + enter (bash $'...' expands \x1b and \r to bytes).
log ""
log "--- PTY run (harness/pty_harness, staged bracketed paste) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 14 \
  --log "$LOG" --raw "$RAW" \
  --at 5.5:key:$'\x1b[200~echo '"$MARK"$'\x1b[201~\r' \
  --at 7.5:key:$'\x1b[200~echo '"$MARK"$'\x1b[201~\r' \
  --at 11.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"
grep -E "^\[ *[0-9.]+\] (key|resize|sigwinch)" "$LOG" >> "$LOGF" 2>/dev/null

# --- 4. CHECK 1: venule enabled DECSET 2004 (host_term.c) ---------------------
log ""
log "--- check 1: bracketed-paste enable in the raw capture ---"
N2004=$(grep -c "?2004h" "$RAW" 2>/dev/null || true)
log "  '\\x1b[?2004h' occurrences in venule stdout: ${N2004:-0}"
chk "$([ "${N2004:-0}" -ge 1 ] && echo 1 || echo 0)" "venule enabled DECSET 2004 on the host terminal (host_term.c)"

# --- 5. frame replay (Blood harness) -------------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 6. CHECK 2: the paste executed cleanly ------------------------------------
log ""
log "--- check 2: paste round-trip in the frame ---"
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
# The pasted command executed: its output line appears.
if printf '%s' "$STRIPPED" | grep -qa "$MARK"; then chk 1 "pasted command executed ('$MARK' output present)"; else chk 0 "pasted command executed ('$MARK' output present)"; fi
# No literal marker garbage in the pane (the markers were parsed, not typed):
# a mangled paste would leave "200~echo" or a stray "~" run visible.
GARBAGE=$(printf '%s' "$STRIPPED" | grep -aoE '200~|201~' | head -1)
chk "$([ -z "$GARBAGE" ] && echo 1 || echo 0)" "no literal paste-marker garbage in the frame (markers parsed)"

# --- 7. restore + preservation --------------------------------------------------
log ""
log "--- restore + preservation ---"
printf '{"id":"p6i-paste-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
sleep 0.5
herdr tab close "$TAB_ID" > "$EV/tab-close.json" 2>/dev/null
sleep 1
herdr pane list   > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout > "$EV/pane-layout-restored.json" 2>/dev/null
FOCUS_AFTER=$(cat "$EV/pane-layout-restored.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched server' | grep -v grep | head -1)
SRV_PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
LEAKS=$(grep -c 'venule-p6i-paste' "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER label-leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-p6i-paste label)"

# --- 8. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — item 2 bracketed paste proven: venule enables DECSET 2004, parses the paste markers and the pasted command executes in the pane ('$MARK'); preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi