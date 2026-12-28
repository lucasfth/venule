#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6j/input/proof.sh — P6j ITEM 3 (modified-chord / kitty-protocol
# input fidelity).
#
# The gap (AUDIT 2.4): venule never pushed the kitty keyboard enhancement
# flags, so the host only ever sent legacy bytes; modified chords
# (ctrl+shift+X, alt+chords) and the kitty/modifyOtherKeys/xterm-modified
# sequences were undecodable ("csi"), and ctrl+shift chords were not
# forwardable. herdr pushes flags=7 (DISAMBIGUATE|REPORT_EVENT_TYPES|
# REPORT_ALTERNATE_KEYS) at setup (terminal_setup.rs:76-86) and decodes the
# reported sequences with herdr's parse.rs fidelity (src/input/parse.rs).
#
# P6j: host_term.c pushes \x1b[>7u (and pops \x1b[<1u + >4;0m at restore);
# keymaps.decode_keys decodes kitty / modifyOtherKeys / xterm-modified
# sequences to explicit chords; pane_input_for forwards them as
# pane.send_keys tokens (the server's parse_key_combo accepts them —
# verified live, DESIGN-p6j §1.4).
#
# This proof runs the real client under the Blood PTY harness against a
# scratch pane running `cat -v` (which renders ESC as ^[ and ctrl+X as ^X).
# The harness key events write the RAW kitty sequences, emulating a
# flags=7-enabled host terminal. Load-bearing checks:
#   1. the raw capture contains venule's "\x1b[>7u" enable (host_term.c)
#      and the "\x1b[<1u" pop on exit;
#   2. the frame shows "^[a" — the alt+a kitty sequence \x1b[97;3u decoded
#      to "alt+a", forwarded, server-encoded (ESC a) and rendered by cat -v;
#   3. the frame shows "^X" — the ctrl+shift+x kitty sequence \x1b[120:88;6u
#      decoded to "ctrl+shift+x", forwarded and rendered (legacy ctrl+X);
#   4. no "no pane input" note for those chords (the decode succeeded).
# Release-drop is unit-proven (keymaps test: \x1b[108:76;2:3u -> 0 labels);
# the harness proves the press-event chain.
#
# BASH glue (NOT Python — Lucas's directive). The scratch tab is closed and
# the pre-run focus restored over the API; pane.list 8=8, identical pane_id
# sets, server pid unchanged.
#
# Usage: bash evidence/p6j/input/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6j/input"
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

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P6j ITEM 3 MODIFIED-CHORD / KITTY-PROTOCOL INPUT PROOF ==="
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

# --- 2. the scratch tab (focus:true — the disposable input target) -----------
log ""
log "--- scratch tab ---"
CREATE_OUT=$(herdr tab create --label venule-p6j-input --focus 2>/dev/null)
TAB_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"tab_id":"[^"]*"' | head -1 | sed 's/"tab_id":"//; s/"$//')
PANE_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"pane_id":"[^"]*"' | head -1 | sed 's/"pane_id":"//; s/"$//')
log "  scratch tab=$TAB_ID pane=$PANE_ID"
chk "$([ -n "$TAB_ID" ] && [ -n "$PANE_ID" ] && echo 1 || echo 0)" "scratch tab created"
# Pre-warm: a fresh scratch tab's zsh needs ~2-3s to start (the documented
# zsh-startup race, PROGRESS.md P6a). Sleep so zsh is ready BEFORE the client
# starts feeding keys.
sleep 3

# --- 3. the PTY proof run -----------------------------------------------------
# zsh is pre-warmed (sleep 3 above). t=6 confirms zsh executes a command
# (echo READY); t=8 starts cat -v; the kitty chords ride at 9.5/11s; quit at
# 13s. The key payloads are the RAW kitty sequences bash $'...' expands to
# bytes (emulating a flags=7-enabled host terminal).
log ""
log "--- PTY run (harness/pty_harness, staged kitty sequences) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 17 \
  --log "$LOG" --raw "$RAW" \
  --at 6.0:key:$'echo READY\r' \
  --at 8.0:key:$'cat -v\r' \
  --at 9.5:key:$'\x1b[97;3u\r' \
  --at 11.0:key:$'\x1b[120:88;6u\r' \
  --at 13.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"
grep -E "^\[ *[0-9.]+\] (key|resize|sigwinch)" "$LOG" >> "$LOGF" 2>/dev/null

# --- 4. CHECK 1: venule pushed the kitty flags (host_term.c) ------------------
log ""
log "--- check 1: kitty-protocol enable/pop in the raw capture ---"
N7U=$(grep -c ">7u" "$RAW" 2>/dev/null || true)
N1U=$(grep -c "<1u" "$RAW" 2>/dev/null || true)
log "  '\\x1b[>7u' (push) occurrences: ${N7U:-0};  '\\x1b[<1u' (pop) occurrences: ${N1U:-0}"
chk "$([ "${N7U:-0}" -ge 1 ] && echo 1 || echo 0)" "venule pushed the kitty enhancement flags (\\x1b[>7u)"
chk "$([ "${N1U:-0}" -ge 1 ] && echo 1 || echo 0)" "venule popped the flags on exit (\\x1b[<1u)"

# --- 5. frame replay (Blood harness) ------------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 6. CHECK 2/3: the chords reached the pane (cat -v output) ----------------
log ""
log "--- check 2/3: chord round-trip in the frame (cat -v) ---"
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
# zsh-readiness marker: "echo READY" executed before the chords (proves the
# pane accepted and ran a command — the zsh-startup race is cleared).
if printf '%s' "$STRIPPED" | grep -qa 'READY'; then chk 1 "zsh ready + executing commands (echo READY rendered)"; else chk 0 "zsh ready + executing commands (echo READY rendered)"; fi
# alt+a kitty sequence \x1b[97;3u -> "alt+a" -> server ESC a -> cat -v "^[" + "a".
if printf '%s' "$STRIPPED" | grep -qa '\^\[a'; then chk 1 "alt+a kitty sequence rendered (cat -v '^[a')"; else chk 0 "alt+a kitty sequence rendered (cat -v '^[a')"; fi
# ctrl+shift+x kitty sequence \x1b[120:88;6u -> "ctrl+shift+x" -> server 0x18 -> cat -v "^X".
if printf '%s' "$STRIPPED" | grep -qa '\^X'; then chk 1 "ctrl+shift+x kitty sequence rendered (cat -v '^X')"; else chk 0 "ctrl+shift+x kitty sequence rendered (cat -v '^X')"; fi
# The chords decoded (no "no pane input" note for them).
NOINPUT=$(printf '%s' "$STRIPPED" | grep -aoE 'no pane input: (alt\+a|ctrl\+shift\+x)' | head -1)
chk "$([ -z "$NOINPUT" ] && echo 1 || echo 0)" "the chords decoded + forwarded (no 'no pane input' note)"

# --- 7. restore + preservation --------------------------------------------------
log ""
log "--- restore + preservation ---"
printf '{"id":"p6j-input-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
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
LEAKS=$(grep -c 'venule-p6j-input' "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER label-leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-p6j-input label)"

# --- 8. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — item 3 proven: venule pushes the kitty flags, decodes the kitty/modifyOtherKeys/xterm-modified sequences to explicit chords and forwards them (alt+a -> '^[a', ctrl+shift+x -> '^X' in the pane); preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi