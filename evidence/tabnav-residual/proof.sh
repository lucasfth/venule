#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/tabnav-residual/proof.sh — AUDIT T4/T5/T6/O4 residual proof.
#
# Read-only live herdr state checks + client-only venule PTY captures,
# modelled on evidence/sidebar-detail/proof.sh and evidence/p8/proof.sh.
# The live server is NEVER restarted; focus + zoom are preserved (the
# proof's focus moves are the experiment, restored over the API after).
#
# ctrl+b is $'\x02' (prefix). ctrl+[ (the Navigate cancel chord) is the
# kitty explicit chord $'\x1b[91;5u' — a bare 0x1B decodes as "esc"
# (herdr's is_ctrl_bracket_key, input.rs:22-24, matches Char('[')+CTRL).
#
# RUN 1 — desktop 110x30 (Lucas's LIVE config — no --config override):
#   1.5s  prefix+w    -> Navigate mode (preview = focused workspace)
#   2.5s  down        -> workspace PREVIEW moves (client-side; herdr
#                        move_navigate_workspace, workspace_navigation.rs:
#                        104-163, pushes no focus)
#   4.0s  esc         -> navigate cancelled (focus never moved)
#   5.0s  prefix+w    -> Navigate again
#   6.0s  down        -> preview moves
#   7.0s  ctrl+[      -> navigate cancelled via ctrl+[ (input.rs:930-932)
#   8.0s  prefix+w    -> Navigate again
#   9.0s  down        -> preview moves
#  10.0s  enter       -> ACCEPT: workspace.focus(previewed) (accept_
#                        navigate_workspace, workspace_navigation.rs:166-196)
#  11.5s  prefix+w    -> Navigate (preview = the newly focused workspace)
#  12.5s  1           -> digit switch workspace 1 live + exit (input.rs:810-828)
#  14.0s  prefix+?    -> HELP overlay (T6 diagnostics: unbound/disabled fields)
#  16.0s  esc         -> help closed
#  17.0s  prefix+c    -> NEW TAB (T4: focus:true, auto-label, selection sync)
#  19.5s  prefix+d    -> quit
# Post-run: layout-mid captures the T4 server-side focus (the new root pane);
# the scratch tab closes; the pre-run focus is restored; preservation verified.
#
# RUN 2 — mobile 60x30 (cols <= the 64 threshold -> mobile layout):
#   1.0s  prefix+w    -> mobile switcher (O4: shares the Navigate state)
#   2.0s  j           -> selection moves
#   3.0s  esc         -> switcher closed (cancel clears the shared state)
#   4.0s  prefix+w    -> switcher again
#   5.0s  enter       -> commit via the shared workspace focus handler
#   6.5s  prefix+d    -> quit
#
# Usage: bash evidence/tabnav-residual/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/tabnav-residual"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
SOCK="$HOME/.config/herdr/herdr.sock"
ROWS=30
COLS=110
M_COLS=60
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
M_LOG="$EV/mobile-session.log"
M_RAW="$EV/mobile-session.raw"
M_FRAMES="$EV/mobile-frames"
LOGF="$EV/proof-log.txt"

mkdir -p "$FRAMES" "$M_FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt" "$M_LOG" "$M_RAW" "$EV/mobile-stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt "$M_FRAMES"/frame-*.txt "$M_FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() { # chk <ok:0|1> <label>
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== T4/T5/T6/O4 RESIDUAL PROOF ==="
log "repo: $REPO"
log "host grid: run1 ${COLS}x${ROWS} · run2 ${M_COLS}x${ROWS} · live config (no override)"

# --- 1. pre-run inventory ----------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list      > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-before.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-before.json" 2>/dev/null
FOCUS_BEFORE=$(grep -o '"focused_pane_id":"[^"]*"' "$EV/pane-layout-before.json" | head -1 | sed 's/.*:"//; s/"$//')
FOC_WS_LABEL=$(cat "$EV/workspace-list-before.json" | tr '{' '\n' | grep '"focused":true' | grep -o '"label":"[^"]*"' | head -1 | sed 's/"label":"//; s/"$//')
OTH_WS_LABEL=$(cat "$EV/workspace-list-before.json" | tr '{' '\n' | grep -o '"label":"[^"]*"' | sed 's/"label":"//; s/"$//' | sort -u | grep -v -x "$FOC_WS_LABEL" | head -1)
ZOOM_BEFORE=$(grep -o '"pane_id":"[^"]*","rect":{[^}]*},"zoomed":true\|"zoomed":true' "$EV/pane-layout-before.json" | grep -c 'zoomed' || true)
ZOOMED_BEFORE=$(grep -o '"tab_id":"[^"]*","workspace_id":"[^"]*","zoomed":true' "$EV/pane-layout-before.json" | grep -o '"tab_id":"[^"]*"' | sort -u)
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
WSS_BEFORE=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-before.json" | sort -u)
NWS_BEFORE=$(printf '%s\n' "$WSS_BEFORE" | grep -c '.')
SERVER_BEFORE=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_BEFORE=$(printf '%s' "$SERVER_BEFORE" | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE workspaces=$NWS_BEFORE zoomed_panes=$(printf '%s' "$ZOOMED_BEFORE" | tr '\n' ' ') server_pid=$SRV_PID_BEFORE"
chk "$([ -n "$FOCUS_BEFORE" ] && echo 1 || echo 0)" "baseline focus captured ($FOCUS_BEFORE)"

# --- 2. RUN 1: the desktop PTY proof ------------------------------------------
log ""
log "--- RUN 1: desktop PTY proof (harness/pty_harness) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 24 \
  --log "$LOG" --raw "$RAW" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.5:key:$'\x02w' \
  --at 2.5:key:$'\x1b[B' \
  --at 4.0:key:$'\x1b' \
  --at 5.0:key:$'\x02w' \
  --at 6.0:key:$'\x1b[B' \
  --at 7.0:key:$'\x1b[91;5u' \
  --at 8.0:key:$'\x02w' \
  --at 9.0:key:$'\x1b[B' \
  --at 10.0:key:$'\r' \
  --at 11.5:key:$'\x02w' \
  --at 12.5:key:1 \
  --at 14.0:key:$'\x02?' \
  --at 15.0:key:/ \
  --at 15.2:key:unbound \
  --at 16.8:key:$'\r' \
  --at 18.5:key:$'\x1b' \
  --at 19.5:key:$'\x02c' \
  --at 22.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit cleanly)"

# --- 3. RUN 1 frame replay ----------------------------------------------------
log ""
log "--- RUN 1 frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 8 ] && echo 1 || echo 0)" "at least 8 distinct frames replayed ($NF)"

# --- 4. RUN 1 frame content checks --------------------------------------------
log ""
log "--- RUN 1 frame content checks ---"
fl() { grep -l "$1" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' '; }
# T5: the Navigate preview renders; the preview marker and the server-focus
# marker coexist in one frame (preview != server focus — client-side preview).
N=$(fl "navigate");                    chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "Navigate preview rendered ($N frames)"
# T5: after "down" the preview marker sits on the NON-focused workspace
# while the status bar still shows the server-focus pane (preview moves are
# client-side; herdr move_navigate_workspace pushes no focus).
PREVIEW_WS=$(grep -lF "▸ ${OTH_WS_LABEL}" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' ')
chk "$([ "$PREVIEW_WS" -ge 1 ] && echo 1 || echo 0)" "workspace preview moved to the non-focused ws (${OTH_WS_LABEL}) ($PREVIEW_WS frames)"
PREVIEW_FOCUS=$(comm -12 <(grep -l "▸" "$FRAMES"/frame-*.txt 2>/dev/null | xargs -n1 basename 2>/dev/null | sort) <(grep -lF "$FOCUS_BEFORE" "$FRAMES"/frame-*.txt 2>/dev/null | xargs -n1 basename 2>/dev/null | sort) | wc -l | tr -d ' ')
chk "$([ "$PREVIEW_FOCUS" -ge 1 ] && echo 1 || echo 0)" "preview marker coexists with the server-focus pane ($PREVIEW_FOCUS frames)"
# T5: both cancel paths noted (esc AND ctrl+[).
# The replay snapshots FULL redraws only; the cancel notes live in the raw
# stream (the cell-diff blitter writes them as partial updates).
NC=$(grep -c "navigate cancelled" "$RAW" 2>/dev/null || true)
chk "$([ "$NC" -ge 2 ] && echo 1 || echo 0)" "navigate cancelled x2 — esc + ctrl+[ ($NC raw hits)"
# T5: Enter accepts (workspace.focus) and the digit switches live.
N=$(fl "focused workspace");           chk "$([ "$N" -ge 2 ] && echo 1 || echo 0)" "workspace focus committed — enter + digit ($N frames)"
# T6: the help overlay carries the binding diagnostics.
# The help filter "unbound" surfaces the diagnostics section; the cell-diff
# blitter fragments writes mid-phrase, so the raw checks are
# fragment-tolerant (the raw stream carries every rendered byte).
N=$(fl "unbound");                     chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "T6 diagnostics rendered in the help overlay ($N frames)"
NR=$(grep -c "lear_pane — unbound" "$RAW" 2>/dev/null || true)
chk "$([ "$NR" -ge 1 ] && echo 1 || echo 0)" "clear_pane unbound diagnostic (raw: $NR hits)"
NR2=$(grep -c "rkspace — unbound" "$RAW" 2>/dev/null || true)
chk "$([ "$NR2" -ge 1 ] && echo 1 || echo 0)" "workspace-field unbound diagnostic (raw: $NR2 hits)"
# T4: the new tab is created focused.
N=$(fl "created tab");                 chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "T4 new-tab note rendered ($N frames)"
NEW_TAB=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | grep -o 'created tab [^ ]*' | head -1 | sed 's/created tab //')
log "  new tab id: ${NEW_TAB:-<none>}"
chk "$([ -n "$NEW_TAB" ] && echo 1 || echo 0)" "new tab id parsed from the frames"

# --- 5. T4 server-side focus proof + cleanup -----------------------------------
log ""
log "--- T4 server-side focus (layout-mid) + cleanup ---"
herdr pane layout    > "$EV/pane-layout-mid.json" 2>/dev/null
herdr pane list      > "$EV/pane-list-mid.json"   2>/dev/null
FOCUS_MID=$(grep -o '"focused_pane_id":"[^"]*"' "$EV/pane-layout-mid.json" | head -1 | sed 's/.*:"//; s/"$//')
log "  focused pane after the run (before restore): $FOCUS_MID"
# The new root pane belongs to the new tab, and it holds the server focus.
NEW_PANE_TAB=$(grep -o "\"pane_id\":\"$FOCUS_MID\".\{0,250\}" "$EV/pane-list-mid.json" | grep -o '"tab_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
chk "$([ "$NEW_PANE_TAB" = "$NEW_TAB" ] && echo 1 || echo 0)" "T4: server focus is the new tab's root pane ($FOCUS_MID in $NEW_PANE_TAB)"
# The new tab's label was auto-assigned (herdr label:None — the server names
# it; venule omits the label field).
NEW_TAB_LABEL=$(grep -o "\"tab_id\":\"$NEW_TAB\"[^}]*" "$EV/pane-list-mid.json" | head -1 | grep -o '"label":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
[ -z "$NEW_TAB_LABEL" ] && NEW_TAB_LABEL=$(herdr tab list 2>/dev/null | tr '{' '\n' | grep "\"tab_id\":\"$NEW_TAB\"" | grep -o '"label":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
log "  new tab auto-label: '${NEW_TAB_LABEL}'"
chk "$([ -n "$NEW_TAB_LABEL" ] && echo 1 || echo 0)" "T4: the omitted label auto-named (server-side)"
# Close the scratch tab, restore the pre-run focus.
herdr tab close "$NEW_TAB" > /dev/null 2>&1
sleep 1
printf '{"id":"tnr-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null

# --- 6. RUN 2: the mobile switcher (O4) ----------------------------------------
log ""
log "--- RUN 2: mobile switcher PTY proof (O4) ---"
"$HARNESS" --rows "$ROWS" --cols "$M_COLS" --timeout 9 \
  --log "$M_LOG" --raw "$M_RAW" \
  --at 0.3:resize:${M_COLS}x${ROWS} \
  --at 1.0:key:$'\x02w' \
  --at 2.0:key:j \
  --at 3.0:key:$'\x1b' \
  --at 4.0:key:$'\x02w' \
  --at 5.0:key:$'\r' \
  --at 6.5:key:$'\x02d' \
  -- "$CLIENT" > "$EV/mobile-stdout.txt" 2>&1
MHRC=$?
log "  harness exit=$MHRC"
chk "$([ $MHRC = 0 ] && echo 1 || echo 0)" "mobile harness exited 0"
"$RENDER" --raw "$M_RAW" --rows "$ROWS" --cols "$M_COLS" --out "$M_FRAMES" --prefix frame --colors=1 > "$EV/mobile-frames.log" 2>&1
MNF=$(ls "$M_FRAMES" 2>/dev/null | grep -c '^frame-')
log "  mobile frames captured: $MNF"
chk "$([ "$MNF" -ge 4 ] && echo 1 || echo 0)" "at least 4 mobile frames replayed ($MNF)"
mfl() { grep -l "$1" "$M_FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' '; }
N=$(mfl " switch");                    chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "O4 switcher frame rendered ($N frames)"
N=$(mfl "focused workspace");          chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "O4 switcher commit via the shared focus handler ($N frames)"

# --- 7. post-run inventory + preservation --------------------------------------
log ""
log "--- post-run inventory + preservation ---"
herdr pane list      > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-after.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-after.json" 2>/dev/null
FOCUS_AFTER=$(grep -o '"focused_pane_id":"[^"]*"' "$EV/pane-layout-after.json" | head -1 | sed 's/.*:"//; s/"$//')
ZOOMED_AFTER=$(grep -o '"tab_id":"[^"]*","workspace_id":"[^"]*","zoomed":true' "$EV/pane-layout-after.json" | grep -o '"tab_id":"[^"]*"' | sort -u)
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
WSS_AFTER=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-after.json" | sort -u)
NWS_AFTER=$(printf '%s\n' "$WSS_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,etime,command | grep 'libexec/herdr-patched' | grep -v grep | head -1)
SRV_PID_AFTER=$(printf '%s' "$SERVER_AFTER" | awk '{print $1}')
log "  panes=$N_AFTER focus=$FOCUS_AFTER workspaces=$NWS_AFTER zoomed_panes=$(printf '%s' "$ZOOMED_AFTER" | tr '\n' ' ') server_pid=$SRV_PID_AFTER"
# Identity-based (no-loss): the live server is SHARED — sibling workers
# add/close scratch panes concurrently, so an exact set equality would be
# racy; every PRE-RUN pane must survive instead (the run's own scratch tab
# is closed above; p8's extras-close is deliberately not repeated — the
# no-loss check is the preservation rule that matters).
LOST=0
for p in $PANES_BEFORE; do
  pid=$(printf '%s' "$p" | sed 's/"pane_id":"//; s/"$//')
  printf '%s\n' "$PANES_AFTER" | grep -q -x "$p" || LOST=$((LOST + 1))
done
chk "$([ "$LOST" = "0" ] && echo 1 || echo 0)" "every pre-run pane survived ($LOST lost of $N_BEFORE)"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$ZOOMED_BEFORE" = "$ZOOMED_AFTER" ] && echo 1 || echo 0)" "zoom preserved"
chk "$([ "$WSS_BEFORE" = "$WSS_AFTER" ] && echo 1 || echo 0)" "workspace set preserved ($NWS_BEFORE=$NWS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"

# --- 8. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — T4 create-and-focus, T5 client-side preview + enter commit + ctrl+[ cancel, T6 diagnostics, O4 switcher state sharing proven; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi