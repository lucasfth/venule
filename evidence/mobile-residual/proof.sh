#!/usr/bin/env bash
# Audit R2/R3 mobile residuals — PTY proof (narrow terminal, cols < 64).
# Runs the REAL venule client under the harness against the LIVE herdr
# server at 50x20 (mobile layout: threshold 64 — client/mobilelayout.blood
# mobile_active; herdr config/model.rs:948-950):
#   Run A: tap the switch button -> the switcher OPENS (the audit R2 touch
#          target: herdr handle_mobile_mouse, mobile.rs:963-974). The final
#          frame IS the open switcher.
#   Run B: open, then tap the focused workspace row -> activation closes
#          the switcher (herdr mobile.rs:1013-1090 item targets; w9 is
#          already focused -> focus preserved).
#   Run C: open, then tap the close button -> the switcher closes
#          (herdr mobile.rs:995-1000).
#   Run D: keyboard regression — prefix+w opens the switcher (the shared
#          state the taps drive; herdr actions.rs:151-159). Final frame =
#          the open switcher.
#   Run E: keyboard prefix+w + esc -> the switcher closes; the mode-bar
#          note ("switcher — j/k select ...") proves the keyboard path ran.
# R3 content checks ride every run: the 2-row mobile header (herdr
# config.rs:396 rows.min(2)) with the agent summary row
# (render_agent_summary, mobile.rs:236-359).
# Frame signatures (the pane surface shows live session text, so the
# checks key on rendered geometry, not loose words):
#   switcher open  = a line starting " workspaces─" (the section row's
#                    rule fill) or "│ close" on line 0.
#   2-row header   = line 1 carries "│ switch" (the button's second row —
#                    herdr label_y = area.y + 1) and line 0 carries "│".
# Preservation: focused pane + zoom + pane set before/after (herdr CLI).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; EV="$ROOT/evidence/mobile-residual"
HARNESS="$ROOT/harness/pty_harness"; RENDER="$ROOT/harness/render_capture"; CLIENT="$ROOT/client/client"
ROWS=20 COLS=50
for d in a b c d e; do mkdir -p "$EV/frames-$d"; done
TAP_BUTTON=$'\x1b[<0;45;1M\x1b[<0;45;1m'   # switch button: row 0, col 44 (button = cols 40-49)
TAP_ITEM=$'\x1b[<0;45;5M\x1b[<0;45;5m'     # focused workspace row: row 4, col 44
TAP_CLOSE=$'\x1b[<0;45;1M\x1b[<0;45;1m'    # close button: row 0, col 44
TAP_OPEN_KB=$'\x02w'                       # prefix+w — the WorkspacePicker binding
TAP_CLOSE_KB=$'\x1b'                       # esc — the switcher close key

herdr pane list > "$EV/panes-before.json" || exit 2
herdr pane layout > "$EV/layout-before.json" || exit 2

# Run A: tap the switch button; the final frame IS the open switcher.
"$HARNESS" --rows $ROWS --cols $COLS --timeout 8 --log "$EV/session-a.log" --raw "$EV/session-a.raw" \
  --at 2.0:key:"$TAP_BUTTON" -- "$CLIENT" > "$EV/stdout-a.txt" 2>&1
echo "$?" > "$EV/harness-exit-a.txt"
"$RENDER" --raw "$EV/session-a.raw" --rows $ROWS --cols $COLS --out "$EV/frames-a" --prefix frame --colors=1 > "$EV/render-a.log" 2>&1

# Run B: open, then tap the focused workspace row (activation + close).
"$HARNESS" --rows $ROWS --cols $COLS --timeout 8 --log "$EV/session-b.log" --raw "$EV/session-b.raw" \
  --at 2.0:key:"$TAP_BUTTON" --at 4.5:key:"$TAP_ITEM" -- "$CLIENT" > "$EV/stdout-b.txt" 2>&1
echo "$?" > "$EV/harness-exit-b.txt"
"$RENDER" --raw "$EV/session-b.raw" --rows $ROWS --cols $COLS --out "$EV/frames-b" --prefix frame --colors=1 > "$EV/render-b.log" 2>&1

# Run C: open, then tap the close button.
"$HARNESS" --rows $ROWS --cols $COLS --timeout 8 --log "$EV/session-c.log" --raw "$EV/session-c.raw" \
  --at 2.0:key:"$TAP_BUTTON" --at 4.5:key:"$TAP_CLOSE" -- "$CLIENT" > "$EV/stdout-c.txt" 2>&1
echo "$?" > "$EV/harness-exit-c.txt"
"$RENDER" --raw "$EV/session-c.raw" --rows $ROWS --cols $COLS --out "$EV/frames-c" --prefix frame --colors=1 > "$EV/render-c.log" 2>&1

# Run D: keyboard open only — the final frame IS the switcher.
"$HARNESS" --rows $ROWS --cols $COLS --timeout 8 --log "$EV/session-d.log" --raw "$EV/session-d.raw" \
  --at 2.0:key:"$TAP_OPEN_KB" -- "$CLIENT" > "$EV/stdout-d.txt" 2>&1
echo "$?" > "$EV/harness-exit-d.txt"
"$RENDER" --raw "$EV/session-d.raw" --rows $ROWS --cols $COLS --out "$EV/frames-d" --prefix frame --colors=1 > "$EV/render-d.log" 2>&1

# Run E: keyboard open + esc close — the final frame is the desktop with
# the mode-bar note the keyboard path set.
"$HARNESS" --rows $ROWS --cols $COLS --timeout 8 --log "$EV/session-e.log" --raw "$EV/session-e.raw" \
  --at 2.0:key:"$TAP_OPEN_KB" --at 4.5:key:"$TAP_CLOSE_KB" -- "$CLIENT" > "$EV/stdout-e.txt" 2>&1
echo "$?" > "$EV/harness-exit-e.txt"
"$RENDER" --raw "$EV/session-e.raw" --rows $ROWS --cols $COLS --out "$EV/frames-e" --prefix frame --colors=1 > "$EV/render-e.log" 2>&1

herdr pane list > "$EV/panes-after.json" || exit 3
herdr pane layout > "$EV/layout-after.json" || exit 3

python3 - "$EV" <<'PYEOF'
import json, re, sys, os
ev = sys.argv[1]
ANSI = re.compile(r'\x1b\[[0-9;?]*[a-zA-Z]')

def load_frames(d):
    out = []
    p = os.path.join(ev, d)
    for f in sorted(os.listdir(p)):
        if f.startswith("frame-") and f.endswith(".txt"):
            txt = ANSI.sub("", open(os.path.join(p, f)).read())
            out.append((f, txt.split("\n")))
    return out

def is_switcher(lines):
    # The section row's rule fill (" workspaces────") or the close button
    # ("│ close") on line 0 — the switcher's rendered geometry.
    for l in lines:
        if l.startswith(" workspaces─"):
            return True
    if len(lines) > 0 and "│ close" in lines[0]:
        return True
    return False

def header_two_row(lines):
    # Line 1 carries the button's second row ("│ switch" — herdr
    # label_y = area.y + 1) and line 0 carries the button's top border.
    if len(lines) < 2:
        return False
    return ("│ switch" in lines[1]) and ("│" in lines[0])

def summary_line(lines):
    if len(lines) < 2:
        return False
    return any(s in lines[1] for s in ("no agents", "all idle", "working", "blocked", "done"))

res = {}
fa = load_frames("frames-a")
fb = load_frames("frames-b")
fc = load_frames("frames-c")
fd = load_frames("frames-d")
fe = load_frames("frames-e")

# Run A: the final frame is the OPEN switcher (tap target); earlier frames
# carry the 2-row mobile header + the agent summary.
res["a_last_is_switcher"] = bool(fa) and is_switcher(fa[-1][1])
res["a_switcher_items"] = bool(fa) and any(l.startswith(" workspaces─") for l in fa[-1][1])
res["a_header_2row_earlier"] = any(header_two_row(l) for _, l in fa[:-1])
res["a_summary_earlier"] = any(summary_line(l) for _, l in fa[:-1])

# Run B: the final frame is the desktop (item tap closed the switcher);
# a mid frame is the open switcher.
res["b_last_is_desktop"] = bool(fb) and not is_switcher(fb[-1][1])
res["b_switcher_mid"] = any(is_switcher(l) for _, l in fb[:-1])
res["b_header_2row_last"] = bool(fb) and header_two_row(fb[-1][1])

# Run C: the final frame is the desktop (close tap).
res["c_last_is_desktop"] = bool(fc) and not is_switcher(fc[-1][1])
res["c_switcher_mid"] = any(is_switcher(l) for _, l in fc[:-1])
res["c_header_2row_last"] = bool(fc) and header_two_row(fc[-1][1])

# Run D: keyboard open — the final frame IS the switcher.
res["d_last_is_switcher"] = bool(fd) and is_switcher(fd[-1][1])

# Run E: keyboard open + esc — the final frame is the desktop 2-row header
# carrying the mode-bar note the keyboard path set.
res["e_last_is_desktop"] = bool(fe) and not is_switcher(fe[-1][1])
res["e_header_2row_last"] = bool(fe) and header_two_row(fe[-1][1])
res["e_keyboard_note"] = bool(fe) and any("switcher — j/k" in l for l in fe[-1][1])

# Preservation.
lb = json.load(open(os.path.join(ev, "layout-before.json")))["result"]["layout"]
la = json.load(open(os.path.join(ev, "layout-after.json")))["result"]["layout"]
res["focus_preserved"] = lb["focused_pane_id"] == la["focused_pane_id"]
res["zoom_preserved"] = lb.get("zoomed") == la.get("zoomed")
pb = {p["pane_id"] for p in json.load(open(os.path.join(ev, "panes-before.json")))["result"]["panes"]}
pa = {p["pane_id"] for p in json.load(open(os.path.join(ev, "panes-after.json")))["result"]["panes"]}
res["panes_preserved"] = pb == pa

ok = all(res.values())
for k in sorted(res):
    print(f"{k}={str(res[k]).lower()}")
print(f"VERDICT tap_open={str(res['a_last_is_switcher']).lower()} item_tap_close={str(res['b_last_is_desktop'] and res['b_switcher_mid']).lower()} close_tap={str(res['c_last_is_desktop'] and res['c_switcher_mid']).lower()} keyboard_open={str(res['d_last_is_switcher']).lower()} keyboard_close={str(res['e_last_is_desktop'] and res['e_keyboard_note']).lower()} header_2row={str(res['a_header_2row_earlier'] and res['b_header_2row_last']).lower()} agent_summary={str(res['a_summary_earlier']).lower()} focus={str(res['focus_preserved']).lower()} zoom={str(res['zoom_preserved']).lower()} panes={str(res['panes_preserved']).lower()}")
print(f"frames: a={len(fa)} b={len(fb)} c={len(fc)} d={len(fd)} e={len(fe)}")
sys.exit(0 if ok else 1)
PYEOF
RC=$?
printf 'proof-exit=%s\n' "$RC"
exit "$RC"