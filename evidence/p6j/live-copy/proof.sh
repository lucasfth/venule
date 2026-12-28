#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6j/live-copy/proof.sh — P6j ITEM 2 (live scrollback during copy
# mode).
#
# The gap (DESIGN-p6b-copy-mode.md deferral): venule's copy mode froze the
# scrollback at entry — a one-shot `pane.read source=recent` snapshot that
# never refreshed, so a running build/agent/loop was invisible while reading
# history. herdr #3812: "Copy mode stays active while output continues" —
# herdr's copy view IS the live surface.
#
# herdr grounding (live-server verified on the w9 probe pane, 2026-10-17):
#   - pane.get revision is the terminal content-revision counter
#     (herdr-src src/app/creation.rs:364 `revision: terminal.revision`; the
#     same counter backs PaneSurfacePane.content_revision).
#   - herdr's copy surface has TWO scroll positions, both re-verified live:
#       * offset_from_bottom == 0  -> the view TRACKS the live output
#         (TRK-320/321 -> TRK-325/326 while offset stays 0, max 102->107);
#       * offset_from_bottom >  0  -> new output RE-PINS: offset += new lines
#         and max += new lines while the visible content stands
#         (offset 8->13 / max 31->36, same lines visible).
#
# P6j implementation (client/main.blood copy-mode poller + client/api.blood
# pane_get_revision): while copy mode is active, every 3rd tick (~100ms) the
# client polls pane.get revision; when it moved, it re-reads the 1000-line
# snapshot and re-applies it with herdr-equivalent position semantics:
#   - cursor AND viewport at the bottom (the entry state, or after G) ->
#     follow the new bottom (herdr offset-0 tracking);
#   - anything else (scrolled/jumped up, or cursor moved up inside the view)
#     -> keep the window position by index (herdr re-pin; exact while the
#     1000-line window evicts nothing — UG19's cap is the documented
#     divergence, DESIGN-p6j §3).
#
# This proof runs the real client under the Blood PTY harness against a
# scratch pane producing timed output. TWO runs:
#   RUN A (tracking): enter copy mode while a loop emits LIVE-1..60 and stay
#     at the bottom. The copy view must follow the live output: the last
#     copy frame's LIVE window must be strictly newer than the first's
#     (max advances, min advances — the window slides). A frozen (pre-P6j)
#     copy view keeps one window forever.
#   RUN B (re-pin): clear the scrollback (ESC[3J — verified live to drop
#     226 scrollback lines to 2), enter copy mode, then `g` to the top while
#     a PIN-1..80 loop keeps emitting. The top window must STAND (herdr
#     re-pin semantics: no newer PIN numbers slide into view) even though
#     the loop keeps producing; then `G` back to the bottom must show the
#     newer content (proving the output really continued during the pin).
#
# The client renders 24x80 under the harness (host.blood size_rows_cols
# 24x80 ioctl fallback — the item-3 frames are 80x24), so the copy window
# is 22 content rows (rows-2). Timing below is sized for that.
#
# BASH glue (NOT Python — Lucas's directive). The scratch tab is closed and
# the pre-run focus restored over the API; pane.list 8=8, identical pane_id
# sets, server pid unchanged.
#
# Usage: bash evidence/p6j/live-copy/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6j/live-copy"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=30
COLS=100
SOCK="$HOME/.config/herdr/herdr.sock"

rm -rf "$EV/frames-a" "$EV/frames-b" "$EV/frames-a.log" "$EV/frames-b.log"
mkdir -p "$EV/frames-a" "$EV/frames-b"
rm -f "$EV"/session-a.log "$EV"/session-a.raw "$EV"/session-b.log "$EV"/session-b.raw \
      "$EV"/stdout-a.txt "$EV"/stdout-b.txt "$EV"/proof-log.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$EV/proof-log.txt"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

# copy-mode frame files (status bar carries "[COPY]"), in replay order.
copy_frames() {
  local f
  for f in $(ls "$1"/frame-*.txt 2>/dev/null | sort -V); do
    if grep -qF '[COPY]' "$f"; then printf '%s\n' "$f"; fi
  done
}
# min/max of the "MARK-<n>" numbers inside one frame (empty -> caller default).
marker_max() { grep -oE "$2-[0-9]+" "$1" 2>/dev/null | sed "s/^$2-//" | sort -n | tail -1; }
marker_min() { grep -oE "$2-[0-9]+" "$1" 2>/dev/null | sed "s/^$2-//" | sort -n | head -1; }
# true when the frame contains exactly MARK-<n> (not MARK-<n>d...): word-bounded.
has_marker() { grep -qE "(^|[^0-9])$2-$3([^0-9]|$)" "$1" 2>/dev/null && echo 1 || echo 0; }

log "=== P6j ITEM 2 LIVE SCROLLBACK DURING COPY MODE PROOF ==="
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

# --- 2. the scratch tab (focus:true — the disposable output target) -----------
log ""
log "--- scratch tab ---"
CREATE_OUT=$(herdr tab create --label venule-p6j-live --focus 2>/dev/null)
TAB_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"tab_id":"[^"]*"' | head -1 | sed 's/"tab_id":"//; s/"$//')
PANE_ID=$(printf '%s' "$CREATE_OUT" | grep -o '"pane_id":"[^"]*"' | head -1 | sed 's/"pane_id":"//; s/"$//')
log "  scratch tab=$TAB_ID pane=$PANE_ID"
chk "$([ -n "$TAB_ID" ] && [ -n "$PANE_ID" ] && echo 1 || echo 0)" "scratch tab created"
# Pre-warm: a fresh scratch tab's zsh needs ~2-3s to start (the documented
# zsh-startup race, PROGRESS.md P6a). Sleep so zsh is ready BEFORE the client
# starts feeding keys.
sleep 3

# --- 3. RUN A — bottom tracking: the copy view follows live output -----------
# t=4 starts a 60-line loop (0.12s/line -> ends t=11.2); t=6.5/6.9 enters
# copy mode at the bottom (prefix+b, [); the loop keeps emitting; t=11.4 q
# leaves copy mode; t=12.0 prefix+d quits.
log ""
log "--- RUN A (tracking): PTY harness ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 13.5 \
  --log "$EV/session-a.log" --raw "$EV/session-a.raw" \
  --at 4.0:key:$'for i in {1..60}; do echo LIVE-$i; sleep 0.12; done\r' \
  --at 6.5:key:$'\x02' \
  --at 6.9:key:'[' \
  --at 11.4:key:'q' \
  --at 12.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout-a.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "RUN A pty_harness exited 0 (client quit via prefix+d)"

log "--- RUN A frame replay ---"
"$RENDER" --raw "$EV/session-a.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-a" --prefix frame --colors=1 > "$EV/frames-a.log" 2>&1
CF_A=$(copy_frames "$EV/frames-a")
NC_A=$(printf '%s\n' "$CF_A" | grep -c '.')
log "  copy-mode frames: $NC_A"
chk "$([ "$NC_A" -ge 4 ] && echo 1 || echo 0)" "RUN A: at least 4 copy-mode frames (view was live during output)"

if [ "$NC_A" -ge 2 ]; then
  FIRST_A=$(printf '%s\n' "$CF_A" | head -1)
  LAST_A=$(printf '%s\n' "$CF_A" | tail -1)
  FMAX=$(marker_max "$FIRST_A" LIVE); FMIN=$(marker_min "$FIRST_A" LIVE)
  LMAX=$(marker_max "$LAST_A" LIVE);  LMIN=$(marker_min "$LAST_A" LIVE)
  log "  first copy frame LIVE window: ${FMIN:-?}..${FMAX:-?}   last: ${LMIN:-?}..${LMAX:-?}"
  chk "$([ -n "$LMAX" ] && [ -n "$FMAX" ] && [ "$LMAX" -ge $((FMAX + 8)) ] && echo 1 || echo 0)" \
    "RUN A: copy view followed the live output (max LIVE advanced >= 8 while in copy mode)"
  chk "$([ -n "$LMIN" ] && [ -n "$FMIN" ] && [ "$LMIN" -gt "$FMIN" ] && echo 1 || echo 0)" \
    "RUN A: the visible window slid to newer content (min LIVE advanced)"
else
  chk 0 "RUN A: copy frames present for first/last comparison"
fi

# --- 4. RUN B — re-pin: the copy view holds its window while output continues --
# Let zsh settle after RUN A's loop, then a fresh client on the same tab.
sleep 2
# t=2.5 clears the scrollback (ESC[2J+ESC[3J — verified live: 226 -> 2 lines);
# t=4 starts the PIN-1..80 loop (ends t=13.6); t=8.5/8.9 enters copy mode at
# the bottom; t=11.0 `g` jumps to the top (pin); t=12.6 `G` jumps back to the
# bottom; t=13.8 q; t=14.4 prefix+d quits.
log ""
log "--- RUN B (re-pin): PTY harness ---"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 16 \
  --log "$EV/session-b.log" --raw "$EV/session-b.raw" \
  --at 2.5:key:$'clear\r' \
  --at 4.0:key:$'for i in {1..80}; do echo PIN-$i; sleep 0.12; done\r' \
  --at 8.5:key:$'\x02' \
  --at 8.9:key:'[' \
  --at 11.0:key:'g' \
  --at 12.6:key:'G' \
  --at 13.8:key:'q' \
  --at 14.4:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout-b.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "RUN B pty_harness exited 0 (client quit via prefix+d)"

log "--- RUN B frame replay ---"
"$RENDER" --raw "$EV/session-b.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-b" --prefix frame --colors=1 > "$EV/frames-b.log" 2>&1
CF_B=$(copy_frames "$EV/frames-b")
NC_B=$(printf '%s\n' "$CF_B" | grep -c '.')
log "  copy-mode frames: $NC_B"
chk "$([ "$NC_B" -ge 6 ] && echo 1 || echo 0)" "RUN B: at least 6 copy-mode frames"

if [ "$NC_B" -ge 2 ]; then
  # Classify copy frames in order: a TOP-PINNED frame shows the buffer top
  # (contains PIN-1) with the window bottom <= 30; a TRACKING frame before it
  # must have reached max >= 45 (the view was live before `g`).
  FIRST_PINNED=""; LAST_PINNED=""; TRACK_LIVE=0
  for f in $CF_B; do
    MX=$(marker_max "$f" PIN)
    H1=$(has_marker "$f" PIN 1)
    if [ "$H1" = "1" ] && [ -n "$MX" ] && [ "$MX" -le 30 ]; then
      if [ -z "$FIRST_PINNED" ]; then FIRST_PINNED="$f"; fi
      LAST_PINNED="$f"
    elif [ -z "$FIRST_PINNED" ] && [ -n "$MX" ] && [ "$MX" -ge 45 ]; then
      TRACK_LIVE=1
    fi
  done
  chk "$([ -n "$FIRST_PINNED" ] && echo 1 || echo 0)" \
    "RUN B: a top-pinned copy frame exists after 'g' (window at buffer top, contains PIN-1)"
  chk "$([ "$TRACK_LIVE" = "1" ] && echo 1 || echo 0)" \
    "RUN B: tracking was live before 'g' (a pre-pin copy frame reached PIN >= 45)"
  if [ -n "$LAST_PINNED" ]; then
    PMX=$(marker_max "$LAST_PINNED" PIN)
    log "  last top-pinned frame max PIN: $PMX (window stands while PIN-1..80 keeps emitting)"
    chk "$([ -n "$PMX" ] && [ "$PMX" -le 30 ] && echo 1 || echo 0)" \
      "RUN B: the pinned window held (max PIN <= 30 — newer output did NOT slide in)"
  else
    chk 0 "RUN B: last top-pinned frame held its window"
  fi
  LAST_B=$(printf '%s\n' "$CF_B" | tail -1)
  BMX=$(marker_max "$LAST_B" PIN)
  log "  final copy frame max PIN: ${BMX:-?} (after 'G' — the loop kept emitting during the pin)"
  chk "$([ -n "$BMX" ] && [ "$BMX" -ge 55 ] && echo 1 || echo 0)" \
    "RUN B: after 'G' the view shows the newer content (max PIN >= 55 — output continued during the pin)"
fi

# --- 5. restore + preservation --------------------------------------------------
log ""
log "--- restore + preservation ---"
printf '{"id":"p6j-live-copy-restore","method":"pane.focus","params":{"pane_id":"%s"}}\n' "$FOCUS_BEFORE" | nc -U "$SOCK" > "$EV/focus-restore.json" 2>/dev/null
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
LEAKS=$(grep -c 'venule-p6j-live' "$EV/pane-list-after.json" 2>/dev/null || true)
log "  panes=$N_AFTER focus=$FOCUS_AFTER server_pid=$SRV_PID_AFTER label-leaks=$LEAKS"
chk "$([ "$N_BEFORE" = "$N_AFTER" ] && [ "$N_BEFORE" = "8" ] && echo 1 || echo 0)" "pane count 8=8 ($N_BEFORE -> $N_AFTER)"
chk "$([ "$PANES_BEFORE" = "$PANES_AFTER" ] && echo 1 || echo 0)" "identical pane_id sets"
chk "$([ "$FOCUS_BEFORE" = "$FOCUS_AFTER" ] && echo 1 || echo 0)" "focus preserved ($FOCUS_BEFORE -> $FOCUS_AFTER)"
chk "$([ "$SRV_PID_BEFORE" = "$SRV_PID_AFTER" ] && echo 1 || echo 0)" "server never restarted (pid $SRV_PID_BEFORE -> $SRV_PID_AFTER)"
chk "$([ "$LEAKS" = "0" ] && echo 1 || echo 0)" "zero scratch leaks (no venule-p6j-live label)"

# --- 6. verdict ------------------------------------------------------------------
log ""
if [ "$FAILS" = "0" ]; then
  log "RESULT: PASS — item 2 proven: the copy view updates live during copy mode (RUN A: the window follows the live output) and holds a scrolled window while output continues (RUN B: herdr re-pin semantics), with preservation intact."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi