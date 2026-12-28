#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p9/proof.sh — P9 TERMINAL INTEGRATION + PERSISTENCE proof
# orchestrator (AUDIT UG6 themes / UG7 host-cursor-title-bell / redraw model /
# UG13 chrome persistence).
#
# BASH glue (NOT Python — Lucas's directive; the codebase is Blood). The PTY
# proofs run under the BLOOD harness: harness/pty_harness stages the keys and
# captures the raw session; harness/render_capture replays it into per-frame
# grids (SGR preserved — the palette markers are grepped from the frames).
#
# The client runs against evidence/p9/proof-config-*.toml scratch configs
# (P8 proof-config shape: Lucas's live config + the four bindings his config
# leaves unset). The live config is never modified; the persist run modifies
# its OWN scratch config in place (that is the UG13 write-back proof) and the
# pre-run copy is kept for the diff.
#
# Runs (100x30 host; prefix = ctrl+b):
#   1. nord theme — the chrome renders in the nord palette (UG6 live
#      application; the tab-bar panel_bg marker is unique to nord).
#   2. idle redraw — 3s of no input: the "\x1b[H" write count quantifies the
#      pre-P9 unconditional 30Hz full-frame overwrite vs the P9 event-driven
#      repaint (redraw gating).
#   3. settings persistence — open settings, j (select catppuccin-latte),
#      space (SAVE: config.toml write-back + overlay closes), reopen, j, j
#      (tokyo-night PREVIEW — live palette switch), esc (CANCEL — palette
#      restored, file NOT written). Checks: config diff, saved note, preview
#      marker, per-theme chrome markers in frames.
#   4. host_cursor "drawn" — differential "\x1b[?25h" count vs the idle run
#      (UG7 cursor visibility).
#   5. host effects — focus w9:p47 (shell) first so typed bytes reach a
#      shell: printf '\a' (pane BEL -> TerminalBell -> \x07) + prefix+j
#      (focus change -> WindowTitle -> OSC 0). UG7.
#
# Post-run: any proof-added pane is closed, the pre-run focus is restored
# over the API, and the preservation rule is verified (8=8 panes, identical
# pane_id sets, focus preserved, workspace set preserved, zero leaks). The
# server pid is REPORTED — the preservation baseline is the pane set +
# focus, not the pid (the server was restarted once mid-session by someone
# else with the baseline intact).
#
# Usage: bash evidence/p9/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/p9"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
LOGF="$EV/proof-log.txt"
SOCK="$HOME/.config/herdr/herdr.sock"

CFG_NORD="$EV/proof-config-nord.toml"
CFG_IDLE="$EV/proof-config-idle.toml"
CFG_PERSIST="$EV/proof-config-persist.toml"
CFG_DRAWN="$EV/proof-config-drawn.toml"

FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() { # chk <ok:0|1> <label>
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}
# count_occurrences <file> <literal-pattern>
cnt() { LC_ALL=C grep -aoF "$2" "$1" 2>/dev/null | wc -l | tr -d ' '; }

rm -f "$LOGF"
rm -f "$EV/frames-nord"/frame-*.txt "$EV/frames-persist"/frame-*.txt 2>/dev/null
log "=== P9 TERMINAL INTEGRATION + PERSISTENCE PROOF ==="
log "repo: $REPO"
log "host grid: ${COLS}x${ROWS} · client builds from client/*.blood (blood build)"

# --- 1. pre-run inventory ----------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list      > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-before.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-before.json" 2>/dev/null
FOCUS_BEFORE=$(cat "$EV/pane-layout-before.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_BEFORE=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-before.json" | sort -u)
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
WSS_BEFORE=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-before.json" | sort -u)
NWS_BEFORE=$(printf '%s\n' "$WSS_BEFORE" | grep -c '.')
SRV_PID_BEFORE=$(ps -ax -o pid,command | grep 'libexec/herdr-patched' | grep -v grep | head -1 | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE workspaces=$NWS_BEFORE server_pid=$SRV_PID_BEFORE"
chk "$([ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "baseline pane count 8"
chk "$([ -n "$FOCUS_BEFORE" ] && echo 1 || echo 0)" "baseline focus captured"

ESC=$(printf '\x1b')
BEL=$(printf '\x07')
PAT_HOME=$(printf '\x1b[H')
PAT_25H=$(printf '\x1b[?25h')
PAT_25L=$(printf '\x1b[?25l')
PAT_1004=$(printf '\x1b[?1004h')
PAT_OSC=$(printf '\x1b]0;')

# --- 2. run 1: nord theme (UG6 live application) ------------------------------
log ""
log "--- run 1: nord theme chrome (UG6) ---"
rm -f "$EV/session-nord.raw"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 5 \
  --log "$EV/session-nord.log" --raw "$EV/session-nord.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 3.5:key:$'\x02d' \
  -- "$CLIENT" --config "$CFG_NORD" > "$EV/run1-stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "nord run exited cleanly (detach)"
"$RENDER" --raw "$EV/session-nord.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-nord" --prefix frame --colors=1 > "$EV/frames-nord.log" 2>&1
NORD_MARK=$(cat "$EV/frames-nord"/frame-*.txt 2>/dev/null | grep -aoF '48;2;46;52;64' | wc -l | tr -d ' ')
log "  nord tab-bar panel_bg marker hits: $NORD_MARK"
chk "$([ "$NORD_MARK" -ge 1 ] && echo 1 || echo 0)" "nord palette rendered in chrome (UG6)"
N1004=$(cnt "$EV/session-nord.raw" "$PAT_1004")
N25L=$(cnt "$EV/session-nord.raw" "$PAT_25L")
chk "$([ "$N1004" -ge 1 ] && echo 1 || echo 0)" "focus reporting enabled (\\x1b[?1004h, $N1004)"
chk "$([ "$N25L" -ge 1 ] && echo 1 || echo 0)" "host cursor hidden at init (\\x1b[?25l, $N25L)"

# --- 3. run 2: idle redraw gating ---------------------------------------------
log ""
log "--- run 2: idle redraw measurement (redraw model) ---"
rm -f "$EV/session-idle.raw"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 5 \
  --log "$EV/session-idle.log" --raw "$EV/session-idle.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 3.8:key:$'\x02d' \
  -- "$CLIENT" --config "$CFG_IDLE" > "$EV/run2-stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "idle run exited cleanly (detach)"
NHOME=$(cnt "$EV/session-idle.raw" "$PAT_HOME")
log "  \\x1b[H frame-write count during a 3.5s idle window: $NHOME (pre-P9 30Hz would write ~100+)"
chk "$([ "$NHOME" -le 45 ] && echo 1 || echo 0)" "event-driven redraw gating (writes <= 45, got $NHOME)"
N25H_IDLE=$(cnt "$EV/session-idle.raw" "$PAT_25H")

# --- 4. run 3: settings persistence + preview + cancel (UG6/UG13) -------------
log ""
log "--- run 3: settings save / preview / cancel (UG6+UG13) ---"
# The run MODIFIES the persist config — restore the original content from a
# heredoc (idempotent reruns) and keep the pre-run copy for the diff.
cat > "$CFG_PERSIST" <<'PCFG'
onboarding = false

[theme]
name = "catppuccin"

[ui]
prompt_new_tab_name = false

[keys]
prefix = "ctrl+b"
goto = []
next_agent = "prefix+ctrl+j"
previous_agent = "prefix+ctrl+k"
focus_agent = "prefix+ctrl+alt+1..9"
copy_mode = ["prefix+[", "prefix+alt+[", "prefix+alt+8"]
split_vertical = "prefix+|"
split_horizontal = "prefix+-"
reload_config = "prefix+r"
detach = "prefix+d"
clear_pane = "prefix+shift+k"
last_pane = "prefix+shift+o"
next_workspace = "prefix+]"
previous_workspace = "prefix+alt+p"
PCFG
cp "$CFG_PERSIST" "$EV/proof-config-persist.before.toml"
rm -f "$EV/session-persist.raw"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/session-persist.log" --raw "$EV/session-persist.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 1.0:key:$'\x02s' \
  --at 1.6:key:j \
  --at 2.2:key:" " \
  --at 3.2:key:$'\x02s' \
  --at 3.8:key:j \
  --at 4.4:key:j \
  --at 5.0:key:$'\x1b' \
  --at 6.2:key:$'\x02d' \
  -- "$CLIENT" --config "$CFG_PERSIST" > "$EV/run3-stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "persist run exited cleanly (detach)"
"$RENDER" --raw "$EV/session-persist.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-persist" --prefix frame --colors=1 > "$EV/frames-persist.log" 2>&1
fl() { cat "$EV/frames-persist"/frame-*.txt 2>/dev/null | grep -aoF "$1" | wc -l | tr -d ' '; }
N_SETTINGS=$(fl "venule · settings");   chk "$([ "$N_SETTINGS" -ge 1 ] && echo 1 || echo 0)" "settings overlay rendered ($N_SETTINGS hits)"
N_SAVED=$(fl "theme: catppuccin-latte saved"); chk "$([ "$N_SAVED" -ge 1 ] && echo 1 || echo 0)" "save note rendered ($N_SAVED hits)"
N_LATTE=$(fl "48;2;239;241;245");       chk "$([ "$N_LATTE" -ge 1 ] && echo 1 || echo 0)" "catppuccin-latte chrome rendered after save ($N_LATTE hits)"
N_TOKYO=$(fl "48;2;122;162;247");       chk "$([ "$N_TOKYO" -ge 1 ] && echo 1 || echo 0)" "tokyo-night PREVIEW rendered live ($N_TOKYO hits)"
N_CAT=$(fl "48;2;24;24;37");            chk "$([ "$N_CAT" -ge 1 ] && echo 1 || echo 0)" "catppuccin chrome rendered before save ($N_CAT hits)"
log "  config diff (before -> after):"
diff "$EV/proof-config-persist.before.toml" "$CFG_PERSIST" | sed 's/^/    /' | tee -a "$LOGF"
N_NAME=$(grep -c 'name = "catppuccin-latte"' "$CFG_PERSIST" 2>/dev/null || true)
N_AUTO=$(grep -c 'auto_switch = false' "$CFG_PERSIST" 2>/dev/null || true)
N_TOKYO_FILE=$(grep -c 'tokyo-night' "$CFG_PERSIST" 2>/dev/null || true)
chk "$([ "$N_NAME" -ge 1 ] && [ "$N_AUTO" -ge 1 ] && echo 1 || echo 0)" "theme edit persisted to config.toml (name + auto_switch=false)"
chk "$([ "$N_TOKYO_FILE" = "0" ] && echo 1 || echo 0)" "cancel did NOT write the previewed theme (esc restores)"

# --- 5. run 4: host_cursor drawn (UG7) -----------------------------------------
log ""
log "--- run 4: ui.host_cursor = drawn (UG7) ---"
rm -f "$EV/session-drawn.raw"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 5 \
  --log "$EV/session-drawn.log" --raw "$EV/session-drawn.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 3.5:key:$'\x02d' \
  -- "$CLIENT" --config "$CFG_DRAWN" > "$EV/run4-stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "drawn run exited cleanly (detach)"
N25H_DRAWN=$(cnt "$EV/session-drawn.raw" "$PAT_25H")
log "  \\x1b[?25h counts — idle(auto): $N25H_IDLE · drawn: $N25H_DRAWN"
chk "$([ "$N25H_DRAWN" -gt "$N25H_IDLE" ] && echo 1 || echo 0)" "drawn mode writes the visible cursor beyond the auto baseline"

# --- 6. run 5: bell + window title (UG7) ---------------------------------------
log ""
log "--- run 5: terminal bell + window title (UG7) ---"
# Focus a SHELL pane first so typed bytes reach a shell, not an agent session.
printf '{"id":"p9-bell-focus","method":"pane.focus","params":{"pane_id":"w9:p47"}}\n' | nc -U "$SOCK" > "$EV/bell-focus.json" 2>/dev/null
sleep 1
rm -f "$EV/session-host.raw"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 7.5 \
  --log "$EV/session-host.log" --raw "$EV/session-host.raw" \
  --at 0.3:resize:${COLS}x${ROWS} \
  --at 2.0:key:"printf '\\a'" \
  --at 2.8:key:$'\r' \
  --at 4.5:key:$'\x02j' \
  --at 6.0:key:$'\x02d' \
  -- "$CLIENT" --config "$CFG_IDLE" > "$EV/run5-stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "host-effects run exited cleanly (detach)"
NBELL=$(cnt "$EV/session-host.raw" "$BEL")
NOSC=$(cnt "$EV/session-host.raw" "$PAT_OSC")
log "  BEL bytes in raw: $NBELL · OSC 0 title writes in raw: $NOSC"
chk "$([ "$NBELL" -ge 1 ] && echo 1 || echo 0)" "terminal bell forwarded to the host (\\x07)"
chk "$([ "$NOSC" -ge 1 ] && echo 1 || echo 0)" "window title written (OSC 0)"

# --- 7. post-run inventory + preservation --------------------------------------
log ""
log "--- post-run inventory + preservation ---"
herdr pane list > "$EV/pane-list-precheck.json" 2>/dev/null
CUR_PANES=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-precheck.json" | sort -u)
EXTRA=$(comm -13 <(printf '%s\n' "$PANES_BEFORE") <(printf '%s\n' "$CUR_PANES"))
for p in $EXTRA; do
  pid=$(printf '%s' "$p" | sed 's/"pane_id":"//; s/"$//')
  log "  closing proof-added pane $pid"
  herdr pane close "$pid" > /dev/null 2>&1
done
sleep 1
printf '{"id":"p9-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
sleep 1
herdr pane list      > "$EV/pane-list-after.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-after.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-after.json" 2>/dev/null
FOCUS_AFTER=$(cat "$EV/pane-layout-after.json" | grep -o '"focused_pane_id":"[^"]*"' | head -1 | sed 's/.*:"//; s/"$//')
PANES_AFTER=$(grep -o '"pane_id":"[^"]*"' "$EV/pane-list-after.json" | sort -u)
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
WSS_AFTER=$(grep -o '"workspace_id":"[^"]*"' "$EV/workspace-list-after.json" | sort -u)
NWS_AFTER=$(printf '%s\n' "$WSS_AFTER" | grep -c '.')
SRV_PID_AFTER=$(ps -ax -o pid,command | grep 'libexec/herdr-patched' | grep -v grep | head -1 | awk '{print $1}')
LEAKS=$(grep -c 'venule' "$EV/workspace-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER workspaces=$NWS_AFTER server_pid=$SRV_PID_AFTER venule-labelled-workspaces=$LEAKS"

chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$WSS_BEFORE" = "$WSS_AFTER" ] && echo 1 || echo 0)" "workspace set preserved ($NWS_BEFORE=$NWS_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-labelled workspaces)"
if [ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ]; then
  log "  ok   — server pid unchanged ($SRV_PID_BEFORE)"
else
  log "  note — server pid changed ($SRV_PID_BEFORE -> $SRV_PID_AFTER); the preservation baseline is the pane set + focus, not the pid"
fi

# --- 8. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — theme application, settings persistence/preview/cancel, redraw gating, cursor visibility, bell and window title proven; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi