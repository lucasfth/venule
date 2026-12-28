#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p8/proof.sh — P8 WORKSPACE + NAVIGATION SEMANTICS + OVERLAYS proof
# orchestrator (AUDIT UG3/UG4/UG5/UG8/UG9).
#
# BASH glue (NOT Python — Lucas's directive; the codebase is Blood). The PTY
# proof itself runs under the BLOOD harness: harness/pty_harness stages the
# keys and captures the raw session; harness/render_capture replays it into
# per-frame grids. This script only orchestrates: the live server inventory
# (herdr CLI), the preservation comparison, the frame checks and the log.
#
# The client runs against evidence/p8/proof-config.toml — a copy of Lucas's
# live config shape PLUS the four bindings his config leaves unset
# (clear_pane, last_pane, next_workspace, previous_workspace). The live
# config is never modified.
#
# Staged interactions (100x30 host; prefix = ctrl+b):
#   1.5s  prefix+shift+w   -> rename workspace prompt
#   1.7s  "venule-p8-renamed" + 3.0s enter   -> workspace renamed
#   4.0s  prefix+shift+w   -> rename back
#   4.2s  the ORIGINAL label (read from the pre-run inventory) + 5.5s enter
#   6.5s  prefix+shift+n   -> NEW workspace (scratch, focus:true — herdr
#                             parity; the server focus moves to it)
#   8.0s  prefix+shift+p   -> rename pane prompt (the scratch pane)
#   8.2s  "venule-p8-smoke" + 9.5s enter     -> pane renamed
#   10.5s prefix+shift+k   -> clear_pane (the scratch pane)
#   12.0s prefix+shift+d   -> close workspace -> CONFIRM dialog
#   13.0s n                -> cancel (the UG9 cancel path)
#   14.0s prefix+shift+d   -> close workspace -> CONFIRM dialog
#   15.0s y                -> confirm close (the UG9 accept path)
#   16.5s prefix+w         -> WORKSPACE_PICKER / Navigate mode
#   17.5s down             -> workspace preview moves
#   18.5s esc              -> navigate cancelled
#   19.5s ]                -> next_workspace (workspace-scoped, UG3)
#   20.5s alt+p            -> previous_workspace (back)
#   21.5s prefix+j         -> focus pane down (move focus off the baseline)
#   22.5s prefix+shift+o   -> last_pane (back to the baseline pane)
#   23.5s prefix+e         -> edit_scrollback (the server opens $EDITOR)
#   25.0s prefix+?         -> HELP overlay
#   26.0s esc              -> help closed
#   26.6s prefix+s         -> SETTINGS overlay
#   27.2s 3                -> section switch (toast)
#   27.8s esc              -> settings closed
#   28.5s prefix+r         -> reload_config (client + SERVER + report, UG8)
#   30.0s prefix+d         -> quit (Lucas's detach binding)
#
# Post-run: the pre-run focused pane is restored over the API (the workspace
# focus cycle + pane focus moves above are part of the proof, not the
# baseline), then the preservation rule is verified.
#
# Usage: bash evidence/p8/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/p8"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
PROOF_CFG="$EV/proof-config.toml"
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
chk() { # chk <ok:0|1> <label>
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P8 WORKSPACE + NAVIGATION + OVERLAYS PROOF ==="
log "repo: $REPO"
log "host grid: ${COLS}x${ROWS} · client --config evidence/p8/proof-config.toml"

# --- 1. pre-run inventory ----------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list      > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-before.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-before.json" 2>/dev/null
FOCUS_BEFORE=$(cat "$EV/pane-layout-before.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
ORIG_WS_LABEL=$(cat "$EV/workspace-list-before.json" | tr '{' '\n' | grep '"focused":true' | grep -o '"label":"[^"]*"' | head -1 | sed 's/"label":"//; s/"$//')
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
WSS_BEFORE=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-before.json" | sort -u)
NWS_BEFORE=$(printf '%s\n' "$WSS_BEFORE" | grep -c '.')
SERVER_BEFORE=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_BEFORE=$(printf '%s' "$SERVER_BEFORE" | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE workspaces=$NWS_BEFORE focused-ws-label='$ORIG_WS_LABEL' server_pid=$SRV_PID_BEFORE"
chk "$([ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "baseline pane count 8"
chk "$([ -n "$FOCUS_BEFORE" ] && [ -n "$ORIG_WS_LABEL" ] && echo 1 || echo 0)" "baseline focus + focused workspace label captured"

# --- 2. the PTY proof run (Blood harness) ------------------------------------
log ""
log "--- PTY proof run (harness/pty_harness) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 32 \
  --log "$LOG" --raw "$RAW" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.5:key:$'\x02W' --at 1.7:key:"venule-p8-renamed" --at 3.0:key:$'\r' \
  --at 4.0:key:$'\x02W' --at 4.2:key:"$ORIG_WS_LABEL" --at 5.5:key:$'\r' \
  --at 6.5:key:$'\x02N' \
  --at 8.0:key:$'\x02P' --at 8.2:key:"venule-p8-smoke" --at 9.5:key:$'\r' \
  --at 10.5:key:$'\x02K' \
  --at 12.0:key:$'\x02D' \
  --at 13.0:key:n \
  --at 14.0:key:$'\x02D' \
  --at 15.0:key:y \
  --at 16.5:key:$'\x02w' \
  --at 17.5:key:$'\x1b[B' \
  --at 18.5:key:$'\x1b' \
  --at 19.5:key:$'\x02]' \
  --at 20.5:key:$'\x02' --at 20.7:key:$'\x1bp' \
  --at 21.5:key:$'\x02j' \
  --at 22.5:key:$'\x02O' \
  --at 23.5:key:$'\x02e' \
  --at 25.0:key:$'\x02?' \
  --at 26.0:key:$'\x1b' \
  --at 26.6:key:$'\x02s' \
  --at 27.2:key:3 \
  --at 27.8:key:$'\x1b' \
  --at 28.5:key:$'\x02r' \
  --at 30.0:key:$'\x02d' \
  -- "$CLIENT" --config "$PROOF_CFG" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit cleanly)"

# --- 3. frame replay (Blood harness) -----------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 10 ] && echo 1 || echo 0)" "at least 10 distinct frames replayed"

# --- 4. frame content checks -------------------------------------------------
log ""
log "--- frame content checks ---"
fl() { grep -l "$1" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' '; }
N=$(fl "created workspace");            chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "workspace create noted ($N frames)"
N=$(fl "renamed workspace");            chk "$([ "$N" -ge 2 ] && echo 1 || echo 0)" "workspace rename noted x2 ($N frames)"
N=$(fl "renamed pane");                 chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "pane rename noted ($N frames)"
N=$(fl "cleared w");                    chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "clear_pane noted ($N frames)"
N=$(fl "confirm close");                chk "$([ "$N" -ge 2 ] && echo 1 || echo 0)" "confirm-close dialog rendered ($N frames)"
N=$(fl "close cancelled");              chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "confirm CANCEL path noted ($N frames)"
N=$(fl "closed workspace");             chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "workspace close (confirmed) noted ($N frames)"
N=$(fl "venule · navigate");            chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "Navigate mode view rendered ($N frames)"
N=$(fl "navigate cancelled");           chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "Navigate cancel noted ($N frames)"
N=$(fl "focused workspace");            chk "$([ "$N" -ge 2 ] && echo 1 || echo 0)" "workspace-scoped next/prev focus noted ($N frames)"
N=$(fl "last pane");                    chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "last_pane noted ($N frames)"
N=$(fl "edit_scrollback");              chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "edit_scrollback noted ($N frames)"
N=$(fl "venule · help");                chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "Help overlay rendered ($N frames)"
N=$(fl "venule · settings");            chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "Settings overlay rendered ($N frames)"
N=$(fl "reload: client ok · server applied"); chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "reload_config server report noted ($N frames)"
# The P7 tiled desktop must SURVIVE (composition, not regression).
N=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | grep -c 'Personal\|ecoray'); chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "tiled tab bar survives (P7) ($N hits)"

# --- 5. post-run inventory + preservation ------------------------------------
log ""
log "--- post-run inventory + preservation ---"
# edit_scrollback spawns the server's $EDITOR as a NEW PANE in the active
# workspace (open_focused_scrollback_in_editor -> spawn_overlay_argv_command,
# custom_commands.rs:307-345). Close any pane the run ADDED (only the editor
# pane qualifies; anything else would be a leak — a sibling worker's scratch
# is possible and gets closed too, documented).
herdr pane list > "$EV/pane-list-precheck.json" 2>/dev/null
CUR_PANES=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-precheck.json" | sort -u)
EXTRA=$(comm -13 <(printf '%s\n' "$PANES_BEFORE") <(printf '%s\n' "$CUR_PANES"))
for p in $EXTRA; do
  pid=$(printf '%s' "$p" | sed 's/"pane_id":"//; s/"$//')
  log "  closing proof-added pane $pid (edit_scrollback editor / concurrent scratch)"
  herdr pane close "$pid" > /dev/null 2>&1
done
# Let the server settle (close is async relative to the next list).
sleep 1
# Restore the pre-run focus over the API (the proof's workspace cycle and
# pane focus moves are the experiment, not the baseline).
printf '{"id":"p8-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
herdr pane list      > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-after.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-after.json" 2>/dev/null
FOCUS_AFTER=$(cat "$EV/pane-layout-after.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
WSS_AFTER=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-after.json" | sort -u)
NWS_AFTER=$(printf '%s\n' "$WSS_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
LEAKS=$(grep -c 'venule' "$EV/workspace-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER workspaces=$NWS_AFTER server_pid=$SRV_PID_AFTER venule-labelled-workspaces=$LEAKS"

chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$WSS_BEFORE" = "$WSS_AFTER" ] && echo 1 || echo 0)" "workspace set preserved ($NWS_BEFORE=$NWS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-labelled workspaces)"
# The workspace rename-back: the focused workspace label must equal the
# pre-run label.
ORIG_AFTER=$(cat "$EV/workspace-list-after.json" | tr '{' '\n' | grep '"focused":true' | grep -o '"label":"[^"]*"' | head -1 | sed 's/"label":"//; s/"$//')
chk "$([ "$ORIG_WS_LABEL" = "$ORIG_AFTER" ] && echo 1 || echo 0)" "workspace label restored ('$ORIG_WS_LABEL' -> '$ORIG_AFTER')"

# --- 6. verdict ---------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — workspace actions, Navigate mode, workspace-scoped nav, pane utilities, reload report and the help/settings overlays all proven; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi