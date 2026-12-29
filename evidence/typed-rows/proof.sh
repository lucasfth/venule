#!/usr/bin/env bash
# S3 typed-rows proof: client.sidebar SelectableRow wired into real
# selection — workspace-row vs pane-row selection behave differently.
# Read-only live herdr state checks + client-only venule PTY capture
# (model: evidence/sidebar-detail/proof.sh). The server is NEVER
# restarted; pane/workspace lists are read-only; focus is restored at
# the end (run R); zoom is never touched.
#
# The live sidebar is in AGENT-PANEL mode (P10/UG17: the snapshot
# carries the agent projection), so the runs are:
#   L — no clicks: capture the layout, locate the typed rows.
#   P — click an agent row: PANE-ROW selection — the row renders the
#       ">" marker and pane.focus activates it (focused_pane_id
#       changes — panes-after-pane.json vs panes-before.json).
#   N — keyboard WORKSPACE-row selection (navigate mode: prefix+w, then
#       up/down/up — the typed workspace cursor; herdr's
#       navigate_workspace_id == selected_workspace_id semantics):
#       workspace.focus fires per preview move; the final state is w6
#       (workspaces-after-nav.json). The preview column marks the
#       selected workspace row ("▸" + reverse video — overlays.blood
#       navigate_lines:71-78), distinct from the pane-row ">" marker.
#   R — restore: prefix+w then down — the typed workspace cursor moves
#       back to w9 and the live focus follows (focused_workspace_id=w9
#       + focused_pane_id=w9:p12Y restored).
# Workspace-ENTRY click selection (the workspace-grouped sidebar mode,
# rendered when the snapshot carries no agents) is proven by the unit
# regression tests in client/sidebar.blood (selectable_rows assembly,
# the typed hit map, selection_bg entry vs ">" pane-row rendering, and
# the shared dispatch in client/main.blood — the same handler the pane
# click exercises live).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/typed-rows"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=120; SB=26  # the sidebar column width (ui.sidebar_width default)
mkdir -p "$EV/frames"
rm -rf "$EV/layout-frames" "$EV/frames"
herdr pane list > "$EV/panes-before.json" || exit 2
herdr workspace list > "$EV/workspaces-before.json" || exit 2

strip() { sed -e 's/\x1b\[[0-9;]*m//g' "$1"; }
sidebar_col() { strip "$1" | cut -c1-"$SB"; }
# The last frame carrying the sidebar (top border "venule · agents") —
# robust against the server-side omni popup covering the view.
sidebar_frame_last() {
  local best=""
  for f in "$1"/frame-*-"${COLS}x${ROWS}".txt; do
    [ -f "$f" ] || continue
    if grep -q "venule · agents" "$f"; then best="$f"; fi
  done
  echo "$best"
}
# SGR mouse press+release at column 6 (inside the sidebar column),
# 1-based row $1 (SGR 1006 -> parse_stream -> KIND_DOWN + BUTTON_LEFT).
mouse() { printf '\x1b[<0;6;%dM\x1b[<0;6;%dm' "$1" "$1"; }
# esc closes a server-side popup (e.g. the Herdr Omni picker) that would
# otherwise swallow mouse/keys (main.blood popup gates); harmless when no
# popup is open (no terminal-mode binding).
ESC=$'\x1b'

# --- Run L: layout capture (no clicks). ---
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/layout-session.log" --raw "$EV/layout-session.raw" \
  --at 0.8:key:"$ESC" -- "$CLIENT" > "$EV/layout-stdout.txt" 2>&1
"$RENDER" --raw "$EV/layout-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/layout-frames" --prefix frame --colors=1 > "$EV/layout-render.log" 2>&1
LF=$(sidebar_frame_last "$EV/layout-frames")
[ -n "$LF" ] || { echo "typed-rows: no layout frame captured"; exit 3; }
sidebar_col "$LF" > "$EV/layout-sidebar.txt"
# 0-based screen rows (grep -n is 1-based) of the typed targets:
# the agent-panel header row and the agent rows. The agent panel renders
# ONLY agents (P10/UG17); its rows sit between the "agents" header and
# the next machine header ("── "). The status icon varies with the
# agent state (●/○/...), so rows are located structurally, not by icon.
sidebar_col "$LF" > "$EV/layout-sidebar.txt"
AGSHDR=$(($(sidebar_col "$LF" | grep -n "^│.*agents" | head -1 | cut -d: -f1) - 1))
# Agent-row region: lines after the header up to the next machine header.
AGENT_ROWS=$(sidebar_col "$LF" | awk -v h="$AGSHDR" 'NR > h+1 && /^│/ { if ($0 ~ /──/) exit; t=$0; gsub(/│/,"",t); gsub(/ /,"",t); if (length(t) > 0) print NR-1 }')
AGENT1=$(echo "$AGENT_ROWS" | head -1)
AGENT2=$(echo "$AGENT_ROWS" | sed -n '2p')
HUGROW=$(($(sidebar_col "$LF" | grep -n "huginn" | head -1 | cut -d: -f1) - 1))
printf 'layout rows (0-based): agents-hdr=%s agent-rows=[%s] huginn-row=%s\n' "$AGSHDR" "$(echo $AGENT_ROWS | tr '\n' ' ')" "$HUGROW"
[ -n "$AGSHDR" ] && [ "$AGSHDR" -ge 1 ] && [ -n "$AGENT1" ] && [ "$AGENT1" -gt "$AGSHDR" ] \
  || { echo "typed-rows: layout parse failed"; sed -n '1,12p' "$EV/layout-sidebar.txt"; exit 4; }
# Prefer the second agent row (a different pane — the click moves the
# focus); fall back to the first (idempotent — the typed-dispatch note
# is the evidence).
CLICKROW=$AGENT1
if [ -n "$AGENT2" ] && [ "$AGENT2" -ge 0 ]; then CLICKROW=$AGENT2; fi

# --- Run P: pane/agent-row click. ---
MP=$(mouse "$((CLICKROW + 1))")
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/pane-session.log" --raw "$EV/pane-session.raw" \
  --at 0.8:key:"$ESC" --at 2.5:key:"$MP" -- "$CLIENT" > "$EV/pane-stdout.txt" 2>&1
"$RENDER" --raw "$EV/pane-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix pane-frame --colors=1 > "$EV/pane-render.log" 2>&1
herdr pane list > "$EV/panes-after-pane.json" || exit 5

# --- Run N: keyboard workspace-row selection (navigate mode). ---
MN1=$'\x02w'   # prefix+w — enter navigate (workspace_picker)
MUP=$'\x1b[A'  # up — the typed workspace cursor
MDN=$'\x1b[B'  # down
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/nav-session.log" --raw "$EV/nav-session.raw" \
  --at 0.8:key:"$ESC" --at 2.0:key:"$MN1" --at 3.0:key:"$MUP" --at 4.0:key:"$MDN" --at 5.0:key:"$MUP" \
  -- "$CLIENT" > "$EV/nav-stdout.txt" 2>&1
"$RENDER" --raw "$EV/nav-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix nav-frame --colors=1 > "$EV/nav-render.log" 2>&1
herdr workspace list > "$EV/workspaces-after-nav.json" || exit 6
herdr pane list > "$EV/panes-after-nav.json" || exit 6

# --- Run R: restore (navigate down back to w9; live focus follows). ---
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 8 \
  --log "$EV/restore-session.log" --raw "$EV/restore-session.raw" \
  --at 0.8:key:"$ESC" --at 2.0:key:"$MN1" --at 3.5:key:"$MDN" -- "$CLIENT" > "$EV/restore-stdout.txt" 2>&1
"$RENDER" --raw "$EV/restore-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix restore-frame --colors=1 > "$EV/restore-render.log" 2>&1
herdr pane list > "$EV/panes-after.json" || exit 7
herdr workspace list > "$EV/workspaces-after.json" || exit 7

# --- Verification (fail loudly; the evidence is the frames + JSON). ---
fail=0
chk() { if [ "$2" = "$3" ]; then printf 'PASS %s: %s\n' "$1" "$4"; else printf 'FAIL %s: expected %s got %s\n' "$1" "$3" "$2"; fail=1; fi; }
fp() { jq -r '.result.panes[] | select(.focused) | .pane_id' "$1" 2>/dev/null | head -1; }
fw() { jq -r '.result.workspaces[] | select(.focused) | .workspace_id' "$1" 2>/dev/null | head -1; }
chk "before-focus-pane" "$(fp "$EV/panes-before.json")" "w9:p12Y" "original pane focus is w9:p12Y"
chk "before-focus-ws" "$(fw "$EV/workspaces-before.json")" "w9" "original workspace focus is w9"
fp2=$(fp "$EV/panes-after-pane.json")
printf 'INFO pane-row click: focused pane before=%s after=%s (click row %s)\n' "$(fp "$EV/panes-before.json")" "$fp2" "$CLICKROW"
# The typed pane-row dispatch is proven by the status note it produces
# ("focus <pane_id> (row)" — ONLY the row-click handler emits it) and by
# the ">" pane-row selection marker in the captured frames.
PANE_NOTES=$(for f in "$EV"/frames/pane-frame-*-"${COLS}x${ROWS}".txt; do strip "$f"; done | grep "focus " | grep "(row)" | head -1)
if [ -n "$PANE_NOTES" ]; then printf 'PASS pane-row-dispatch: %s\n' "$PANE_NOTES"; else printf 'FAIL pane-row-dispatch: no typed-dispatch note in the pane frames\n'; fail=1; fi
PANE_MARK=$(for f in "$EV"/frames/pane-frame-*-"${COLS}x${ROWS}".txt; do sidebar_col "$f"; done | grep ">" | head -1)
if [ -n "$PANE_MARK" ]; then printf 'PASS pane-row-marker: %s\n' "$PANE_MARK"; else printf 'FAIL pane-row-marker: no ">" agent-row marker in the pane frames\n'; fail=1; fi
chk "ws-row-activation" "$(fw "$EV/workspaces-after-nav.json")" "w6" "workspace-row keyboard selection activated w6"
chk "restore-focus-pane" "$(fp "$EV/panes-after.json")" "w9:p12Y" "restore re-focused w9:p12Y"
chk "restore-focus-ws" "$(fw "$EV/workspaces-after.json")" "w9" "restore re-focused w9"
# Frame evidence — the two selection behaviors differ:
#  * pane-row selection marks the agent row (">" + the pane.focus note),
#  * workspace-row selection marks the workspace row (navigate preview
#    "▸" + the workspace activation) — different rows, markers, effects.
NVHIT=$(for f in "$EV"/frames/nav-frame-*-"${COLS}x${ROWS}".txt; do strip "$f"; done | grep "ecoray" | grep "▸" | head -1)
if [ -n "$NVHIT" ]; then printf 'PASS ws-row-frame: ecoray workspace row carries the navigate "▸" marker\n'; else printf 'FAIL ws-row-frame: no "▸" ecoray marker in the nav frames\n'; fail=1; fi
printf 'captured frames: '; find "$EV/frames" "$EV/layout-frames" -name '*frame*.txt' 2>/dev/null | wc -l
exit $fail