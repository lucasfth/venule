#!/usr/bin/env bash
# S6 agent-row token parity proof (evidence/agent-tokens).
#
# Read-only live herdr state (the server is NEVER restarted) + three
# client-only venule PTY captures:
#   A  default   — the live config has NO [ui.sidebar.agents] section, so
#                  herdr's AgentsSidebarConfig defaults apply and
#                  client.patch renders the compact product row
#                  (raven icons + title chain + status labels).
#   B1 custom    — a configured shared token layout: state_text with the
#                  state_labels override, machine elision, tab/pane/
#                  terminal_title/custom-token resolution, missing-value
#                  elision ($nope absent from the token map).
#   B2 override  — rows_by_agent.pi replaces the shared layout for the
#                  live pi agents (terminal_title_stripped + agent +
#                  $title-suffix).
#
# The scenario configs go through venule's --config flag; the live
# ~/config/configs/herdr/config.toml is untouched.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/agent-tokens"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=30 COLS=120
mkdir -p "$EV"

# --- Live herdr state (read-only before/after) ------------------------------
herdr pane list   > "$EV/panes-before.json"   || exit 2
herdr pane layout > "$EV/layout-before.json"  || exit 2
herdr tab list    > "$EV/tabs-before.json"    || exit 2
printf 'before '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-before.json" | tr '\n' ' '; echo

# --- Scenario configs (venule --config; the live config is untouched) -------
mkdir -p "$EV/configs"
cat > "$EV/configs/custom.toml" <<'EOF'
# S6 B1: a configured shared agent-row layout (no rows_by_agent).
onboarding = false
[terminal]
default_shell = "zsh"
[theme]
name = "catppuccin"
[ui]
sidebar_min_width = 26
sidebar_max_width = 100
sidebar_width = 90
[ui.sidebar.agents]
rows = [["state_text", "agent"], ["workspace", "tab", "pane", "terminal_title_stripped", "$summary", "$nope"]]
row_gap = 0
EOF
cat > "$EV/configs/override.toml" <<'EOF'
# S6 B2: rows_by_agent override for the live pi agents.
onboarding = false
[terminal]
default_shell = "zsh"
[theme]
name = "catppuccin"
[ui]
sidebar_min_width = 26
sidebar_max_width = 100
sidebar_width = 90
[ui.sidebar.agents]
rows = [["workspace"]]
[ui.sidebar.agents.rows_by_agent]
pi = [["terminal_title_stripped"], ["agent", "$title-suffix"]]
EOF

capture() { # name, extra client args...
  local name="$1"; shift
  rm -rf "$EV/frames-$name" "$EV/$name-session.raw" "$EV/$name-session.log"
  mkdir -p "$EV/frames-$name"
  "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
    --log "$EV/$name-session.log" --raw "$EV/$name-session.raw" \
    --at 0.3:resize:${COLS}x${ROWS} -- "$CLIENT" "$@" \
    > "$EV/$name-stdout.txt" 2>&1
  local hrc=$?; echo "$hrc" > "$EV/$name-harness-exit.txt"
  "$RENDER" --raw "$EV/$name-session.raw" --rows "$ROWS" --cols "$COLS" \
    --out "$EV/frames-$name" --prefix frame --colors=1 > "$EV/$name-render.log" 2>&1
  printf '%s harness=%s frames=%s\n' "$name" "$hrc" "$(find "$EV/frames-$name" -name 'frame-*.txt' | wc -l | tr -d ' ')"
}


capture default
capture custom  --config "$EV/configs/custom.toml"
capture override --config "$EV/configs/override.toml"

# --- Live herdr state after (unchanged: no server writes, no restart) -------
herdr pane list   > "$EV/panes-after.json"   || exit 3
herdr pane layout > "$EV/layout-after.json"  || exit 3
herdr tab list    > "$EV/tabs-after.json"    || exit 3
printf 'after  '; grep -o 'focused_pane_id[^,}]*\|zoomed[^,}]*' "$EV/layout-after.json" | tr '\n' ' '; echo