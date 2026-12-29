#!/usr/bin/env bash
# Audit residual R4 PTY proof: (A) the mobile layout switches at/below the
# threshold, (B) the desktop layout above it, (C) the CJK/IME input path
# delivers typed text to the pane. Modeled on evidence/sidebar-detail/proof.sh.
#
# Threshold: ui.mobile_width_threshold — Lucas's config sets none, the herdr
# default is 64 (config.rs:78) and venule's parse default is 64 too
# (config.blood ui_mobile_width_threshold). Run A at cols=64 (== threshold),
# run B at cols=65 (threshold+1), run C at cols=120 with CJK input.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/residuals2"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30; mkdir -p "$EV/r4-mobile/frames" "$EV/r4-desktop/frames" "$EV/r4-cjk/frames"
cd "$ROOT/client"

herdr pane list > "$EV/r4-mobile/panes-before.json" || exit 2
herdr pane layout > "$EV/r4-mobile/layout-before.json" || exit 2
printf 'before '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/r4-mobile/layout-before.json" | tr '\n' ' '; echo

# --- Run A: cols=64 (== the threshold) -> the mobile header ------------------
"$HARNESS" --rows "$ROWS" --cols 64 --timeout 12 --log "$EV/r4-mobile/session.log" --raw "$EV/r4-mobile/session.raw" \
  --at 8.0:key:$'\x02d' -- "$CLIENT" > "$EV/r4-mobile/stdout.txt" 2>&1
printf 'runA harness=%s\n' "$?"
"$RENDER" --raw "$EV/r4-mobile/session.raw" --rows "$ROWS" --cols 64 --out "$EV/r4-mobile/frames" --prefix frame --colors=1 > "$EV/r4-mobile/render.log" 2>&1
printf 'runA frames: '; find "$EV/r4-mobile/frames" -name 'frame-*.txt' | wc -l
# The mobile header: the 10-column switch button + the workspace status.
printf 'runA mobile header (switch button): '; grep -a -l "switch" "$EV/r4-mobile/frames"/frame-*.txt 2>/dev/null | wc -l
printf 'runA workspace status (personal): '; grep -a -l "personal" "$EV/r4-mobile/frames"/frame-*.txt 2>/dev/null | wc -l
# The desktop chrome must be GONE at/below the threshold.
printf 'runA tab-bar chrome (venule · agents): '; grep -a -l "venule · agents" "$EV/r4-mobile/frames"/frame-*.txt 2>/dev/null | wc -l

# --- Run B: cols=65 (threshold+1) -> the desktop tab bar ---------------------
"$HARNESS" --rows "$ROWS" --cols 65 --timeout 12 --log "$EV/r4-desktop/session.log" --raw "$EV/r4-desktop/session.raw" \
  --at 8.0:key:$'\x02d' -- "$CLIENT" > "$EV/r4-desktop/stdout.txt" 2>&1
printf 'runB harness=%s\n' "$?"
"$RENDER" --raw "$EV/r4-desktop/session.raw" --rows "$ROWS" --cols 65 --out "$EV/r4-desktop/frames" --prefix frame --colors=1 > "$EV/r4-desktop/render.log" 2>&1
printf 'runB frames: '; find "$EV/r4-desktop/frames" -name 'frame-*.txt' | wc -l
printf 'runB tab-bar chrome (venule · agents): '; grep -a -l "venule · agents" "$EV/r4-desktop/frames"/frame-*.txt 2>/dev/null | wc -l
printf 'runB mobile header (switch button): '; grep -a -l "switch" "$EV/r4-desktop/frames"/frame-*.txt 2>/dev/null | wc -l

# --- Run C: the CJK/IME input path (cols=120, scratch tab) -------------------
~/.blood/bin/blood run client.r4_setup > "$EV/r4-cjk/setup.log" 2>&1 || exit 3
grep -E "R4SETUP" "$EV/r4-cjk/setup.log" | head -4
"$HARNESS" --rows "$ROWS" --cols 120 --timeout 12 --log "$EV/r4-cjk/session.log" --raw "$EV/r4-cjk/session.raw" \
  --at 3.0:key:$'漢字\r' --at 8.0:key:$'\x02d' -- "$CLIENT" > "$EV/r4-cjk/stdout.txt" 2>&1
printf 'runC harness=%s\n' "$?"
# The server-side ground truth: the scratch pane received the CJK text.
~/.blood/bin/blood run client.r4_verify > "$EV/r4-cjk/verify.log" 2>&1
printf 'runC verify rc=%s\n' "$?"
grep -E "R4VERDICT" "$EV/r4-cjk/verify.log"
"$RENDER" --raw "$EV/r4-cjk/session.raw" --rows "$ROWS" --cols 120 --out "$EV/r4-cjk/frames" --prefix frame --colors=1 > "$EV/r4-cjk/render.log" 2>&1
printf 'runC frames: '; find "$EV/r4-cjk/frames" -name 'frame-*.txt' | wc -l
printf 'runC frames carrying 漢字: '; grep -a -l "漢字" "$EV/r4-cjk/frames"/frame-*.txt 2>/dev/null | wc -l
# Cleanup: restore focus + close the scratch tab.
~/.blood/bin/blood run client.r4_cleanup > "$EV/r4-cjk/cleanup.log" 2>&1 || exit 4
grep -E "R4CLEANUP" "$EV/r4-cjk/cleanup.log" | head -4

# --- Run D: the threshold switch under RESIZE (120 -> 64 -> 65) -------------
# The layout must re-evaluate on resize, not just at startup (herdr re-composes
# from last_composed_size; venule recomputes mobile_header_for every frame).
mkdir -p "$EV/r4-resize/frames"
"$HARNESS" --rows "$ROWS" --cols 120 --timeout 13 --log "$EV/r4-resize/session.log" --raw "$EV/r4-resize/session.raw" \
  --at 4.0:resize:64x${ROWS} --at 7.5:resize:65x${ROWS} --at 10.5:key:$'\x02d' -- "$CLIENT" > "$EV/r4-resize/stdout.txt" 2>&1
printf 'runD harness=%s\n' "$?"
"$RENDER" --raw "$EV/r4-resize/session.raw" --rows "$ROWS" --cols 120 --out "$EV/r4-resize/frames" --prefix frame --colors=1 > "$EV/r4-resize/render.log" 2>&1
printf 'runD frames: '; find "$EV/r4-resize/frames" -name 'frame-*.txt' | wc -l
printf 'runD 64-wide frames carrying the mobile switch: '; grep -a -l "switch" "$EV/r4-resize/frames"/frame-*-64x*.txt 2>/dev/null | wc -l
printf 'runD 64-wide frames carrying the tab-bar chrome: '; grep -a -l "venule · agents" "$EV/r4-resize/frames"/frame-*-64x*.txt 2>/dev/null | wc -l
printf 'runD 65/120-wide frames carrying the tab-bar chrome: '; grep -a -l "venule · agents" "$EV/r4-resize/frames"/frame-*-6[5x]*.txt "$EV/r4-resize/frames"/frame-*-120x*.txt 2>/dev/null | wc -l

# --- the after state must match the before (pane set + focus + zoom). --------
herdr pane list > "$EV/r4-mobile/panes-after.json" || exit 5
herdr pane layout > "$EV/r4-mobile/layout-after.json" || exit 5
printf 'after  '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/r4-mobile/layout-after.json" | tr '\n' ' '; echo
printf 'pane-set delta: '
diff <(grep -o '"pane_id":"[^"]*"' "$EV/r4-mobile/panes-before.json" | sort) <(grep -o '"pane_id":"[^"]*"' "$EV/r4-mobile/panes-after.json" | sort) > /dev/null && echo "identical" || echo "DIFFERS"