#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/resize/proof.sh — UG18 RESIZE-REFLOW proof (AUDIT UG18).
#
# The gap (audit): before P7 a terminal resize only re-rendered venule
# locally — the pane PTYs kept stale dimensions. P7 landed ClientShellResize
# on SIGWINCH, but controller_probe grounding showed the reflow ALSO needs
# the server's geometry claim, which runs only from the client_shell.surface.set
# LEASE request (the real herdr client sends it from its activation
# subsystem; the hello's surface_active flag merely sets the connection
# flag). P6i adds the lease (endpoint.blood send_surface_set; main.blood
# sends it once per boot id after the first snapshot).
#
# This proof verifies the full chain against the live server, SERVER-SIDE
# (the zsh-startup race made a shell-only stty differential flaky, so the
# load-bearing evidence is two mid-run geometry queries bracketing a staged
# resize; the in-pane "stty size" outputs are kept as a soft client-side
# cross-check):
#   1. a scratch tab (--focus) gives a disposable pane;
#   2. venule runs under the Blood PTY harness (the host grid starts 80x24
#      or 100x30 — the documented macOS PTY winsize race, pty_shim.c);
#   3. venule connects, leases the surface and the server's claim applies
#      venule's geometry to the scratch pane's PTY;
#   4. QUERY #1 (pre-resize, ~3s): the scratch pane's viewport_rows equals
#      the hello-era surface rows (23 or 29 — the winsize race), NOT the
#      other client's 65 (a failed claim would show 65 and fail the diff);
#   5. --at resize:120x34 -> SIGWINCH -> venule re-queries and sends
#      ClientShellResize -> the server (venule is the tab's geometry
#      controller) reflows the pane runtimes;
#   6. QUERY #2 (post-resize, ~8s): viewport_rows == 33 (the declared
#      surface rows, 34-1) and rect == 120x33 — and DIFFERENT from query #1.
#      The differential is the proof: a stale pane repeats query #1's rows.
#
# BASH glue (NOT Python — Lucas's directive). The PTY proof runs under the
# BLOOD harness (harness/pty_harness + harness/render_capture). The live
# config is never modified (venule reads ~/.config/herdr/config.toml by
# default: prefix ctrl+b, detach prefix+d).
#
# Staged interactions (prefix = ctrl+b). zsh gets 5s to start before the
# first soft check key:
#   3.0s  (script) QUERY #1 — pre-resize pane geometry
#   5.0s  "stty size"   -> soft: pre-resize PTY dimensions
#   5.2s  enter
#   6.5s  resize:120x34 -> SIGWINCH -> ClientShellResize -> pane reflow
#   8.0s  (script) QUERY #2 — post-resize pane geometry
#   9.0s  "stty size"   -> soft: post-reflow PTY dimensions
#   9.2s  enter
#   10.0s sigwinch      -> deterministic re-notify (harness belt-and-braces)
#   11.5s prefix+d      -> detach (quit)
#
# Preservation: the scratch tab is closed (focus moved off it first), the
# pre-run focus restored over the API, pane.list 8=8 with identical pane_id
# sets, server pid unchanged.
#
# Usage: bash evidence/p6i/resize/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/resize"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
NEW_ROWS=34
NEW_COLS=120
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"
SOCK="$HOME/.config/herdr/herdr.sock"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
SOFT=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() { # chk <ok:0|1> <label>
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}
soft() { # soft <ok:0|1> <label> — logged, never fails the run
  if [ "$1" = "1" ]; then log "  soft-ok   — $2"; else log "  soft-miss — $2"; SOFT=$((SOFT + 1)); fi
}

# The scratch pane's server-side geometry from a pane-list/pane-layout dump.
# Pane objects are separated by '},{' at the array level; nested objects are
# followed by ',' + a quoted key, so the split isolates whole pane records.
pane_geo() { # pane_geo <pane_id> <list-json> <layout-json> -> "vrows rect_w rect_h"
  local pid="$1" listf="$2" layoutf="$3"
  local obj rect vrows w h
  obj=$(sed 's/},{/}\n{/g' "$listf" 2>/dev/null | grep "\"pane_id\":\"$pid\"" | head -1)
  vrows=$(printf '%s' "$obj" | grep -o '"viewport_rows":[0-9]*' | cut -d: -f2)
  rect=$(grep -o "\"pane_id\":\"$pid\",\"rect\":{[^}]*}" "$layoutf" 2>/dev/null | head -1)
  w=$(printf '%s' "$rect" | grep -o '"width":[0-9]*' | cut -d: -f2)
  h=$(printf '%s' "$rect" | grep -o '"height":[0-9]*' | cut -d: -f2)
  printf '%s %s %s' "$vrows" "$w" "$h"
}

log "=== P6i UG18 RESIZE-REFLOW PROOF (surface lease + ClientShellResize) ==="
log "repo: $REPO"
log "host grid: starts ${COLS}x${ROWS} (winsize race — 80x24 possible), staged resize to ${NEW_COLS}x${NEW_ROWS}"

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
chk "$([ -n "$FOCUS_BEFORE" ] && echo 1 || echo 0)" "baseline focus captured"

# --- 2. the scratch tab (focus:true — the proof's disposable pane) -------------
log ""
log "--- scratch tab ---"
CREATE_OUT=$(herdr tab create --label venule-p6i-resize --focus 2>/dev/null)
TAB_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"tab_id":"[^"]*"' | head -1 | sed 's/"tab_id":"//; s/"$//')
PANE_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"pane_id":"[^"]*"' | head -1 | sed 's/"pane_id":"//; s/"$//')
log "  scratch tab=$TAB_ID pane=$PANE_ID"
chk "$([ -n "$TAB_ID" ] && [ -n "$PANE_ID" ] && echo 1 || echo 0)" "scratch tab created"

# --- 3. the PTY proof run (Blood harness, backgrounded for the mid-run queries) --
log ""
log "--- PTY proof run (harness/pty_harness, backgrounded) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 14 \
  --log "$LOG" --raw "$RAW" \
  --at 5.0:key:"stty size" \
  --at 5.2:key:$'\r' \
  --at 6.5:resize:${NEW_COLS}x${NEW_ROWS} \
  --at 9.0:key:"stty size" \
  --at 9.2:key:$'\r' \
  --at 10.0:sigwinch \
  --at 11.5:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1 &
HPID=$!

# QUERY #1 (pre-resize): venule has connected, leased and claimed; the pane
# PTY carries venule's hello-era geometry (23 or 29 rows — the winsize race),
# NOT the other client's 65.
sleep 3.0
herdr pane list   > "$EV/pane-list-q1.json" 2>/dev/null
herdr pane layout > "$EV/pane-layout-q1.json" 2>/dev/null
read -r Q1_V Q1_W Q1_H <<< "$(pane_geo "$PANE_ID" "$EV/pane-list-q1.json" "$EV/pane-layout-q1.json")"
log "  QUERY #1 (pre-resize): viewport_rows=${Q1_V} rect=${Q1_W}x${Q1_H}"

# Let the staged resize fire (6.5s) and the reflow settle.
sleep 5.0
# QUERY #2 (post-resize): the pane PTY was reflowed to the new surface.
herdr pane list   > "$EV/pane-list-q2.json" 2>/dev/null
herdr pane layout > "$EV/pane-layout-q2.json" 2>/dev/null
read -r Q2_V Q2_W Q2_H <<< "$(pane_geo "$PANE_ID" "$EV/pane-list-q2.json" "$EV/pane-layout-q2.json")"
log "  QUERY #2 (post-resize): viewport_rows=${Q2_V} rect=${Q2_W}x${Q2_H}"

wait $HPID
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit cleanly via prefix+d)"
grep -E "^\[ *[0-9.]+\] (resize|sigwinch|key )" "$LOG" >> "$LOGF" 2>/dev/null

# --- 4. server-side differential (the load-bearing evidence) ------------------
log ""
log "--- server-side geometry differential ---"
EXP_V=$((NEW_ROWS - 1))   # the declared surface rows after the resize (34-1=33)
chk "$([ -n "$Q1_V" ] && [ -n "$Q2_V" ] && echo 1 || echo 0)" "both mid-run queries read a viewport_rows"
chk "$([ "$Q2_V" = "$EXP_V" ] && echo 1 || echo 0)" "post-resize viewport_rows == $EXP_V (the declared surface) — got ${Q2_V}"
chk "$([ "$Q2_W" = "$NEW_COLS" ] && echo 1 || echo 0)" "post-resize rect width == $NEW_COLS — got ${Q2_W}"
chk "$([ -n "$Q1_V" ] && [ "$Q1_V" != "$Q2_V" ] && echo 1 || echo 0)" "DIFFERENTIAL: pre-resize (${Q1_V}) != post-resize (${Q2_V}) — the reflow changed the pane PTY"
chk "$([ -n "$Q1_V" ] && [ "$Q1_V" != "65" ] && echo 1 || echo 0)" "pre-resize geometry is venule's (not the other client's 65) — the lease claim applied"

# --- 5. frame replay (Blood harness) -------------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$NEW_ROWS" --cols "$NEW_COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 3 ] && echo 1 || echo 0)" "at least 3 distinct frames replayed"

# --- 6. frame content checks ---------------------------------------------------
log ""
log "--- frame content checks ---"
fl() { grep -l "$1" "$FRAMES"/frame-*.txt 2>/dev/null | wc -l | tr -d ' '; }
# The client re-rendered at the resized grid (the status line carries WxH).
N=$(fl "${NEW_COLS}x${NEW_ROWS}"); chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "client rendered at the resized grid ${NEW_COLS}x${NEW_ROWS} ($N frames)"
# Soft client-side cross-check: the in-pane stty outputs (escape-interleaved,
# so they are matched on SGR-stripped text). zsh-startup latency makes these
# best-effort — the server-side differential above is the proof.
STTY_LINES=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -oE '^ *[0-9]{1,3} [0-9]{1,3} *$' | sort -u | tr -s ' ')
log "  stty dimension lines in frames: $(printf '%s' "$STTY_LINES" | tr '\n' '|')"
if printf '%s' "$STTY_LINES" | grep -qE "^${EXP_V} "; then
  soft 1 "post-resize stty size present in a frame (${EXP_V} rows) — client-side agreement"
else
  soft 0 "post-resize stty size not in frames (zsh latency) — server-side differential stands"
fi
# The tiled desktop survives (composition, not regression).
N=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | grep -c 'Personal\|venule-p6i-resize'); chk "$([ "$N" -ge 1 ] && echo 1 || echo 0)" "tiled tab bar survives (P7) ($N hits)"

# --- 7. restore + preservation --------------------------------------------------
log ""
log "--- restore + preservation ---"
# Move focus OFF the scratch tab first (herdr refuses to close the focused
# tab), restore the pre-run focus, then close.
printf '{"id":"p6i-resize-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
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
LEAKS=$(grep -c 'venule-p6i-resize' "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER scratch-label-leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-p6i-resize label)"

# --- 8. verdict ------------------------------------------------------------------
log ""
log "soft checks missed: $SOFT (informational — the server-side differential is the proof)"
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — UG18 resize reflow proven: the surface lease claims the tab geometry and the staged resize reflows the pane PTY (server-side viewport_rows differential ${Q1_V} -> ${Q2_V} == ${EXP_V}, rect ${Q2_W}x${Q2_H}); preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi