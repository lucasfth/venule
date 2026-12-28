#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/tokens/proof.sh — P6i ITEM 3 (host-summary token rendering).
#
# The gap (audit): the endpoint snapshot's ClientShellWorkspace.tokens
# (host_load/host_storage), branch and git_ahead_behind were parsed away —
# Lucas's live config renders them as [ui.sidebar.spaces] rows:
#   rows = [["$host_load"], ["$host_storage"], ["state_icon","workspace"],
#           ["branch","git_status"]]
# and only the FIRST workspace on a machine carries the host-summary tokens
# (server-side; confirmed by tokens_probe: w6 has them, w9 does not).
#
# P6i parses tokens/branch/git_ahead_behind into SnapshotWorkspace
# (endpoint.blood), attaches them to the sidebar groups (sidebar.blood
# attach_tokens) and renders the token lines around each workspace header
# (host_load/host_storage ABOVE, branch+git_status BELOW — herdr's order,
# ui/sidebar.rs:246-265). This proof runs the real client in sidebar mode
# against the live server and verifies the token lines render.
#
# BASH glue (NOT Python — Lucas's directive). The PTY proof runs under the
# Blood harness (harness/pty_harness + harness/render_capture). venule
# --sidebar is READ-ONLY against the server (endpoint hello + drain + render);
# it creates no scratch tab. The live config is never modified.
#
# The token VALUES are live (load/storage fluctuate), so the content checks
# match the token FORMAT, not exact values:
#   host_load    -> "NN%  N.NG"   (e.g. "46%  7.9G")
#   host_storage -> "NG NN%"      (e.g. "37G 80%")
#   branch       -> "main"
# Cell-width invariance (every sidebar row exactly cols cells) is proven by
# the unit tests (sidebar.blood: cp_len(visible(line)) == 72), not here.
#
# Usage: bash evidence/p6i/tokens/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/tokens"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=34
COLS=110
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

log "=== P6i ITEM 3 HOST-SUMMARY TOKEN RENDERING PROOF ==="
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

# --- 2. the raw snapshot carries the host tokens (grounding) -------------------
log ""
log "--- live snapshot grounding (tokens_probe) ---"
# Confirm the server currently pushes host_load/host_storage for a workspace
# (the FIRST workspace). This is the data the sidebar must render.
PROBE_RAW=$(cd "$REPO/client" && ~/.blood/bin/blood run client.tokens_probe 2>&1)
PROBE_HL=$(printf '%s' "$PROBE_RAW" | grep -oa '"host_load"' | wc -l | tr -d ' ')
PROBE_HS=$(printf '%s' "$PROBE_RAW" | grep -oa '"host_storage"' | wc -l | tr -d ' ')
log "  live workspace tokens: host_load occurrences=$PROBE_HL host_storage=$PROBE_HS"
chk "$([ "$PROBE_HL" -gt 0 ] && [ "$PROBE_HS" -gt 0 ] && echo 1 || echo 0)" "live snapshot carries host-summary tokens (host_load + host_storage)"

# --- 3. the PTY run (venule --sidebar, read-only) ------------------------------
log ""
log "--- PTY run (venule --sidebar under the Blood harness) ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 7 \
  --log "$LOG" --raw "$RAW" \
  --at 5.0:key:$'\x02d' \
  -- "$CLIENT" --sidebar > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"

# --- 4. frame replay (Blood harness) -------------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 5. frame content checks ---------------------------------------------------
log ""
log "--- frame content checks ---"
# Strip SGR; join all frames for content greps (values are live).
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
# The sidebar rendered at all (the venule agents title + workspace headers).
if printf '%s' "$STRIPPED" | grep -qa "venule · agents"; then chk 1 "sidebar view rendered (venule · agents title)"; else chk 0 "sidebar view rendered (venule · agents title)"; fi
if printf '%s' "$STRIPPED" | grep -qa "ecoray"; then chk 1 "workspace header [1] ecoray"; else chk 0 "workspace header [1] ecoray"; fi
if printf '%s' "$STRIPPED" | grep -qa "personal"; then chk 1 "workspace header [2] personal"; else chk 0 "workspace header [2] personal"; fi
# host_load token line: "NN% … N.NG" (the live load/memory summary). The
# rendered label interleaves Nerd-Font glyphs (private-use bytes), so the
# pattern tolerates any bytes between the percent and the decimal-G memory.
HL=$(printf '%s' "$STRIPPED" | grep -aoE '[0-9]{1,3}%.*[0-9]\.[0-9]G' | head -1)
chk "$([ -n "$HL" ] && echo 1 || echo 0)" "host_load token line rendered (e.g. '46%  9.1G') — got '${HL}'"
# host_storage token line: "NG … NN%".
HS=$(printf '%s' "$STRIPPED" | grep -aoE '[0-9]+G.*[0-9]+%' | head -1)
chk "$([ -n "$HS" ] && echo 1 || echo 0)" "host_storage token line rendered (e.g. '37G 80%') — got '${HS}'"
# branch token line: "main" (git_ahead_behind is [0,0] live -> no arrow).
BR=$(printf '%s' "$STRIPPED" | grep -aoE 'main' | head -1)
chk "$([ -n "$BR" ] && echo 1 || echo 0)" "branch token line rendered ('main')"
# The host tokens belong to the FIRST workspace (ecoray) only: within any
# single frame that carries the token line, host_load appears exactly once
# (w9 has empty tokens). Frames fluctuate (live values), so scan for one.
HL_FRAME=""
for f in "$FRAMES"/frame-*.txt; do
  if sed 's/\x1b\[[0-9;]*m//g' "$f" | grep -qaE '[0-9]{1,3}%.*[0-9]\.[0-9]G'; then HL_FRAME="$f"; break; fi
done
if [ -n "$HL_FRAME" ]; then
  NHL=$(sed 's/\x1b\[[0-9;]*m//g' "$HL_FRAME" | grep -aoE '[0-9]{1,3}%.*[0-9]\.[0-9]G' | wc -l | tr -d ' ')
  chk "$([ "$NHL" = "1" ] && echo 1 || echo 0)" "host tokens render once per sidebar (first workspace only) — $(basename "$HL_FRAME") count $NHL"
else
  chk 0 "host tokens render once (no frame carried the token line)"
fi

# --- 6. restore + preservation --------------------------------------------------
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

# --- 7. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — item 3 host-summary tokens render in the sidebar (host_load '$HL', host_storage '$HS', branch 'main') from the live snapshot, first-workspace-only; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi