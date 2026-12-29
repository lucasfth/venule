#!/usr/bin/env bash
# Settings-residual proof (audit O2): toast delivery choices + auto
# light/dark appearance. Read-only live herdr state checks + client-only
# venule PTY captures (the sidebar-detail proof pattern).
#
# The live server carries an ACTIVE Herdr Omni popup surface (persisted
# client-shell state); while it is open EVERY key routes to it (main.blood
# popup gate, herdr input.rs:632-634). Both runs therefore open with an esc
# that cancels the popup, then drive venule.
#
# Run 1 (toast): config delivery="system"; esc closes the popup, ctrl+b s
#   opens settings, 4 selects the toast section, space cycles
#   (system -> off -> inside herdr -> via terminal); the config file must
#   end up with delivery = "terminal".
# Run 2 (appearance): auto_switch config; venule emits the \x1b[?996n query
#   + \x1b[?2031h at startup (verified in the raw capture); after the popup
#   closes, a \x1b[?997;2n light report is injected — the desktop chrome
#   must flip to the light palette (catppuccin-latte panel_bg
#   48;2;239;241;245 replacing catppuccin's 48;2;24;24;37).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/settings-residual"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=120
mkdir -p "$EV/frames/toast" "$EV/frames/appearance" "$EV/config"

herdr pane list > "$EV/panes-before.json" || exit 2

# --- Run 1: the toast selector — four distinct choices + cycle + persist ---
printf '[ui.toast]\ndelivery = "system"\n' > "$EV/config/toast.toml"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 18 \
  --log "$EV/toast-session.log" --raw "$EV/toast-session.raw" \
  --at 0.5:resize:${COLS}x${ROWS} \
  --at 2.0:key:$'\x1b' \
  --at 3.5:key:$'\x02s' \
  --at 5.0:key:4 \
  --at 6.5:key:\  \
  --at 7.5:key:\  \
  --at 8.5:key:\  \
  --at 11.0:key:q \
  --at 12.0:key:$'\x02q' \
  -- "$CLIENT" --config "$EV/config/toast.toml" > "$EV/toast-stdout.txt" 2>&1
HRC1=$?; echo "$HRC1" > "$EV/toast-harness-exit.txt"
"$RENDER" --raw "$EV/toast-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames/toast" --prefix frame --colors=1 > "$EV/toast-render.log" 2>&1

# --- Run 2: auto light/dark — the appearance query + a light report flip ---
printf '[theme]\nname = "catppuccin"\nauto_switch = true\nlight_name = "catppuccin-latte"\n' > "$EV/config/appearance.toml"
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 16 \
  --log "$EV/appearance-session.log" --raw "$EV/appearance-session.raw" \
  --at 0.5:resize:${COLS}x${ROWS} \
  --at 2.0:key:$'\x1b' \
  --at 5.0:key:$'\x1b[?997;2n' \
  --at 10.0:key:$'\x02q' \
  -- "$CLIENT" --config "$EV/config/appearance.toml" > "$EV/appearance-stdout.txt" 2>&1
HRC2=$?; echo "$HRC2" > "$EV/appearance-harness-exit.txt"
"$RENDER" --raw "$EV/appearance-session.raw" --rows "$ROWS" --cols "$COLS" \
  --out "$EV/frames/appearance" --prefix frame --colors=1 > "$EV/appearance-render.log" 2>&1

herdr pane list > "$EV/panes-after.json" || exit 3

printf 'toast harness exit=%s\n' "$HRC1"
printf 'appearance harness exit=%s\n' "$HRC2"
printf 'startup appearance query bytes in appearance raw: '
grep -c $'\x1b\[?996n' "$EV/appearance-session.raw" 2>/dev/null || printf '0\n'
printf 'mode 2031 enable bytes: '
grep -c $'\x1b\[?2031h' "$EV/appearance-session.raw" 2>/dev/null || printf '0\n'
printf 'toast config after cycle: '
grep 'delivery' "$EV/config/toast.toml" 2>/dev/null || printf '(none)\n'
printf 'toast frames: '
find "$EV/frames/toast" -name 'frame-*.txt' 2>/dev/null | wc -l | tr -d ' '
printf '\nappearance frames: '
find "$EV/frames/appearance" -name 'frame-*.txt' 2>/dev/null | wc -l | tr -d ' '
printf '\n'