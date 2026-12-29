#!/usr/bin/env bash
# P-AUDIT V3 proof: the notification delivery pipeline against the LIVE
# herdr server (client-only PTY captures; the server is never restarted).
#
# Run 1 (delivery "herdr" -> venule "tui"): the in-TUI card path — a
# `herdr notification show` trigger makes the card appear in the frame.
# Run 2 (delivery "system"): herdr shows NO in-TUI card under System
# delivery (notification_policy.rs:219-249 queues the visible card only
# for Herdr); the external effect fires instead — a best-effort ps probe
# catches the osascript spawn venule makes (client/sysnotif.blood).
#
# The delay/suppression/validation gates for non-Custom kinds are proven
# at unit level (endpoint.blood tests: the 30-tick delay gate, the
 #target-active + outer-focus suppression, the completion-evidence
# validation). notification.show emits the Custom kind, whose delay is 0
# by herdr design (notification_policy.rs:106-108).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/notif-status-remote"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=100; mkdir -p "$EV/frames-tui" "$EV/frames-system"

# Live-server preservation baseline (focus/zoom must survive the window).
herdr pane layout > "$EV/layout-before.json" || exit 2

mkcfg() { # $1 = delivery value, $2 = output path
  cat > "$2" <<EOF
# P-AUDIT V3 proof scratch config — catppuccin, no onboarding, the toast
# delivery under test. Mirrors the P8/P9 proof-config shape.
onboarding = false

[theme]
name = "catppuccin"

[ui]
prompt_new_tab_name = false

[ui.toast]
delivery = "$1"

[keys]
prefix = "ctrl+b"
goto = []
EOF
}

# --- Run 1: delivery "herdr" (venule "tui") — the card path ---------------
mkcfg herdr "$EV/proof-config-tui.toml"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 --log "$EV/tui-session.log" --raw "$EV/tui-session.raw" \
  -- "$CLIENT" --config "$EV/proof-config-tui.toml" > "$EV/tui-stdout.txt" 2>&1 &
HPID=$!
sleep 3
herdr notification show "venule V3 proof" --body "card path" >> "$EV/tui-trigger.log" 2>&1
sleep 4
wait $HPID; echo "$?" > "$EV/tui-harness-exit.txt"
"$RENDER" --raw "$EV/tui-session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-tui" --prefix frame --colors=1 > "$EV/tui-render.log" 2>&1

# --- Run 2: delivery "system" — no card; the external effect --------------
mkcfg system "$EV/proof-config-system.toml"
# Best-effort probe: catch the osascript spawn venule makes for the System
# delivery effect, with its parent pid (the venule client) for attribution.
( # 20ms poll: osascript's display notification exits in ~130ms.
  # pgrep matches BOTH the harness (its argv contains the client path) and
  # the client itself — iterate every candidate so the real parent (the
  # client that spawns osascript) is covered.
  : > "$EV/system-osascript-probe.txt"
  i=0
  while [ $i -lt 460 ]; do
    for VPID in $(pgrep -f "client/client --config" 2>/dev/null); do
      ps -eo pid,ppid,command | awk -v vp="$VPID" 'index($0, "osascript") && $2 == vp {print $1, $2, $3, $4, $5, $6}' >> "$EV/system-osascript-probe.txt" 2>/dev/null
    done
    sleep 0.02
    i=$((i+1))
  done
) &
PROBE=$!
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 9 --log "$EV/system-session.log" --raw "$EV/system-session.raw" \
  -- "$CLIENT" --config "$EV/proof-config-system.toml" > "$EV/system-stdout.txt" 2>&1 &
HPID2=$!
sleep 3
herdr notification show "venule V3 proof" --body "system path" >> "$EV/system-trigger.log" 2>&1
sleep 2
# A second trigger widens the catch window (each effect spawns one
# osascript that exits in ~130ms).
herdr notification show "venule V3 proof 2" --body "system path 2" >> "$EV/system-trigger.log" 2>&1
sleep 3
wait $HPID2; echo "$?" > "$EV/system-harness-exit.txt"
wait $PROBE
"$RENDER" --raw "$EV/system-session.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-system" --prefix frame --colors=1 > "$EV/system-render.log" 2>&1

herdr pane layout > "$EV/layout-after.json" || exit 3
printf 'tui harness=%s system harness=%s\n' "$(cat "$EV/tui-harness-exit.txt")" "$(cat "$EV/system-harness-exit.txt")"
printf 'osascript probe hits: %s\n' "$(grep -c . "$EV/system-osascript-probe.txt" 2>/dev/null || echo 0)"
exit 0