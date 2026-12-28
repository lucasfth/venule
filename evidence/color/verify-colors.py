#!/usr/bin/env python3
"""P6f color proof verifier — runs against evidence/color/ artifacts.

Checks, in order:
 1. preservation: pane/tab inventories before vs after (identical pane_id
    sets, focus w9:p1Q, scratch tab w9:t5H present mid-run, gone after);
 2. server never restarted (pid + elapsed bracket);
 3. raw capture: venule's herdr-style SGR runs, legacy highlight shapes,
    and the five pane-color regions of the seeded printf output;
 4. frames: monochrome render (default) vs color render (--colors=1) —
    identical keys, SGR-stripped color frames == monochrome frames
    byte-for-byte, and each colored word's preceding SGR run in the
    grid-view and copy-view output rows.
"""
import glob, json, os, re, sys
from collections import Counter

ROOT = os.path.dirname(os.path.abspath(__file__))
SGR = re.compile(r'\x1b\[([0-9;:]*)m')
FAILS = []

def check(name, ok, detail=""):
    print(("PASS " if ok else "FAIL ") + name + ((" — " + detail) if detail else ""))
    if not ok:
        FAILS.append(name)

# 1. preservation
def panes(tag):
    p = json.load(open(f"{ROOT}/pane-list-{tag}.json"))["result"]["panes"]
    ids = sorted(x["pane_id"] for x in p)
    foc = sorted(x["pane_id"] for x in p if x.get("focused"))
    return ids, foc
def tabs(tag):
    t = json.load(open(f"{ROOT}/tab-list-{tag}.json"))["result"]
    return sorted(x.get("tab_id", "?") for x in t.get("tabs", []))

b_ids, b_foc = panes("before")
a_ids, a_foc = panes("after")
m_ids, m_foc = panes("mid")
check("before: 8 panes, focus w9:p1Q", len(b_ids) == 8 and b_foc == ["w9:p1Q"], f"{len(b_ids)} panes focus={b_foc}")
check("after: identical pane_id set", a_ids == b_ids, " ".join(a_ids))
check("after: focus w9:p1Q", a_foc == ["w9:p1Q"], str(a_foc))
check("mid: scratch pane present (9 panes)", len(m_ids) == 9 and "w9:p95" in m_ids, " ".join(m_ids))
check("tabs: before/after 2, mid 3 (w9:t5H scratch)",
      tabs("before") == ["w6:t1", "w9:t1"] and tabs("after") == ["w6:t1", "w9:t1"]
      and tabs("mid") == ["w6:t1", "w9:t1", "w9:t5H"],
      f"before={tabs('before')} mid={tabs('mid')} after={tabs('after')}")

# 2. server never restarted
pre = open(f"{ROOT}/server-state.txt").read()
post = open(f"{ROOT}/server-state-post.txt").read()
check("server pid 25951 bracketed", "25951" in pre and "25951" in post,
      pre.strip().splitlines()[-1][:80] + " -> " + post.strip().splitlines()[-1][:80])

# 3. raw capture
raw = open(f"{ROOT}/color-session.raw", "rb").read().decode("utf-8", "replace")
herdr_runs = re.findall(r'\x1b\[0;[0-9;:]+m', raw)
check("raw: herdr-style SGR runs present", len(herdr_runs) > 1000, f"{len(herdr_runs)} runs")
check("raw: legacy highlight shapes preserved",
      raw.count("\x1b[7m") > 0 and raw.count("\x1b[27m") > 0,
      f"7m={raw.count(chr(27)+'[7m')} 27m={raw.count(chr(27)+'[27m')}")
WORDS = {
    "RED16": "\x1b[0;38;5;1;49m",
    "STYLED": "\x1b[0;1;4;39;49m",
    "C256FG": "\x1b[0;38;5;204;49m",
    "SEARCHME": "\x1b[0;39;48;5;22m",
    "TRUE24BG": "\x1b[0;39;48;2;0;0;128m",
}
for w, run in WORDS.items():
    # the output row occurrence: run immediately precedes the word
    check(f"raw: {w} rendered as {run!r}", (run + w) in raw, f"count={raw.count(run + w)}")
check("raw: selection composed over red (REVERSED+fg idx1)",
      "\x1b[0;7;38;5;1;49mRED16" in raw, f"count={raw.count(chr(27)+'[0;7;38;5;1;49mRED16')}")
check("raw: selection composed over bold+underline cell",
      "\x1b[0;1;4;7;39;49mSTYLED" in raw)
check("raw: selection composed over 24-bit bg (bg preserved)",
      "\x1b[0;7;39;48;2;0;0;128mTRUE24BG" in raw)
check("raw: current match REPLACES pane bg (yellow+bold over bg-22)",
      "\x1b[0;1;39;43mSEARCHME" in raw)
check("raw: non-current match over colored cell (yellow bg)",
      "\x1b[0;39;43mSEARCHME" in raw)
check("raw: legacy selection on default cell (space)",
      "\x1b[7m \x1b[27m" in raw)

# 4. frames
mono = {os.path.basename(f).split("-")[1]: open(f).read()
        for f in sorted(glob.glob(f"{ROOT}/frames/frame-*.txt"))}
color = {os.path.basename(f).split("-")[1]: open(f).read()
         for f in sorted(glob.glob(f"{ROOT}/frames-color/frame-*.txt"))}
check("frames: mono and color key sets identical", set(mono) == set(color),
      f"{len(mono)} vs {len(color)}")
mism = [n for n in mono if n in color and SGR.sub("", color[n]) != mono[n]]
check("frames: SGR-stripped color == monochrome byte-for-byte", not mism, f"mismatches={mism}")

def output_row_runs(frame_text, word):
    """The SGR run immediately preceding `word` in the color output row
    (the row whose stripped text starts with 'RED16 STYLED')."""
    sgr_stripped = SGR.sub("", frame_text)
    for line, sline in zip(frame_text.split("\n"), sgr_stripped.split("\n")):
        if sline.strip("│┌└─ ").startswith("RED16 STYLED"):
            j = line.find(word)
            if j < 0:
                return None
            pre = line[:j]
            k = pre.rfind("\x1b[")
            return pre[k:] if k >= 0 else None
    return None

for tag, frame in [("grid-view", "11"), ("copy-view", "14")]:
    text = color[frame]
    for w, want in WORDS.items():
        got = output_row_runs(text, w)
        check(f"frames: {tag} frame {frame} {w} run", got == want, f"got={got!r}")

# search + selection frames
check("frames: frame 17 non-current match over colored SEARCHME",
      "\x1b[0;39;43mSEARCHME" in color["17"])
check("frames: frame 18 current match bold+yellow over colored SEARCHME",
      "\x1b[0;1;39;43mSEARCHME" in color["18"])
check("frames: frame 19 linewise selection composed over colored row",
      "\x1b[0;7;38;5;1;49mRED16" in color["19"] and "\x1b[0;7;38;5;204;49mC256FG" in color["19"])
check("frames: frame 19 status carries selection range + search total",
      "r3-3 1L sel" in SGR.sub("", color["19"]) and "SEARCHME 2/2" in SGR.sub("", color["19"]))

print()
if FAILS:
    print(f"{len(FAILS)} FAILED: {FAILS}")
    sys.exit(1)
print("ALL CHECKS PASSED")
