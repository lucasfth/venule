#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/notification/proof.sh — P6i ITEM 5 (SemanticNotification card).
#
# The gap (audit): herdr's server pushes SemanticNotification frames (wire
# tag 14, src/protocol/wire.rs) to client-shell connections; the client
# queues them (src/client/shell/notification_policy.rs, MAX_QUEUED=8),
# shows them for a per-kind duration, and floats a notification card over the
# buffer (src/client/shell/notifications.rs render_notification_card) or fires
# an OS desktop notification, per the toast-delivery setting. venule parsed
# tag 14 nowhere and rendered no card.
#
# P6i item 5: endpoint.blood parses tag 14 (kind/title/body + the
# sound/agent/workspace/tab/pane/position options; position None ->
# BottomRight), queues with the 8-cap (oldest evicted) and ticks the
# per-kind durations (NeedsAttention 8s / Finished 5s / UpdateInstalled 3s /
# Custom 5s at 30 ticks/s). overlays.blood renders the herdr-style card
# (dim border, kind-colored status dot, bold title, dim body) anchored by
# notification_position. main.blood wires --toast <system|tui|off>: "system"
# fires clipboard.osascript_notify once, "tui" composites the card over the
# live view, "off" drops at arrival.
#
# This proof runs the real client with --toast tui against the live server,
# fires `herdr notification show` mid-run, and verifies the server reports
# shown:true AND the card (status dot + title + body) is composited into the
# replayed frames. The unit tests (endpoint.blood tag-14 parse / queue-cap
# eviction / tick promotion; overlays.blood card render / position anchor)
# prove the parse + queue + render logic; this proves the live end-to-end path.
#
# BASH glue (NOT Python — Lucas's directive). The PTY proof runs under the
# Blood harness. `herdr notification show` and venule --toast tui are
# READ-ONLY against the server state (a notification message + a client-side
# card); neither creates a scratch tab. The live config is never modified
# (--toast overrides the setting for this run only).
#
# NOTE: the card is a POSITIONED overlay (CSI row;col H). harness/render_capture's
# VT honors positioned moves (P6i commit 061bcb1), so the card lands in the
# replayed frames at its BottomRight anchor.
#
# Usage: bash evidence/p6i/notification/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/notification"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=34
COLS=100
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"
NOTIF_TITLE="P6i NOTIFY PROOF"
NOTIF_BODY="notification card body"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt" "$EV/notif-result.json"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P6i ITEM 5 SEMANTIC-NOTIFICATION CARD PROOF ==="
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

# --- 2. the PTY run (venule --toast tui + a live notification) ----------------
log ""
log "--- PTY run (venule --toast tui + herdr notification show) ---"
# Fire the notification at t=5 (venule is connected by ~t=4). The card shows
# for its per-kind duration (~5s), well inside the 12s window; detach at t=11.
( sleep 5; herdr notification show "$NOTIF_TITLE" --body "$NOTIF_BODY" > "$EV/notif-result.json" 2>&1 ) &
NOTIF_BG=$!
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
  --log "$LOG" --raw "$RAW" \
  --at 11.0:key:$'\x02d' \
  -- "$CLIENT" --toast tui > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
wait "$NOTIF_BG" 2>/dev/null
NOTIF_JSON=$(cat "$EV/notif-result.json" 2>/dev/null)
log "  notification result: $NOTIF_JSON"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"
if printf '%s' "$NOTIF_JSON" | grep -qa '"shown":true'; then chk 1 "server reported the notification shown (shown:true)"; else chk 0 "server reported the notification shown (shown:true)"; fi

# --- 3. frame replay (Blood harness) -----------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 4. frame content checks --------------------------------------------------
log ""
log "--- frame content checks (the notification card) ---"
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
NT=$(printf '%s' "$STRIPPED" | grep -c "$NOTIF_TITLE")
NB=$(printf '%s' "$STRIPPED" | grep -c "$NOTIF_BODY")
ND=$(printf '%s' "$STRIPPED" | grep -c "● $NOTIF_TITLE")
log "  frames carrying title=$NT body=$NB dot+title=$ND"
if [ "$NT" -ge 1 ]; then chk 1 "notification card TITLE rendered ('$NOTIF_TITLE' in $NT frames)"; else chk 0 "notification card TITLE rendered"; fi
if [ "$NB" -ge 1 ]; then chk 1 "notification card BODY rendered ('$NOTIF_BODY' in $NB frames)"; else chk 0 "notification card BODY rendered"; fi
if [ "$ND" -ge 1 ]; then chk 1 "card status dot + title rendered (● $NOTIF_TITLE) — herdr card structure"; else chk 0 "card status dot + title rendered (● $NOTIF_TITLE)"; fi
# The card must NOT have been dropped (delivery "tui" composites, not "off").
if [ "$NT" -ge 1 ]; then chk 1 "delivery mode 'tui' composited the card (not dropped)"; else chk 0 "delivery mode 'tui' composited the card (not dropped)"; fi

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
  log "RESULT: PASS — item 5 SemanticNotification card works: the server pushed tag 14 (shown:true), venule parsed it and composited the herdr-style card (● $NOTIF_TITLE / $NOTIF_BODY) over the live view in $NT frames; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi