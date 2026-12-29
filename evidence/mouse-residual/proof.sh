#!/usr/bin/env bash
# M3/M4 mouse-residual proof — read-only live herdr state checks + a
# client-only venule PTY capture. Modeled on evidence/mouse-parity/proof.sh
# and evidence/sidebar-detail/proof.sh. The server is NEVER restarted; the
# scratch tab is created by the script and closed by the cleanup; the
# baseline focus (workspace + pane) is recorded and restored.
#
# BASH GLUE ONLY (repo rule). The PTY proof runs under the BLOOD harness:
# harness/pty_harness stages the keys/mouse/resize and captures the raw
# session; harness/render_capture replays it into per-frame grids.
#
# Live topology (w9 = the "config" workspace on this server):
#   scratch tab "venule-m3m4-scratch" with three panes:
#     A (top-left)     cat -v + DECSET 1000/1002/1006  — mouse app
#     B (right, full)  cat -v + DECSET 1000/1002/1006  — mouse app,
#                     created with --right-click pane (right-click owner)
#     C (bottom-left)  plain shell — selection + word-selection target
#   120x30 grid: sidebar 26 cols; A (top-left) inner cols 27-71 rows 2-14;
#   B (right) inner cols 74-118 rows 2-28; C (bottom-left) inner cols 27-71
#   rows 17-28; the word line sits at row 19 cols 27-47. (Recon-measured:
#   evidence/mouse-residual frames/recon-06-120x30.txt.)
#
# Scheduled events (SGR coords are 1-based screen cells):
#   2.5-3.3   A press/drag/release      -> forwarded to the pane PTY
#   4.5       A wheel up                -> MouseReport routing (1000h)
#   6.0-6.8   B press/drag/release      -> forwarded
#   8.0-8.4   B right press/release     -> passthrough (no menu)
#   9.0       B moved                   -> forwarded (1003 host mode)
#   11.0-11.8 C press/drag/release      -> terminal selection + copy
#   14.0-14.2 C double click            -> word selection + copy + 500ms
#   17.0      ^Bd quit
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/mouse-residual"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
SOCK="$HOME/.config/herdr/herdr.sock"
ROWS=30 COLS=120; mkdir -p "$EV/frames"
api() { printf '%s\n' "$1" | timeout 5 nc -U "$SOCK" 2>/dev/null; }
server_ps() { ps -axo pid,etime,command | grep "herdr-patched server" | grep -v grep | head -1; }

# --- baseline: record the live focus (restored at the end) + server ps ---
server_ps > "$EV/server-before.txt"
api '{"id":"base-snapshot","method":"session.snapshot","params":{}}' > "$EV/snapshot-before.json" 2>/dev/null || true
BASE_WS=$(python3 -c "import json;d=json.load(open('$EV/snapshot-before.json'));print(d['result']['snapshot']['focused_workspace_id'])" 2>/dev/null || echo w9)
BASE_PANE=$(python3 -c "import json;d=json.load(open('$EV/snapshot-before.json'));print(d['result']['snapshot']['focused_pane_id'])" 2>/dev/null || echo "")
BASE_ZOOM=$(python3 -c "import json;d=json.load(open('$EV/snapshot-before.json'));print(','.join(sorted(t['tab_id'] for t in d['result']['snapshot'].get('tabs',[]) if t.get('zoomed'))))" 2>/dev/null || echo '?')
printf 'baseline ws=%s pane=%s zoom=%s\n' "$BASE_WS" "$BASE_PANE" "$BASE_ZOOM" > "$EV/baseline-focus.txt"
herdr pane list   > "$EV/panes-before.json"   || exit 2
herdr pane layout > "$EV/layout-before.json"  || exit 3
herdr tab list    > "$EV/tabs-before.json"    || exit 4

# --- setup: a fresh scratch tab in w9 with the three proof panes ---
herdr tab list > "$EV/tabs-pre.json"
jq -r '.result.tabs[] | select(.label=="venule-m3m4-scratch") | .tab_id' "$EV/tabs-pre.json" | while read -r tid; do
  [ -n "$tid" ] && herdr tab close "$tid" > /dev/null 2>&1
done
CREATE=$(herdr tab create --workspace w9 --label "venule-m3m4-scratch" --focus)
A=$(printf '%s' "$CREATE" | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['root_pane']['pane_id'])")
B=$(herdr pane split "$A" --direction right --right-click pane | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['pane']['pane_id'])")
C=$(herdr pane split "$A" --direction down | python3 -c "import json,sys;print(json.load(sys.stdin)['result']['pane']['pane_id'])")
printf 'panes A=%s B=%s C=%s\n' "$A" "$B" "$C" > "$EV/panes-created.txt"
api "{\"id\":\"txtA\",\"method\":\"pane.send_text\",\"params\":{\"pane_id\":\"$A\",\"text\":\"printf '\\\\033[?1000h\\\\033[?1002h\\\\033[?1006h'; cat -v\"}}" > /dev/null
api "{\"id\":\"keyA\",\"method\":\"pane.send_keys\",\"params\":{\"pane_id\":\"$A\",\"keys\":[\"enter\"]}}" > /dev/null
api "{\"id\":\"txtB\",\"method\":\"pane.send_text\",\"params\":{\"pane_id\":\"$B\",\"text\":\"printf '\\\\033[?1000h\\\\033[?1002h\\\\033[?1006h'; cat -v\"}}" > /dev/null
api "{\"id\":\"keyB\",\"method\":\"pane.send_keys\",\"params\":{\"pane_id\":\"$B\",\"keys\":[\"enter\"]}}" > /dev/null
api "{\"id\":\"txtC\",\"method\":\"pane.send_text\",\"params\":{\"pane_id\":\"$C\",\"text\":\"echo venule-m3m4-word-test\"}}" > /dev/null
api "{\"id\":\"keyC\",\"method\":\"pane.send_keys\",\"params\":{\"pane_id\":\"$C\",\"keys\":[\"enter\"]}}" > /dev/null
# venule renders the FOCUSED tab's surface — focus w9 + the scratch pane.
api "{\"id\":\"wsfocus\",\"method\":\"workspace.focus\",\"params\":{\"workspace_id\":\"w9\"}}" > /dev/null
api "{\"id\":\"panefocus\",\"method\":\"pane.focus\",\"params\":{\"pane_id\":\"$A\"}}" > /dev/null
sleep 1.5

# --- the proof run (120x30) ---
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 19 \
  --log "$EV/session.log" --raw "$EV/session.raw" \
  --at 0.3:resize:${COLS}x${ROWS} --at 0.6:sigwinch \
  --at 2.5:key:$'\x1b[<0;50;9M' \
  --at 2.9:key:$'\x1b[<32;53;11M' \
  --at 3.3:key:$'\x1b[<0;53;11m' \
  --at 4.5:key:$'\x1b[<64;50;9M' \
  --at 6.0:key:$'\x1b[<0;97;15M' \
  --at 6.4:key:$'\x1b[<32;100;17M' \
  --at 6.8:key:$'\x1b[<0;100;17m' \
  --at 8.0:key:$'\x1b[<2;97;15M' \
  --at 8.4:key:$'\x1b[<2;97;15m' \
  --at 9.0:key:$'\x1b[<35;96;15M' \
  --at 11.0:key:$'\x1b[<0;31;20M' \
  --at 11.4:key:$'\x1b[<32;45;20M' \
  --at 11.8:key:$'\x1b[<0;45;20m' \
  --at 14.0:key:$'\x1b[<0;36;20M' \
  --at 14.2:key:$'\x1b[<0;37;20M' \
  --at 17.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"

"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames" --prefix proof --colors=1 > "$EV/render.log" 2>&1

# --- cleanup: close the scratch tab; restore the baseline focus ---
TABS=$(herdr tab list > "$EV/tabs-mid.json"; jq -r '.result.tabs[] | select(.label=="venule-m3m4-scratch") | .tab_id' "$EV/tabs-mid.json")
: > "$EV/cleanup.txt"
for tid in $TABS; do
  herdr tab close "$tid" > /dev/null 2>&1 && echo "closed $tid" >> "$EV/cleanup.txt"
done
api "{\"id\":\"post-ws\",\"method\":\"workspace.focus\",\"params\":{\"workspace_id\":\"$BASE_WS\"}}" > "$EV/post-focus.txt"
[ -n "$BASE_PANE" ] && api "{\"id\":\"post-pane\",\"method\":\"pane.focus\",\"params\":{\"pane_id\":\"$BASE_PANE\"}}" >> "$EV/post-focus.txt"
herdr api snapshot > "$EV/snapshot-after.json" 2>/dev/null || true

# --- post state ---
server_ps > "$EV/server-after.txt"
herdr pane list   > "$EV/panes-after.json"   || exit 6
herdr pane layout > "$EV/layout-after.json"  || exit 6
herdr tab list    > "$EV/tabs-after.json"    || exit 7

printf 'harness=%s\n' "$HRC"
printf 'server before: '; cat "$EV/server-before.txt"
printf 'server after:  '; cat "$EV/server-after.txt"
printf 'leaked venule clients: '; pgrep -fl "m3m4-mouse/client/client" | grep -v pgrep | wc -l | tr -d ' '
printf 'captured frames: '; find "$EV/frames" -name 'proof-*.txt' | wc -l | tr -d ' '
bash "$EV/checks.sh" "$EV"