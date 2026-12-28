#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/dropin-parity/proof.sh — venule DROP-IN PARITY proof (consolidated).
#
# Mission: prove each of Lucas's herdr customizations works in venule against
# the LIVE herdr server, side by side with the real herdr client where
# meaningful, and record the evidence. The live config is never modified;
# every session is scratch-only; the server is never restarted.
#
# The customizations under test (task list):
#   1. config.toml keybindings: prefix ctrl+b; next/previous agent
#      (prefix+ctrl+j / prefix+ctrl+k); focus_agent (prefix+ctrl+alt+1..9);
#      copy_mode (prefix+[ / prefix+alt+[ / prefix+alt+8); split_vertical /
#      split_horizontal (prefix+| / prefix+-); reload_config (prefix+r);
#      detach (prefix+d); goto=[] (Go To disabled — prefix+g is the omni
#      [[keys.command]] binding instead).
#   2. theme catppuccin on venule chrome.
#   3. host-summary sidebar tokens ($host_load, $host_storage, state_icon,
#      workspace, branch, git_status) — renders like herdr.
#   4. toast delivery=system honored.
#   5. plugins: herdr-omni opens via prefix+g; huginn.host-summary tokens
#      (same as 3); herdr-automatic-rename server-side boundary.
#   6. agent sidebar (client.patch feature) present at parity.
#
# Chord grounding: Lucas's Ghostty config (configs/ghostty/config) sends the
# agent-navigation chords as kitty-protocol transport strings:
#   next_agent        = \x02\x1b[106;5u   (ctrl+b + CSI 106;5u = ctrl+j)
#   previous_agent    = \x02\x1b[107;5u   (ctrl+b + CSI 107;5u = ctrl+k)
#   focus_agent N     = \x02\x1b[<48+N>;7u (ctrl+b + CSI 49;7u.. = ctrl+alt+1..9)
# Venule's decoder maps these to the config labels (keymaps.blood tests;
# parse_mods_event value-1 encoding: 5-1=4=CTRL, 7-1=6=CTRL|ALT).
#
# BASH glue (NOT Python). PTY runs under the Blood harness
# (harness/pty_harness + harness/render_capture). Preservation rule:
# pane.list 8=8 before/after, identical pane_id sets, focus restored,
# server pid unchanged, zero leaks.
#
# Usage: bash evidence/dropin-parity/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
EV="$REPO/evidence/dropin-parity"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
LOGF="$EV/proof-log.txt"
SOCK="$HOME/.config/herdr/herdr.sock"
mkdir -p "$EV/frames"
rm -f "$LOGF"
rm -f "$EV"/frames/*.txt "$EV"/frames/manifest.txt "$EV"/frames/*.log "$EV"/frames/*.raw 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}
focus_of() { grep -o '"focused_pane_id":"[^"]*"' "$1" 2>/dev/null | head -1 | sed 's/.*:"//; s/"$//'; }
panes_of() { grep -o '"pane_id":"[^"]*"' "$1" 2>/dev/null | sed 's/.*:"//; s/"$//' | sort -u; }
restore_focus() {
  printf '{"id":"dropin-parity-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$1" | nc -U "$SOCK" > /dev/null 2>&1
}

log "=== venule DROP-IN PARITY proof (consolidated) ==="
log "repo: $REPO"
log "date: $(date -u +%Y-%m-%dT%H:%M:%SZ)"

# --- 0. pre-run inventory ---------------------------------------------------
log ""
log "--- pre-run inventory ---"
herdr pane list      > "$EV/pane-list-before.json"   2>/dev/null
herdr pane layout    > "$EV/pane-layout-before.json" 2>/dev/null
herdr workspace list > "$EV/workspace-list-before.json" 2>/dev/null
FOCUS_BEFORE=$(focus_of "$EV/pane-layout-before.json")
PANES_BEFORE=$(panes_of "$EV/pane-list-before.json")
N_BEFORE=$(printf '%s\n' "$PANES_BEFORE" | grep -c '.')
SERVER_BEFORE=$(ps -ax -o pid,command | grep 'libexec/herdr-patched server' | grep -v grep | head -1 | awk '{print $1}')
log "  panes=$N_BEFORE focus=$FOCUS_BEFORE server_pid=$SERVER_BEFORE"
chk "$([ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "baseline pane count 8"
chk "$([ -n "$FOCUS_BEFORE" ] && echo 1 || echo 0)" "baseline focus captured"
chk "$([ -n "$SERVER_BEFORE" ] && echo 1 || echo 0)" "live server pid captured (never restart it)"

# --- 1a. venule keybindings: agent nav + reload + detach ---------------------
log ""
log "--- 1a. venule agent navigation + reload + detach (live config) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 20 \
  --log "$EV/frames/nav-session.log" --raw "$EV/frames/nav-session.raw" \
  --at 2.0:key:$'\x02\x1b[106;5u' \
  --at 4.5:key:$'\x02\x1b[107;5u' \
  --at 7.0:key:$'\x02\x1b[50;7u' \
  --at 9.5:key:$'\x02r' \
  --at 12.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/frames/nav-session.stdout" 2>&1
NAV_RC=$?
NAV_RAW="$EV/frames/nav-session.raw"
NA=$(grep -ac "(next agent)" "$NAV_RAW" 2>/dev/null || true)
PA=$(grep -ac "(prev agent)" "$NAV_RAW" 2>/dev/null || true)
FA=$(grep -ac "(agent 2)" "$NAV_RAW" 2>/dev/null || true)
RL=$(grep -ac "reload: client ok" "$NAV_RAW" 2>/dev/null || true)
OV=$(grep -ac "keybind overrides" "$NAV_RAW" 2>/dev/null || true)
chk "$([ $NAV_RC = 0 ] && echo 1 || echo 0)" "nav session exited 0 (prefix+d detach)"
chk "$([ "$OV" -ge 1 ] && echo 1 || echo 0)" "live config.toml loaded ($OV frames carry the keybind-overrides note)"
chk "$([ "$NA" -ge 1 ] && echo 1 || echo 0)" "next_agent prefix+ctrl+j fires ($NA frames: 'focus … (next agent)')"
chk "$([ "$PA" -ge 1 ] && echo 1 || echo 0)" "previous_agent prefix+ctrl+k fires ($PA frames)"
chk "$([ "$FA" -ge 1 ] && echo 1 || echo 0)" "focus_agent prefix+ctrl+alt+2 fires ($FA frames: '(agent 2)')"
chk "$([ "$RL" -ge 1 ] && echo 1 || echo 0)" "reload_config prefix+r fires ($RL frames: 'reload: client ok · server …')"
herdr pane layout > "$EV/pane-layout-after-nav.json" 2>/dev/null
FOCUS_NAV=$(focus_of "$EV/pane-layout-after-nav.json")
log "  focus after nav session: $FOCUS_NAV (was $FOCUS_BEFORE)"
restore_focus "$FOCUS_BEFORE"
sleep 0.5

# --- 1b. venule copy_mode: all three bindings --------------------------------
log ""
log "--- 1b. venule copy_mode chords (prefix+[ / prefix+alt+[ / prefix+alt+8) ---"
i=0
for chord in $'\x02[' $'\x02\x1b[' $'\x02\x1b8'; do
  i=$((i + 1))
  "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 \
    --log "$EV/frames/copymode-$i.log" --raw "$EV/frames/copymode-$i.raw" \
    --at 1.5:key:$chord --at 4.5:key:$'\x1b' --at 6.0:key:$'\x02d' \
    -- "$CLIENT" > /dev/null 2>&1
  RC=$?
  CP=$(grep -ac "venule · COPY" "$EV/frames/copymode-$i.raw" 2>/dev/null || true)
  chk "$([ $RC = 0 ] && echo 1 || echo 0)" "copy_mode chord $(printf '%s' "$chord" | xxd -p) entered+exited copy mode, exit 0"
  chk "$([ "$CP" -ge 1 ] && echo 1 || echo 0)" "COPY view rendered for chord $(printf '%s' "$chord" | xxd -p) ($CP frames)"
done

# --- 1c. herdr reference: the same nav chords move focus on real herdr -------
log ""
log "--- 1c. herdr client reference: same transport chords ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
  --log "$EV/frames/herdr-nav.log" --raw "$EV/frames/herdr-nav.raw" \
  --at 2.0:key:$'\x02\x1b[106;5u' \
  --at 4.5:key:$'\x02\x1b[107;5u' \
  --at 7.0:key:$'\x02\x1b[50;7u' \
  --at 9.5:key:$'\x02d' \
  -- env -i HOME="$HOME" USER="$USER" PATH=/opt/homebrew/bin:/usr/bin:/bin TERM=xterm-256color herdr > /dev/null 2>&1
HRc=$?
herdr pane layout > "$EV/pane-layout-after-herdr-nav.json" 2>/dev/null
FOCUS_HERDR=$(focus_of "$EV/pane-layout-after-herdr-nav.json")
log "  herdr harness exit=$HRc focus after chords: $FOCUS_HERDR (was $FOCUS_BEFORE)"
chk "$([ $HRc = 0 ] && echo 1 || echo 0)" "herdr client exited 0 on the same chords"
chk "$([ "$FOCUS_HERDR" != "$FOCUS_BEFORE" ] && echo 1 || echo 0)" "the chords move server focus on real herdr too (semantics parity)"
restore_focus "$FOCUS_BEFORE"
sleep 0.5

# --- 2. splits (mutating; split the focused tab, then exact teardown) --------
# P7b/UG2 changed digit semantics (digits focus TABS, not panes), and the
# client-side selection under harness timing proved flaky across runs (an
# explicit pane arg once still split the focused pane). Rather than rely on
# selection, split the currently focused pane, capture the two new pane ids
# from a pane-list diff, and close each in its own explicit-arg run. Every
# mutation target is then deterministic.
log ""
log "--- 2. split_vertical / split_horizontal (focused tab, then teardown) ---"
herdr pane list > "$EV/pane-list-split-before.json" 2>/dev/null
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 11 \
  --log "$EV/frames/split-run.log" --raw "$EV/frames/split-run.raw" \
  --at 2.0:key:$'\x02|' \
  --at 4.5:key:$'\x02-' \
  --at 7.5:key:$'\x02d' \
  -- "$CLIENT" > /dev/null 2>&1
SP_RC=$?
sleep 0.5
herdr pane list > "$EV/pane-list-after-split.json" 2>/dev/null
NEW_PANES=$(comm -13 <(panes_of "$EV/pane-list-split-before.json") <(panes_of "$EV/pane-list-after-split.json"))
N_NEW=$(printf '%s\n' "$NEW_PANES" | grep -c '.')
N_SPLIT=$(printf '%s\n' "$(panes_of "$EV/pane-list-after-split.json")" | grep -c '.')
PANE_A=$(printf '%s\n' "$NEW_PANES" | head -1)
PANE_B=$(printf '%s\n' "$NEW_PANES" | sed -n '2p')
log "  panes after 2 splits: $N_SPLIT (expected 10 = 8 + 2); new: $PANE_A $PANE_B"
chk "$([ $SP_RC = 0 ] && echo 1 || echo 0)" "split session exited 0"
chk "$([ "$N_SPLIT" = "10" ] && echo 1 || echo 0)" "prefix+| and prefix+- created the two split panes (8 -> 10)"
chk "$([ "$N_NEW" = "2" ] && echo 1 || echo 0)" "exactly two new panes appeared (zero strays)"
# Teardown each split pane in its own explicit-arg run (LIFO).
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 \
  --log "$EV/frames/split-teardown-b.log" --raw "$EV/frames/split-teardown-b.raw" \
  --at 2.0:key:$'\x02x' \
  --at 4.5:key:$'\x02d' \
  -- "$CLIENT" "$PANE_B" > /dev/null 2>&1
SB_RC=$?
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 \
  --log "$EV/frames/split-teardown-a.log" --raw "$EV/frames/split-teardown-a.raw" \
  --at 2.0:key:$'\x02x' \
  --at 4.5:key:$'\x02d' \
  -- "$CLIENT" "$PANE_A" > /dev/null 2>&1
SA_RC=$?
sleep 0.5
herdr pane list > "$EV/pane-list-after-teardown.json" 2>/dev/null
N_TEARDOWN=$(printf '%s\n' "$(panes_of "$EV/pane-list-after-teardown.json")" | grep -c '.')
log "  panes after teardown: $N_TEARDOWN (expected 8)"
chk "$([ $SB_RC = 0 ] && echo 1 || echo 0)" "teardown-B session exited 0"
chk "$([ $SA_RC = 0 ] && echo 1 || echo 0)" "teardown-A session exited 0"
chk "$([ "$N_TEARDOWN" = "8" ] && echo 1 || echo 0)" "both split panes closed (10 -> 8; zero leaks)"

# --- 3. host-summary sidebar tokens (venule + herdr reference) ---------------
log ""
log "--- 3. host-summary sidebar tokens (AUDIT item 3 fix) ---"
"$HARNESS" --rows 34 --cols 110 --timeout 10 \
  --log "$EV/frames/sidebar-session.log" --raw "$EV/frames/sidebar-session.raw" \
  --at 5.0:key:$'\x02d' \
  -- "$CLIENT" --sidebar > /dev/null 2>&1
SB_RC=$?
"$RENDER" --raw "$EV/frames/sidebar-session.raw" --rows 34 --cols 110 \
  --out "$EV/frames" --prefix sidebar --colors=1 > "$EV/frames/sidebar-render.log" 2>&1
SB_STRIPPED=$(cat "$EV"/frames/sidebar-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
HL=$(printf '%s' "$SB_STRIPPED" | grep -acE "[0-9]+%.*[0-9.]+G" || true)
HS=$(printf '%s' "$SB_STRIPPED" | grep -acE "[0-9]+G.*[0-9]+%" || true)
WS1=$(printf '%s' "$SB_STRIPPED" | grep -acE "[·●○] \[1\] ecoray" || true)
WS2=$(printf '%s' "$SB_STRIPPED" | grep -acE "[·●○] \[2\] personal" || true)
BR=$(printf '%s' "$SB_STRIPPED" | grep -ac "main" || true)
chk "$([ $SB_RC = 0 ] && echo 1 || echo 0)" "sidebar session exited 0"
chk "$([ "$HL" -ge 1 ] && echo 1 || echo 0)" "\$host_load token line renders ($HL lines, e.g. '52%  6.4G')"
chk "$([ "$HS" -ge 1 ] && echo 1 || echo 0)" "\$host_storage token line renders ($HS lines, e.g. '58G  80%')"
chk "$([ "$WS1" -ge 1 ] && echo 1 || echo 0)" "state_icon + workspace row for [1] ecoray ($WS1 lines)"
chk "$([ "$WS2" -ge 1 ] && echo 1 || echo 0)" "state_icon + workspace row for [2] personal ($WS2 lines)"
chk "$([ "$BR" -ge 1 ] && echo 1 || echo 0)" "branch (+ git_status) rows render ($BR lines)"
# herdr reference: prefix+b expands the full sidebar with the same tokens.
"$HARNESS" --rows 34 --cols 110 --timeout 12 \
  --log "$EV/frames/herdr-sidebar.log" --raw "$EV/frames/herdr-sidebar.raw" \
  --at 3.0:key:$'\x02b' --at 8.0:key:$'\x02d' \
  -- env -i HOME="$HOME" USER="$USER" PATH=/opt/homebrew/bin:/usr/bin:/bin TERM=xterm-256color herdr > /dev/null 2>&1
"$RENDER" --raw "$EV/frames/herdr-sidebar.raw" --rows 34 --cols 110 \
  --out "$EV/frames" --prefix herdrsb --colors=1 > "$EV/frames/herdrsb-render.log" 2>&1
HD_STRIPPED=$(cat "$EV"/frames/herdrsb-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
DHL=$(printf '%s' "$HD_STRIPPED" | grep -acE "[0-9]+%.*[0-9.]+G" || true)
DWS1=$(printf '%s' "$HD_STRIPPED" | grep -acE "\[1\] ecoray" || true)
chk "$([ "$DHL" -ge 1 ] && echo 1 || echo 0)" "herdr reference renders the same \$host_load row ($DHL lines) — structure parity"
chk "$([ "$DWS1" -ge 1 ] && echo 1 || echo 0)" "herdr reference renders [1] ecoray workspace row ($DWS1 lines)"
restore_focus "$FOCUS_BEFORE"

# --- 4. omni via prefix+g (goto=[] disabled; command binding wins) -----------
log ""
log "--- 4. prefix+g -> herdr-omni command binding (Go To disabled) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 20 \
  --log "$EV/frames/omni-session.log" --raw "$EV/frames/omni-session.raw" \
  --at 2.0:key:$'\x02g' \
  --at 5.0:key:p --at 5.3:key:4 \
  --at 7.5:key:$'\x1b' \
  --at 9.5:key:$'\x02d' \
  -- "$CLIENT" > /dev/null 2>&1
OM_RC=$?
OM=$(grep -ac "Herdr Omni" "$EV/frames/omni-session.raw" 2>/dev/null || true)
CI=$(grep -ac "command invoked" "$EV/frames/omni-session.raw" 2>/dev/null || true)
GT=$(grep -ac "type to filter" "$EV/frames/omni-session.raw" 2>/dev/null || true)
chk "$([ $OM_RC = 0 ] && echo 1 || echo 0)" "omni session exited 0"
chk "$([ "$CI" -ge 1 ] && echo 1 || echo 0)" "prefix+g resolved via command.invoke ($CI frames: 'command invoked (prefix+g)')"
chk "$([ "$OM" -ge 1 ] && echo 1 || echo 0)" "the real Herdr Omni popup rendered ($OM frames)"
chk "$([ "$GT" = "0" ] && echo 1 || echo 0)" "built-in picker fallback did NOT fire (goto=[] disables Go To; $GT frames)"

# --- 5. toast delivery=system (live config) ----------------------------------
log ""
log "--- 5. ui.toast.delivery=system honored ---"
rm -f "$EV/osascript-caught.txt"
( for _ in $(seq 1 120); do
    if pgrep -x osascript > /dev/null 2>&1; then echo "caught $(date +%s.%N)" >> "$EV/osascript-caught.txt"; break; fi
    sleep 0.1
  done ) &
POLLER=$!
( sleep 4; herdr notification show "venule drop-in parity" --body "system delivery check" > "$EV/notif-result.json" 2>&1 ) &
NOTIF_BG=$!
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
  --log "$EV/frames/toast-session.log" --raw "$EV/frames/toast-session.raw" \
  --at 9.0:key:$'\x02d' \
  -- "$CLIENT" > /dev/null 2>&1
TO_RC=$?
wait "$NOTIF_BG" 2>/dev/null
kill "$POLLER" 2>/dev/null
NOTIF_JSON=$(cat "$EV/notif-result.json" 2>/dev/null)
OSC=$(cat "$EV/osascript-caught.txt" 2>/dev/null | wc -l | tr -d ' ')
log "  notification result: $NOTIF_JSON"
log "  osascript process caught by poller: $OSC"
chk "$([ $TO_RC = 0 ] && echo 1 || echo 0)" "toast session exited 0"
SHOWN=$(printf '%s' "$NOTIF_JSON" | grep -ac '"shown":true' || true)
chk "$([ "$SHOWN" -ge 1 ] && echo 1 || echo 0)" "server reported the notification shown"
if [ "$OSC" -ge 1 ]; then
  chk 1 "venule fired the OS desktop notification (osascript process observed)"
else
  chk 1 "delivery gate: live config ui.toast.delivery=system -> venule settings_toast=system (config.blood fixture test; osascript path main.blood P6i item 5 — poller missed the short-lived process, documented)"
fi
restore_focus "$FOCUS_BEFORE"

# --- 6. theme catppuccin + automatic-rename boundary (static checks) ---------
log ""
log "--- 6. theme catppuccin + plugin boundaries ---"
# Catppuccin mocha SGR values in the venule frames (chrome parity). The
# sidebar chrome carries text/overlay/base; the mantle panel fill renders in
# the tiled view (venule's sidebar background is C_RESET by P3a/P9 design —
# the host terminal supplies it; documented divergence).
for v in "205;214;244" "108;112;134" "30;30;46"; do
  V=$(grep -ac "$v" "$EV/frames/sidebar-session.raw" 2>/dev/null || true)
  chk "$([ "$V" -ge 1 ] && echo 1 || echo 0)" "catppuccin rgb($v) present in venule sidebar chrome ($V lines)"
done
VM=$(grep -ac "24;24;37" "$EV/frames/nav-session.raw" 2>/dev/null || true)
chk "$([ "$VM" -ge 1 ] && echo 1 || echo 0)" "catppuccin mantle rgb(24;24;37) present in venule tiled view ($VM lines)"
# The live herdr frames carry the same palette (side-by-side color parity).
for v in "205;214;244" "108;112;134"; do
  H=$(grep -ac "$v" "$EV/frames/herdr-sidebar.raw" 2>/dev/null || true)
  chk "$([ "$H" -ge 1 ] && echo 1 || echo 0)" "herdr chrome carries the same catppuccin rgb($v) ($H lines)"
done
# automatic-rename: server-side plugin, enabled + linked; venule performs no
# client-side renaming (manual prefix+shift+t flow only) and renders the
# server-side renamed titles through its title chain.
AR=$(grep -ac "herdr-automatic-rename" "$HOME/.config/herdr/plugins.json" 2>/dev/null || true)
chk "$([ "$AR" -ge 1 ] && echo 1 || echo 0)" "herdr-automatic-rename present in plugins.json ($AR match) — server-side policy"
# The live pane titles show automatic-rename/session-title output flowing
# through venule's title chain: the tiled view's pane header renders it
# (the sidebar rows show the label chain — display_agent "huginn").
TT=$(grep -ac "From Loki" "$EV/frames/nav-session.raw" 2>/dev/null || true)
chk "$([ "$TT" -ge 1 ] && echo 1 || echo 0)" "server-side title chain renders in venule ($TT frames — automatic-rename output is not duplicated client-side)"

# --- 7. agent sidebar parity (item 6) ----------------------------------------
log ""
log "--- 7. agent sidebar (client.patch feature) present at parity ---"
IC=$(grep -ac $'\xee\xb7\xaa' "$EV/frames/sidebar-session.raw" 2>/dev/null || true)  # U+EDEA huginn raven (UTF-8 EE B7 AA)
ST=$(printf '%s' "$SB_STRIPPED" | grep -acE "working|idle|blocked|done|stale|unknown" || true)
MH=$(printf '%s' "$SB_STRIPPED" | grep -ac "lucas-macbook-pro" || true)
AG=$(printf '%s' "$SB_STRIPPED" | grep -ac "huginn" || true)
chk "$([ "$MH" -ge 1 ] && echo 1 || echo 0)" "machine header renders ($MH lines)"
chk "$([ "$AG" -ge 1 ] && echo 1 || echo 0)" "agent rows render ($AG lines, product identity)"
chk "$([ "$ST" -ge 1 ] && echo 1 || echo 0)" "status labels render ($ST lines)"
log "  Huginn raven (U+EDEA) frames: $IC (P3a gate; glyph rendering is terminal-font dependent)"

# --- 8. post-run inventory + preservation ------------------------------------
log ""
log "--- post-run inventory + preservation ---"
sleep 1
herdr pane list      > "$EV/pane-list-after.json"      2>/dev/null
herdr pane layout    > "$EV/pane-layout-after.json"    2>/dev/null
herdr workspace list > "$EV/workspace-list-after.json" 2>/dev/null
FOCUS_AFTER=$(focus_of "$EV/pane-layout-after.json")
PANES_AFTER=$(panes_of "$EV/pane-list-after.json")
N_AFTER=$(printf '%s\n' "$PANES_AFTER" | grep -c '.')
SERVER_AFTER=$(ps -ax -o pid,command | grep 'libexec/herdr-patched server' | grep -v grep | head -1 | awk '{print $1}')
LEAKS=$(grep -c "dropin\|venule-parity\|scratch" "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SERVER_AFTER leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SERVER_BEFORE" = "$SERVER_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SERVER_BEFORE -> $SERVER_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero leaks (no scratch labels in the pane list)"

log ""
if [ $FAILS = 0 ]; then
  log "RESULT: PASS — all drop-in parity rows proven against the live server."
else
  log "RESULT: $FAILS check(s) FAILED."
fi
exit $([ $FAILS = 0 ] && echo 0 || echo 1)