#!/usr/bin/env bash
# Mouse-parity evidence checks (proof.sh companion) — BASH port of the
# retired checks.py (repo rule: Blood/bash only; jq reads the live JSON).
#
# Reads the captured frames + live-server JSON and asserts the parity
# items with frame/JSON evidence:
#   E1  T2: idle frames suppress the mode bar (surface bottom row shows).
#   E2  M1: sidebar row click -> pane.focus note + selection.
#   E3  T2: the note re-shows the mode bar (bar only when a message exists).
#   E4  T1: the overflowing tab strip renders the scroll buttons.
#   E5  T1: clicking " > " scrolls the strip (window changes + ellipsis).
#   E6  M2: the split-divider drag moved layout.set_split_ratio off 0.5.
#   E7  M1: wheel over the sidebar scrolls the list (frames differ).
#   E8  M1: the scrollbar-track click jumps the list (frames differ).
#   E9  preservation: pane set, tab set, focus, zoomed, split ratios held.
#   E10 the server was never restarted (uptime grew).
#
# Usage: bash checks.sh [evidence-dir]   (default: the script's directory)
set -uo pipefail
# The column-26 slice below is CHARACTER-based (the sidebar chrome is
# multibyte); pin the UTF-8 locale so bash substring indexing is stable.
export LC_ALL=en_US.UTF-8
HERE="$(cd "$(dirname "$0")" && pwd)"
EV="${1:-$HERE}"
FAILS=0
ok() { # ok <name> <1|0> [detail]
  if [ "$2" = "1" ]; then printf 'EVIDENCE %s: ok' "$1"; else printf 'EVIDENCE %s: FAIL' "$1"; FAILS=$((FAILS + 1)); fi
  if [ -n "${3:-}" ]; then printf ' — %s' "$3"; fi
  printf '\n'
}
ESC=$(printf '\033')
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# --- load frames: strip SGR, drop trailing blank lines, index by size -----
# Filename format is frame-NN-COLSxROWS.txt (68x30 = 68 cols, 30 rows).
: > "$TMP/index"
for fn in "$EV"/frames/frame-*.txt; do
  [ -e "$fn" ] || continue
  base=$(basename "$fn")
  case "$base" in frame-*.txt) ;; *) continue ;; esac
  idx=$(printf '%s' "$base" | sed -E 's/^frame-([0-9]+)-[0-9]+x[0-9]+\.txt$/\1/')
  cols=$(printf '%s' "$base" | sed -E 's/^frame-[0-9]+-([0-9]+)x[0-9]+\.txt$/\1/')
  rows=$(printf '%s' "$base" | sed -E 's/^frame-[0-9]+-[0-9]+x([0-9]+)\.txt$/\1/')
  # Skip non-conforming names (the s/// above leaves them unchanged).
  case "$idx$cols$rows" in ""|*[!0-9]*) continue ;; esac
  sed "s/${ESC}\[[0-9;]*m//g" "$fn" \
    | awk '{ l[NR] = $0 } END { n = NR; while (n > 0 && l[n] == "") n--; for (i = 1; i <= n; i++) print l[i] }' > "$TMP/f$idx"
  printf '%s %s %s\n' "$idx" "$rows" "$cols" >> "$TMP/index"
done

f30=(); f16=()
while read -r idx rows cols; do
  [ -n "$idx" ] || continue
  if [ "$rows" = "30" ] && [ "$cols" = "68" ]; then f30+=("$idx"); fi
  if [ "$cols" = "68" ] && { [ "$rows" = "16" ] || [ "$rows" = "17" ]; }; then f16+=("$idx"); fi
done < "$TMP/index"

# --- E1: idle frames suppress the mode bar --------------------------------
# The idle 68x30 frames are those before the click note appears; their
# bottom row's desktop side (chars 26+) must NOT carry the status hint
# (the sidebar bottom border keeps its own status).
idle_first=""
for idx in ${f30[@]+"${f30[@]}"}; do
  if ! grep -q "focus w[0-9]:p" "$TMP/f$idx"; then idle_first=$idx; break; fi
done
if [ -n "$idle_first" ]; then
  bottom=$(sed -n '$p' "$TMP/f$idle_first")
  desk=${bottom:26}
  case "$desk" in
    *"ctrl+b:commands"*) ok "E1 idle mode bar suppressed" 0 "frame $idle_first desktop bottom row carries the status hint" ;;
    *) ok "E1 idle mode bar suppressed" 1 "frame $idle_first desktop bottom row has no status hint" ;;
  esac
else
  ok "E1 idle mode bar suppressed" 0 "no idle 68x30 frame found"
fi

# --- E2/E3: the click-select note renders in the mode bar -----------------
note_frame=""
for idx in ${f30[@]+"${f30[@]}"}; do
  if grep -q "focus w[0-9]:p" "$TMP/f$idx"; then note_frame=$idx; break; fi
done
if [ -n "$note_frame" ]; then
  m=$(grep -Eo 'focus w[0-9]:p[A-Za-z0-9_]+ \(sidebar\)' "$TMP/f$note_frame" | head -1)
  if [ -n "$m" ]; then ok "E2 sidebar click-select note" 1 "$m"
  else ok "E2 sidebar click-select note" 0 "note text not found"; fi
  bottom=$(sed -n '$p' "$TMP/f$note_frame")
  desk=${bottom:26}
  if printf '%s' "$desk" | grep -Eq "focus w[0-9]:p"; then ok "E3 mode bar visible with the note" 1 "note renders on the desktop bottom row (mode bar restored)"
  else ok "E3 mode bar visible with the note" 0 "note not on the desktop bottom row"; fi
else
  ok "E2 sidebar click-select note" 0 "no frame carries the note"
  ok "E3 mode bar visible with the note" 0 "no frame carries the note"
fi

# --- E4: the overflowing strip renders both scroll buttons ----------------
# (herdr tabs.rs:66-80,136-150: " < " / " > ").
btn_count=0
for idx in ${f30[@]+"${f30[@]}"}; do
  row0=$(sed -n '1p' "$TMP/f$idx")
  if [[ "$row0" == *" < "* && "$row0" == *" > "* ]]; then btn_count=$((btn_count + 1)); fi
done
if [ "$btn_count" -gt 0 ]; then ok "E4 tab strip scroll buttons on overflow" 1 "$btn_count frame(s) show ' < ' + ' > '"
else ok "E4 tab strip scroll buttons on overflow" 0 "none found"; fi

# --- E5: after the " > " click the window scrolled ------------------------
# The first tab hides behind the ellipsis and later tabs become visible
# (herdr tabs.rs:50-60,177-200). Generalized over the scratch-tab label
# (the pre-rescue partial hardcoded its leftover "venule-r5-copy" tab).
scrolled_count=0
for idx in ${f30[@]+"${f30[@]}"}; do
  row0=$(sed -n '1p' "$TMP/f$idx")
  if [[ "$row0" == *"…"* && "$row0" != *"Personal"* && "$row0" == *"venule"* ]]; then scrolled_count=$((scrolled_count + 1)); fi
done
if [ "$scrolled_count" -gt 0 ]; then ok "E5 tab strip scrolls on button click" 1 "$scrolled_count frame(s) show the scrolled window + ellipsis"
else ok "E5 tab strip scrolls on button click" 0 "none found"; fi

# --- E6: the split drag moved the ratio off herdr's 0.5 default -----------
if [ -f "$EV/layout-mid.json" ] && [ -f "$EV/layout-before.json" ]; then
  dragged=$(jq '[.result.layout.splits[] | select((.ratio - 0.5 | if . < 0 then -. else . end) > 0.01)] | length' "$EV/layout-mid.json")
  base_n=$(jq '.result.layout.splits | length' "$EV/layout-before.json")
  mid_ratios=$(jq -c '[.result.layout.splits[].ratio]' "$EV/layout-mid.json")
  base_ratios=$(jq -c '[.result.layout.splits[].ratio]' "$EV/layout-before.json")
  if [ "$dragged" -gt 0 ] && [ "$base_n" -gt 0 ]; then
    ok "E6 split-divider drag changed the ratio" 1 "mid ratios=$mid_ratios (baseline default $base_ratios)"
  else
    ok "E6 split-divider drag changed the ratio" 0 "no ratio moved off 0.5: $mid_ratios"
  fi
else
  ok "E6 split-divider drag changed the ratio" 0 "layout json missing"
fi

# --- E7/E8: the 68x16 sidebar list overflows; wheel + track click moved it
# The sidebar text (rows 2..15) across the 68x16/17 frames must show at
# least two distinct states.
prev=""
distinct=0
for idx in ${f16[@]+"${f16[@]}"}; do
  t=$(sed -n '2,15p' "$TMP/f$idx")
  if [ "$t" != "$prev" ]; then distinct=$((distinct + 1)); prev="$t"; fi
done
if [ "$distinct" -ge 2 ] && [ "${#f16[@]}" -gt 0 ]; then
  ok "E7/E8 sidebar wheel + track scroll moved the list" 1 "${#f16[@]} 68x16 frames, $distinct distinct sidebar states"
else
  ok "E7/E8 sidebar wheel + track scroll moved the list" 0 "${#f16[@]} 68x16 frames, $distinct distinct states"
fi

# --- E9: preservation — pane set, tab set, focus, zoomed, split ratios ----
if [ -f "$EV/panes-before.json" ] && [ -f "$EV/panes-after.json" ]; then
  pb=$(jq -r '.result.panes[].pane_id' "$EV/panes-before.json" | sort)
  pa=$(jq -r '.result.panes[].pane_id' "$EV/panes-after.json" | sort)
  if [ "$pb" = "$pa" ]; then
    ok "E9 pane set preserved" 1 "$(printf '%s\n' "$pa" | grep -c .) panes"
  else
    ok "E9 pane set preserved" 0 "mismatch"
  fi
else
  ok "E9 pane set preserved" 0 "pane json missing"
fi
if [ -f "$EV/tabs-before.json" ] && [ -f "$EV/tabs-after.json" ]; then
  tb=$(jq -r '.result.tabs[].tab_id' "$EV/tabs-before.json" | sort)
  ta=$(jq -r '.result.tabs[].tab_id' "$EV/tabs-after.json" | sort)
  if [ "$tb" = "$ta" ]; then
    ok "E9 tab set preserved (scratch tabs closed)" 1 "$(printf '%s\n' "$ta" | grep -c .) tabs"
  else
    ok "E9 tab set preserved (scratch tabs closed)" 0 "mismatch"
  fi
else
  ok "E9 tab set preserved (scratch tabs closed)" 0 "tab json missing"
fi
if [ -f "$EV/layout-before.json" ] && [ -f "$EV/layout-after.json" ]; then
  fb=$(jq -r '.result.layout.focused_pane_id' "$EV/layout-before.json")
  fa=$(jq -r '.result.layout.focused_pane_id' "$EV/layout-after.json")
  if [ "$fb" = "$fa" ]; then ok "E9 focus preserved" 1 "focused=$fa"
  else ok "E9 focus preserved" 0 "$fb -> $fa"; fi
  zb=$(jq -r '.result.layout.zoomed' "$EV/layout-before.json")
  za=$(jq -r '.result.layout.zoomed' "$EV/layout-after.json")
  if [ "$zb" = "$za" ]; then ok "E9 zoomed preserved" 1 "zoomed=$za"
  else ok "E9 zoomed preserved" 0 "$zb -> $za"; fi
  ar=$(jq -r '[.result.layout.splits[] | [.id, ((.ratio * 1000 | round) / 1000)] | @tsv] | sort | .[]' "$EV/layout-before.json")
  br=$(jq -r '[.result.layout.splits[] | [.id, ((.ratio * 1000 | round) / 1000)] | @tsv] | sort | .[]' "$EV/layout-after.json")
  if [ "$ar" = "$br" ]; then ok "E9 split ratios preserved" 1 "$(printf '%s' "$br" | tr '\n' ' ')"
  else ok "E9 split ratios preserved" 0 "$ar -> $br"; fi
else
  ok "E9 focus preserved" 0 "layout json missing"
  ok "E9 zoomed preserved" 0 "layout json missing"
  ok "E9 split ratios preserved" 0 "layout json missing"
fi

# --- E10: server uptime grew (never restarted) ----------------------------
sb=""
sa=""
[ -f "$EV/server-before.txt" ] && sb=$(head -1 "$EV/server-before.txt" | tr -s ' ' | sed 's/^ //; s/ $//')
[ -f "$EV/server-after.txt" ] && sa=$(head -1 "$EV/server-after.txt" | tr -s ' ' | sed 's/^ //; s/ $//')
ptb=$(printf '%s' "$sb" | awk '{print $1}')
pta=$(printf '%s' "$sa" | awk '{print $1}')
if [ -n "$sb" ] && [ -n "$sa" ] && [ "$ptb" = "$pta" ] && [ "$sb" != "$sa" ]; then
  ok "E10 server never restarted" 1 "pid $ptb held; before='$sb' after='$sa'"
else
  ok "E10 server never restarted" 0 "before='$sb' after='$sa'"
fi

printf '\n'
if [ "$FAILS" -gt 0 ]; then printf 'RESULT: FAIL (%s)\n' "$FAILS"; exit 1; fi
printf 'RESULT: PASS\n'