#!/usr/bin/env bash
# Copy-mode fidelity proof (audit R5 + copy-mode residuals) against the LIVE
# herdr server (NEVER restarted; pane list/layout read-only before/after).
#
# A fresh scratch tab is seeded via `cat <seed-file>` so the scrollback holds
# PURE seed lines only (no prompt chrome, no heredoc echo), making the
# clipboard comparisons and the match counters exact. The scratch tab is
# focused for the run (venule's selection follows the server snapshot focus —
# main.blood P7 focus-sync) and the prior focus + tab set are restored after.
#
# Seed lines (pure, $EV/r5seed.txt):
#   R5CJK-1 漢字テスト 🚀 alpha
#   R5CJK-2 café 漢 café end
#   R5CASE-1 Café CAFÉ cafe
#   R5UNI-1 Öl ÖL öl
#   R5SNIP-1 SNIPER-ALPHA one
#   R5SNIP-2 tail SNIPER-ALPHA end
#
#   Run A — copy mode, /R5CJK search (2 matches; palette highlight frames),
#           linewise CJK selection, y -> clipboard = the whole seeded line.
#   Run B — copy mode, /öl Unicode case-insensitive search: the query has no
#           uppercase char, so herdr's rule (query.chars().any(is_uppercase))
#           makes it case-INsensitive with Unicode folding — Öl/ÖL/öl all
#           match (total 3/3). Venule's pre-fix ASCII-only folding matched
#           just the literal "öl" (1). Then n/N cycling, a LIVE append to the
#           pane while copy mode is active (the pinned view must stand and the
#           search window must be KEPT — matches_valid), G (the live line
#           becomes visible in copy mode), then a characterwise CJK selection
#           across 漢字テ and y -> clipboard.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/copymode-parity"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=24 COLS=80
mkdir -p "$EV/frames-a" "$EV/frames-b"
rm -f "$EV"/frames-a/frame-*.txt "$EV"/frames-b/frame-*.txt

# --- the seed file (pure lines) -------------------------------------------
printf '%s\n' \
  'R5CJK-1 漢字テスト 🚀 alpha' \
  'R5CJK-2 café 漢 café end' \
  'R5CASE-1 Café CAFÉ cafe' \
  'R5UNI-1 Öl ÖL öl' \
  'R5SNIP-1 SNIPER-ALPHA one' \
  'R5SNIP-2 tail SNIPER-ALPHA end' \
  > "$EV/r5seed.txt"

# --- read-only before inventory -------------------------------------------
herdr pane list > "$EV/panes-before.json" || exit 2
herdr pane layout > "$EV/layout-before.json" || exit 2
PRE_FOCUS=$(python3 -c "
import json
d = json.load(open('$EV/panes-before.json'))
print(next((p['pane_id'] for p in d['result']['panes'] if p.get('focused')), ''))
")
PRE_TAB=$(python3 -c "
import json
d = json.load(open('$EV/panes-before.json'))
print(next((p['tab_id'] for p in d['result']['panes'] if p['pane_id'] == '$PRE_FOCUS'), ''))
")
printf 'pre-focus=%s pre-tab=%s\n' "$PRE_FOCUS" "$PRE_TAB" | tee "$EV/pre-focus.txt"

# --- scratch tab + pure seed ------------------------------------------------
TABJSON=$(herdr tab create --no-focus --label venule-r5-proof 2>/dev/null) || exit 2
PANE=$(printf '%s' "$TABJSON" | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['root_pane']['pane_id'])")
TAB=$(printf '%s' "$TABJSON" | python3 -c "import json,sys; print(json.load(sys.stdin)['result']['tab']['tab_id'])")
printf 'scratch pane=%s tab=%s\n' "$PANE" "$TAB" | tee "$EV/scratch.txt"
herdr pane send-text "$PANE" "cat $EV/r5seed.txt" >/dev/null 2>&1
sleep 0.4; herdr pane send-keys "$PANE" Enter >/dev/null 2>&1
for i in 1 2 3 4 5 6 7 8; do
  sleep 0.4
  herdr pane read "$PANE" --source recent --lines 10 2>/dev/null | grep -q "R5SNIP-2" && break
done
herdr pane read "$PANE" --source recent --lines 10 > "$EV/seed-read.txt" 2>&1
grep -q "R5UNI-1 Öl ÖL öl" "$EV/seed-read.txt" || { echo "seed failed" | tee -a "$EV/seed-read.txt"; exit 2; }
# Focus the scratch tab so venule's snapshot-focus sync lands on the seed pane.
herdr tab focus "$TAB" >/dev/null 2>&1 || exit 2
sleep 0.5

# --- Run A: linewise CJK selection + palette search highlight --------------
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 14 --log "$EV/run-a.log" --raw "$EV/run-a.raw" \
  --at 0.3:resize:${COLS}x${ROWS} --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.3:key:$'\x5b' \
  --at 3.5:key:g \
  --at 4.0:key:/ --at 4.3:key:R5CJK --at 5.0:key:$'\r' \
  --at 6.5:key:V \
  --at 7.5:key:y \
  --at 9.5:key:$'\x02' --at 9.9:key:d \
  -- "$CLIENT" "$PANE" > "$EV/run-a.stdout" 2>&1
HRC=$?; echo "$HRC" > "$EV/run-a-exit.txt"
pbpaste > "$EV/pbpaste-a.txt" 2>/dev/null
"$RENDER" --raw "$EV/run-a.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-a" --prefix frame --colors=1 > "$EV/render-a.log" 2>&1

# --- Run B: Unicode-fold search + live append + charwise CJK selection -----
( sleep 8.5; herdr pane send-text "$PANE" 'LIVE-APPEND-R5-XYZ' >/dev/null 2>&1
  sleep 0.4; herdr pane send-keys "$PANE" Enter >/dev/null 2>&1 ) &
APPPID=$!
"$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 24 --log "$EV/run-b.log" --raw "$EV/run-b.raw" \
  --at 0.3:resize:${COLS}x${ROWS} --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.3:key:$'\x5b' \
  --at 3.5:key:g \
  --at 4.0:key:/ --at 4.3:key:öl --at 5.0:key:$'\r' \
  --at 6.0:key:n \
  --at 7.0:key:N \
  --at 10.0:key:G \
  --at 11.5:key:g \
  --at 12.0:key:/ --at 12.3:key:R5CJK --at 13.0:key:$'\r' \
  --at 14.0:key:v --at 14.5:key:llllllllll \
  --at 15.5:key:y \
  --at 17.5:key:$'\x02' --at 17.9:key:d \
  -- "$CLIENT" "$PANE" > "$EV/run-b.stdout" 2>&1
HRC2=$?; echo "$HRC2" > "$EV/run-b-exit.txt"
wait "$APPPID" 2>/dev/null
pbpaste > "$EV/pbpaste-b.txt" 2>/dev/null
"$RENDER" --raw "$EV/run-b.raw" --rows "$ROWS" --cols "$COLS" --out "$EV/frames-b" --prefix frame --colors=1 > "$EV/render-b.log" 2>&1

# --- restore: close the scratch tab, restore the prior focus ---------------
herdr tab close "$TAB" >/dev/null 2>&1
if [ -n "$PRE_TAB" ]; then herdr tab focus "$PRE_TAB" >/dev/null 2>&1; fi
sleep 0.4
herdr pane list > "$EV/panes-after.json" || exit 3
herdr pane layout > "$EV/layout-after.json" || exit 3

# --- verdicts ---------------------------------------------------------------
printf 'run-a harness=%s run-b harness=%s\n' "$HRC" "$HRC2"
printf 'frames-a '; find "$EV/frames-a" -name 'frame-*.txt' | wc -l
printf 'frames-b '; find "$EV/frames-b" -name 'frame-*.txt' | wc -l
python3 - "$EV" <<'PY'
import sys, os, json, glob
ev = sys.argv[1]
def rd(p):
    with open(os.path.join(ev, p), 'rb') as f:
        return f.read()
fails = []
def check(name, cond, detail=""):
    print(("ok  " if cond else "FAIL") + " — " + name + ((" | " + detail) if detail else ""))
    if not cond:
        fails.append(name)

# Catppuccin palette highlight shapes (herdr composition.rs:740-800):
#   current     fg(panel_bg)/bg(accent) BOLD  -> \x1b[0;1;38;2;24;24;37;48;2;137;180;250m
#   non-current fg(text)/bg(surface1)         -> \x1b[0;38;2;205;214;244;48;2;69;71;90m
# The non-current shape is unique to search matches (the PREFIX badge uses
# the current shape), so a frame carrying the match status + the non-current
# byte proves palette highlighting on the match text.
cur = "\x1b[0;1;38;2;24;24;37;48;2;137;180;250m"
noncur = "\x1b[0;38;2;205;214;244;48;2;69;71;90m"

def find_frame(frames, *needles):
    for fp in sorted(glob.glob(os.path.join(ev, frames, "frame-*.txt"))):
        with open(fp, encoding="utf-8", errors="replace") as f:
            body = f.read()
        if all(n in body for n in needles):
            return fp, body
    return None, ""

# Run A: the search frame carries "R5CJK 1/2" + BOTH palette shapes on the
# match rows (current on the first match, non-current on the second).
fp_a, body_a = find_frame("frames-a", "[COPY]", "R5CJK 1/2")
check("run-a search frame exists (R5CJK 1/2)", fp_a is not None, fp_a or "")
if body_a:
    check("run-a palette NON-CURRENT highlight in frame", noncur in body_a)
    check("run-a palette CURRENT highlight in frame", cur in body_a)
    check("run-a no legacy yellow in frame", "\x1b[43m" not in body_a and "\x1b[1;43m" not in body_a)
check("run-a harness exit 0", rd("run-a-exit.txt").decode().strip() == "0")

# Run A clipboard: the whole linewise-selected CJK line (pure seed line).
exp_a = "R5CJK-1 漢字テスト 🚀 alpha"
act_a = rd("pbpaste-a.txt").decode("utf-8", "replace").rstrip("\n")
check("run-a pbpaste = linewise CJK line", act_a == exp_a, repr(act_a))

# Run B: the Unicode fold is visible — "öl 1/3": the query has no uppercase
# char, so the rule makes it case-insensitive and Öl/ÖL/öl all fold to the
# query. Venule's pre-fix ASCII-only folding matched just the literal "öl".
fp_b, body_b = find_frame("frames-b", "[COPY]", "öl 1/3")
check("run-b search frame exists (öl 1/3 — Unicode fold)", fp_b is not None, fp_b or "")
if body_b:
    check("run-b palette highlights in frame", cur in body_b and noncur in body_b)
# n/N cycling: the frames carry the advanced counters.
_, body_n = find_frame("frames-b", "öl 2/3")
check("run-b n advanced to öl 2/3", body_n != "")
# The live append became visible in copy mode (G -> bottom) while the pinned
# view + search window stood before it.
_, body_ap = find_frame("frames-b", "LIVE-APPEND-R5-XYZ")
check("run-b live append visible in copy mode (G)", body_ap != "")
fp_r, body_r = find_frame("frames-b", "R5CJK 1/2")
check("run-b re-search frame exists (R5CJK 1/2)", fp_r is not None, fp_r or "")
check("run-b harness exit 0", rd("run-b-exit.txt").decode().strip() == "0")

# Run B clipboard: the characterwise CJK selection (codepoints 0..=10 of the
# pure seed line — selection across wide characters).
exp_b = "R5CJK-1 漢字テ"
act_b = rd("pbpaste-b.txt").decode("utf-8", "replace").rstrip("\n")
check("run-b pbpaste = charwise CJK selection", act_b == exp_b, repr(act_b))

# Read-only preservation: identical pane_id sets before/after.
def pane_ids(p):
    with open(os.path.join(ev, p)) as f:
        return sorted(x["pane_id"] for x in json.load(f)["result"]["panes"])
b4, aft = pane_ids("panes-before.json"), pane_ids("panes-after.json")
check("pane inventory preserved", b4 == aft, f"{len(b4)} vs {len(aft)} panes")

sys.exit(1 if fails else 0)
PY
VR=$?
printf 'verify=%s\n' "$VR"
exit "$VR"