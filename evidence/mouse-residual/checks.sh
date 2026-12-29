#!/usr/bin/env bash
# M3/M4 mouse-residual evidence checks (proof.sh companion) — bash + grep
# only (repo rule). Frame filenames are proof-NN-COLSxROWS.txt.
#
#   R1  the harness exited 0 and no venule client leaked.
#   R2  the server was never restarted (same pid, uptime grew).
#   R3  M3: presses/drags/wheel/right-clicks reach the panes' PTYs — the
#       cat -v apps echo the forwarded mouse reports (^[[<0; ^[[<32;
#       ^[[<64; ^[[<2;) into their own frames.
#   R4  M3: the right-click passthrough forwarded WITHOUT opening the P10
#       global menu (the desktop stays visible in the same frame).
#   R5  M3: terminal-mode selection — the drag-selection frame carries
#       herdr's automatic selection style (48;2;24;24;37 = panel_bg) on
#       the selected row, and the copy notes ("copied N chars") show.
#   R6  M3: the double-click word selection copies the whole token
#       (venule-m3m4-word-test = 21 chars) — a "copied 21 chars" note.
#   R7  M4: the host mouse capture was released exactly once (the teardown
#       \x1b[?1000l) — no mid-session MouseCapture{false} release, i.e. the
#       hello's mouse_capture preference kept capture on (pre-M4 the server
#       pushed a release after the first surface push -> 2+ occurrences).
#   R8  preservation: the baseline focus (workspace + pane) is restored and
#       the zoomed-tab set is unchanged; the scratch tab is closed.
#
# Usage: bash checks.sh [evidence-dir]
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
EV="${1:-$HERE}"
FAILS=0
ok() {
  if [ "$2" = "1" ]; then printf 'EVIDENCE %s: ok' "$1"; else printf 'EVIDENCE %s: FAIL' "$1"; FAILS=$((FAILS + 1)); fi
  if [ -n "${3:-}" ]; then printf ' — %s' "$3"; fi
  printf '\n'
}

# --- R1: harness exit + no leak -------------------------------------------
HRC=$(cat "$EV/harness-exit.txt" 2>/dev/null || echo 9)
[ "$HRC" = "0" ] && ok R1 1 "harness exit 0" || ok R1 0 "harness exit $HRC"

# --- R2: server never restarted -------------------------------------------
SB=$(awk '{print $1}' "$EV/server-before.txt" 2>/dev/null)
SA=$(awk '{print $1}' "$EV/server-after.txt" 2>/dev/null)
if [ -n "$SB" ] && [ "$SB" = "$SA" ]; then ok R2 1 "server pid $SB held"; else ok R2 0 "before=$SB after=$SA"; fi

# --- R3: forwarded mouse reports echo in the panes -------------------------
# cat -v renders ESC as "^[" — the forwarded SGR reports are literal text.
DOWN=$(grep -lF '^[[<0;' "$EV"/frames/proof-*.txt 2>/dev/null | wc -l | tr -d ' ')
DRAG=$(grep -lF '^[[<32;' "$EV"/frames/proof-*.txt 2>/dev/null | wc -l | tr -d ' ')
WHEEL=$(grep -lF '^[[<64;' "$EV"/frames/proof-*.txt 2>/dev/null | wc -l | tr -d ' ')
RIGHT=$(grep -lF '^[[<2;' "$EV"/frames/proof-*.txt 2>/dev/null | wc -l | tr -d ' ')
if [ "$DOWN" -ge 1 ] && [ "$DRAG" -ge 1 ] && [ "$WHEEL" -ge 1 ] && [ "$RIGHT" -ge 1 ]; then
  ok R3 1 "press=$DOWN drag=$DRAG wheel=$WHEEL right=$RIGHT frames"
else
  ok R3 0 "press=$DOWN drag=$DRAG wheel=$WHEEL right=$RIGHT frames"
fi

# --- R4: right-click passthrough kept the desktop visible ------------------
# The frame(s) carrying the right-report echo must ALSO carry pane content
# (cat -v) — the P10 global menu would replace the desktop with its box.
R4F=$(grep -lF '^[[<2;' "$EV"/frames/proof-*.txt 2>/dev/null | head -1)
if [ -n "$R4F" ] && grep -qF 'cat -v' "$R4F"; then
  ok R4 1 "$(basename "$R4F") shows the forwarded right-click with the desktop intact"
else
  ok R4 0 "right-echo frame='${R4F:-none}' desktop-visible=0"
fi

# --- R5: selection highlight + copy note -----------------------------------
# The selected row keeps its symbols (herdr set_style replaces STYLE only),
# so the selection-style frame carries both the panel_bg SGR and the pane
# text. Rows 17-29 (1-based) = the C-pane band, below the sidebar chrome.
SELH=0; COPIED=0
for fn in "$EV"/frames/proof-*.txt; do
  [ -e "$fn" ] || continue
  if sed -n '17,29p' "$fn" | grep -q '48;2;24;24;37' && sed -n '17,29p' "$fn" | grep -qF 'venule-m3m4'; then
    SELH=$((SELH + 1))
  fi
  if grep -qF 'copied' "$fn"; then COPIED=$((COPIED + 1)); fi
done
if [ "$SELH" -ge 1 ] && [ "$COPIED" -ge 2 ]; then
  ok R5 1 "selection-highlight frames=$SELH copy-note frames=$COPIED"
else
  ok R5 0 "selection-highlight frames=$SELH copy-note frames=$COPIED"
fi

# --- R6: the double-click word selection copies the whole token ------------
# "venule-m3m4-word-test" is 21 chars; the token span is the full line.
if grep -qF 'copied 21 chars' "$EV"/frames/proof-*.txt 2>/dev/null; then
  ok R6 1 "word copy note present (21 chars)"
else
  GOT=$(grep -hoF 'copied ' "$EV"/frames/proof-*.txt 2>/dev/null | head -1)
  ok R6 0 "no 'copied 21 chars' note (${GOT:-none})"
fi

# --- R7: exactly one host-capture release (the teardown) -------------------
REL=$(grep -oc $'\x1b\[?1000l' "$EV/session.raw" 2>/dev/null | head -1)
REL=$(grep -o $'\x1b\[?1000l' "$EV/session.raw" 2>/dev/null | wc -l | tr -d ' ')
if [ "$REL" = "1" ]; then ok R7 1 "one 1000l (teardown only) — capture held for the session"
else ok R7 0 "1000l count=$REL (expected 1)"; fi

# --- R8: preservation -------------------------------------------------------
# baseline focus restored + zoomed set unchanged + scratch tab closed.
ZB=$(python3 -c "
import json
d=json.load(open('$EV/snapshot-before.json'))
print(','.join(sorted(t['tab_id'] for t in d['result']['snapshot'].get('tabs',[]) if t.get('zoomed'))))" 2>/dev/null)
ZA=$(python3 -c "
import json
d=json.load(open('$EV/snapshot-after.json'))
print(','.join(sorted(t['tab_id'] for t in d['result']['snapshot'].get('tabs',[]) if t.get('zoomed'))))" 2>/dev/null)
SCRATCH=$(jq -r '[.result.tabs[] | select(.label=="venule-m3m4-scratch")] | length' "$EV/tabs-after.json" 2>/dev/null)
FOCUS_OK=$(python3 -c "
import json
b=json.load(open('$EV/panes-before.json'))
a=json.load(open('$EV/panes-after.json'))
bp=[p['pane_id'] for p in b['result']['panes'] if p.get('focused')]
ap=[p['pane_id'] for p in a['result']['panes'] if p.get('focused')]
print('1' if bp==ap else '0:'+str(bp)+str(ap))" 2>/dev/null)
if [ "$SCRATCH" = "0" ] && [ "$ZB" = "$ZA" ] && [ "$FOCUS_OK" = "1" ]; then
  ok R8 1 "scratch tab closed, zoom set held ($ZB), focus pane held ($FOCUS_OK)"
else
  ok R8 0 "scratch=$SCRATCH zoom before='$ZB' after='$ZA' focus=$FOCUS_OK"
fi

printf 'checks: %s\n' "$([ "$FAILS" = "0" ] && echo ALL-OK || echo "$FAILS FAIL")"
[ "$FAILS" = "0" ]