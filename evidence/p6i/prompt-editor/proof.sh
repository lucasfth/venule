#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# evidence/p6i/prompt-editor/proof.sh — P6i ITEM 4b (prompt-editor key table).
#
# The gap (audit): herdr's text-editor key table (src/client/shell/
# text_editor.rs handle_key) gives its line prompts (rename, copy-search)
# emacs-style editing — ctrl+a/ctrl+e home/end, ctrl+b/ctrl+f move, ctrl+k/
# ctrl+u/ctrl+w/alt+bs kills, ctrl+y yank, alt+b/alt+f word motion — with a
# visible cursor. venule's prompts were APPEND-ONLY text boxes: typing always
# appended and there was no cursor, so ctrl+a / insert-at-cursor were impossible.
#
# P6i item 4b mirrors the herdr table client-side: render.blood gains
# pe_render_cursor (a "_" cursor glyph at the codepoint position) and
# prompt_edit_apply (the full key table with a single-entry kill ring); the
# rename + copy-search prompts in main.blood route through them and carry a
# cursor column.
#
# This proof opens the copy-search prompt ("/"), types "abc" (append), presses
# ctrl+a (home — the cursor must jump to the FRONT), then types "X". Insert-at-
# cursor yields "/X_abc" (X before abc, cursor after X); an append-only box
# would instead yield "/abcX_". The proof asserts the former and the absence
# of the latter. The unit tests (render.blood: prompt_edit_apply movement /
# kill / yank / insert-at-cursor) prove the table; this proves the live prompt.
#
# BASH glue (NOT Python — Lucas's directive). The PTY proof runs under the
# Blood harness. Copy-search is READ-ONLY against the server (a client-side
# scrollback query); it creates no scratch tab. The live config is never
# modified.
#
# Usage: bash evidence/p6i/prompt-editor/proof.sh   (run from the repo root)
# ---------------------------------------------------------------------------
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
EV="$REPO/evidence/p6i/prompt-editor"
HARNESS="$REPO/harness/pty_harness"
RENDER="$REPO/harness/render_capture"
CLIENT="$REPO/client/client"
ROWS=34
COLS=100
LOG="$EV/session.log"
RAW="$EV/session.raw"
FRAMES="$EV/frames"
LOGF="$EV/proof-log.txt"

mkdir -p "$FRAMES"
rm -f "$LOG" "$RAW" "$LOGF" "$EV/stdout.txt"
rm -f "$FRAMES"/frame-*.txt "$FRAMES"/manifest.txt 2>/dev/null
FAILS=0
log() { printf '%s\n' "$*" | tee -a "$LOGF"; }
chk() {
  if [ "$1" = "1" ]; then log "  ok   — $2"; else log "  FAIL — $2"; FAILS=$((FAILS + 1)); fi
}

log "=== P6i ITEM 4b PROMPT-EDITOR KEY TABLE PROOF ==="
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

# --- 2. the PTY run (copy-search prompt editing, read-only) -------------------
log ""
log "--- PTY run (venule copy-search prompt under the Blood harness) ---"
# prefix -> [ (copy mode) -> / (open forward search) -> abc (type) ->
# ctrl+a (home) -> X (insert at cursor) -> esc (cancel) -> q (exit copy) ->
# prefix+d (detach). The "_" in the rendered prompt is the cursor glyph.
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 11 \
  --log "$LOG" --raw "$RAW" \
  --at 4.0:key:$'\x02' --at 4.3:key:'[' --at 4.6:key:'/' --at 4.9:key:'abc' \
  --at 5.2:key:$'\x01' --at 5.5:key:'X' \
  --at 8.0:key:$'\x1b' --at 8.3:key:'q' --at 8.6:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?
log "  harness exit=$HRC"
chk "$([ $HRC = 0 ] && echo 1 || echo 0)" "pty_harness exited 0 (client quit via prefix+d)"

# --- 3. frame replay (Blood harness) -----------------------------------------
log ""
log "--- frame replay (harness/render_capture) ---"
"$RENDER" --raw "$RAW" --rows "$ROWS" --cols "$COLS" --out "$FRAMES" --prefix frame --colors=1 > "$EV/frames.log" 2>&1
NF=$(ls "$FRAMES" 2>/dev/null | grep -c '^frame-')
log "  frames captured: $NF"
chk "$([ "$NF" -ge 1 ] && echo 1 || echo 0)" "at least 1 frame replayed"

# --- 4. frame content checks --------------------------------------------------
log ""
log "--- frame content checks ---"
STRIPPED=$(cat "$FRAMES"/frame-*.txt 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g')
# The search prompt is live (the [COPY] ... enter search status).
PROMPTS=$(printf '%s' "$STRIPPED" | grep -oaE '\[COPY\] [/?][^·]*enter search' | sort -u)
log "  search-prompt renderings seen:"
printf '%s\n' "$PROMPTS" | sed 's/^/    /' | tee -a "$LOGF"
if printf '%s' "$STRIPPED" | grep -qa 'enter search'; then chk 1 "copy-search prompt active ([COPY] ... enter search)"; else chk 0 "copy-search prompt active"; fi
# ctrl+a moved the cursor to the FRONT: "/_abc" (cursor glyph before "abc").
if printf '%s' "$STRIPPED" | grep -qa '/_abc'; then chk 1 "ctrl+a moved the cursor to the front (/_abc)"; else chk 0 "ctrl+a moved the cursor to the front (/_abc)"; fi
# Typing appended first: "/abc_" (cursor at end after typing abc).
if printf '%s' "$STRIPPED" | grep -qa '/abc_'; then chk 1 "typed text rendered with trailing cursor (/abc_)"; else chk 0 "typed text rendered with trailing cursor (/abc_)"; fi
# Insert-at-cursor: "/X_abc" (X inserted at the FRONT, cursor after X).
if printf '%s' "$STRIPPED" | grep -qa '/X_abc'; then chk 1 "X inserted AT CURSOR after ctrl+a (/X_abc)"; else chk 0 "X inserted AT CURSOR after ctrl+a (/X_abc)"; fi
# Append-only would render "/abcX_" (X after abc, cursor at end) — must be ABSENT.
if printf '%s' "$STRIPPED" | grep -qa '/abcX_'; then chk 0 "append-only form /abcX_ is ABSENT (not an append-only box)"; else chk 1 "append-only form /abcX_ is ABSENT (not an append-only box)"; fi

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
  log "RESULT: PASS — item 4b prompt-editor key table works: ctrl+a homes the cursor (/_abc), X inserts AT the cursor (/X_abc), and the append-only form (/abcX_) is absent; preservation holds."
  exit 0
else
  log "RESULT: FAIL — $FAILS check(s) red."
  exit 1
fi