#!/usr/bin/env bash
# Audit residual R2 PTY proof: the REAL venule client emits kitty graphics
# (upload + placement + exit cleanup) against the live herdr server.
# Modeled on evidence/sidebar-detail/proof.sh.
#
# Sequence: record server baseline -> setup (focused scratch tab + 1x1 RGBA
# kitty image) -> run the client under the PTY harness (prefix+d quit at 8s
# so the exit cleanup runs) -> grep the raw capture for the APC sequences ->
# cleanup (focus restore + tab close) -> record the after state.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"; EV="$ROOT/evidence/residuals2/r2-pty"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=120; mkdir -p "$EV/frames"
cd "$ROOT/client"

herdr pane list > "$EV/panes-before.json" || exit 2
herdr pane layout > "$EV/layout-before.json" || exit 2
printf 'before '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-before.json" | tr '\n' ' '; echo

# 1. setup: focused scratch tab + the image (the p6j canonical shape).
~/.blood/bin/blood run client.r2_setup > "$EV/setup.log" 2>&1 || exit 3
grep -E "SETUP" "$EV/setup.log" | head -5

# 2. the client run: prefix+d quits at 8s (graceful exit -> cleanup runs).
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 14 --log "$EV/session.log" --raw "$EV/session.raw" \
  --at 8.0:key:$'\x02d' \
  -- "$CLIENT" > "$EV/stdout.txt" 2>&1
HRC=$?; echo "$HRC" > "$EV/harness-exit.txt"
printf 'harness=%s\n' "$HRC"

# 3. the emission evidence: APC graphics sequences in the raw capture.
printf 'a=t uploads: '; grep -c $'\x1b_Ga=t' "$EV/session.raw" || true
printf 'a=p placements: '; grep -c $'\x1b_Ga=p' "$EV/session.raw" || true
printf 'a=d,d=I image deletes (exit cleanup): '; grep -c $'\x1b_Ga=d,d=I' "$EV/session.raw" || true
printf 'a=d,d=i placement deletes: '; grep -c $'\x1b_Ga=d,d=i' "$EV/session.raw" || true
# The exact first emission (ESC is shown as \e for readability).
grep -a -o $'\x1b_Ga=t[^|]\{0,120\}' "$EV/session.raw" | head -2 | sed 's/\x1b/\\e/g' > "$EV/emission-upload.txt"
grep -a -o $'\x1b_Ga=p[^|]\{0,120\}' "$EV/session.raw" | head -2 | sed 's/\x1b/\\e/g' > "$EV/emission-place.txt"
grep -a -o $'\x1b_Ga=d,d=I[^|]\{0,60\}' "$EV/session.raw" | head -2 | sed 's/\x1b/\\e/g' > "$EV/emission-cleanup.txt"
cat "$EV/emission-upload.txt" "$EV/emission-place.txt" "$EV/emission-cleanup.txt"

# 4. render the frames for the record (the cell grid; images ride APC, not cells).
"$RENDER" --raw "$EV/session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames" --prefix frame --colors=1 > "$EV/render.log" 2>&1
printf 'captured frames: '; find "$EV/frames" -name 'frame-*.txt' | wc -l

# 5. cleanup: restore focus + close the scratch tab.
~/.blood/bin/blood run client.r2_cleanup > "$EV/cleanup.log" 2>&1 || exit 4
grep -E "CLEANUP" "$EV/cleanup.log" | head -4

# 6. the after state must match the before (pane set + focus + zoom).
herdr pane list > "$EV/panes-after.json" || exit 5
herdr pane layout > "$EV/layout-after.json" || exit 5
printf 'after  '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-after.json" | tr '\n' ' '; echo
printf 'pane-set delta: '
diff <(grep -o '"pane_id":"[^"]*"' "$EV/panes-before.json" | sort) <(grep -o '"pane_id":"[^"]*"' "$EV/panes-after.json" | sort) > /dev/null && echo "identical" || echo "DIFFERS"