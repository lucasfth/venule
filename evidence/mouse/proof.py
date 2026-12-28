#!/usr/bin/env python3
"""P6h proof — MOUSE support under the Blood PTY harness.

Stages raw mouse escape sequences (the harness --at key mechanism carries
arbitrary bytes) and confirms the three core interactions plus wheel scroll:

  1. CLICK-TO-FOCUS  — a pre-script moves server focus OFF w9:p1Q (to w6:p1);
     a staged SGR left-click on the pane content must move it BACK to w9:p1Q
     (the status note "focus w9:p1Q (click)" is the in-run proof; the
     final click restores focus so the post-run inventory is clean).
  2. DRAG-SELECT (copy mode) — prefix+[ enters copy mode; a staged
     down/drag/drag/up drag-select must grow the selection (status
     "rA-B Nc sel" + reverse-video highlight) and copy_on_select must copy
     it on release (status "copied N chars").
  3. BORDER DRAG-RESIZE — a scratch tab is split, then a staged border
     drag must change the selected pane's rect (status "resized ... WxH").
  4. WHEEL SCROLL — terminal-mode wheel scrolls the pane scrollback
     (status "scrolled w9:p1Q -> off/max"); copy-mode wheel scrolls the
     copy view (frame content shifts).

Also verifies the host mouse-reporting DECSET enable/teardown sequences and
the preservation rule (8 panes, focus w9:p1Q, server never restarted, no
leaks). Frames are replayed via harness/render_capture into frames/.

Usage: python3 proof.py            (run from evidence/mouse/)
"""
import json
import os
import subprocess
import sys
import time

REPO = "/Users/lucasfreytorreshanson/Desktop/code/venule"
SOCK = "/Users/lucasfreytorreshanson/.config/herdr/herdr.sock"
EV = os.path.join(REPO, "evidence", "mouse")
CONFIG = os.path.join(REPO, "evidence", "pane-layout", "proof-config.toml")
HARNESS = os.path.join(REPO, "harness", "pty_harness")
RENDER = os.path.join(REPO, "harness", "render_capture")
CLIENT = os.path.join(REPO, "client", "client")
LOG = os.path.join(EV, "mouse-session.log")
RAW = os.path.join(EV, "mouse-session.raw")
FRAMES = os.path.join(EV, "frames")
STEPS = os.path.join(EV, "proof-run.log")
FOCUS_PANE = "w9:p1Q"
OFF_FOCUS = "w6:p1"  # the pre-script target so click-to-focus is observable


def api(method, params=None, rid="p6h-proof"):
    req = {"id": rid, "method": method, "params": params or {}}
    s = __import__("socket").socket(__import__("socket").AF_UNIX, __import__("socket").SOCK_STREAM)
    s.settimeout(10)
    s.connect(SOCK)
    s.sendall((json.dumps(req) + "\n").encode())
    buf = b""
    while True:
        chunk = s.recv(262144)
        if not chunk:
            break
        buf += chunk
    s.close()
    return json.loads(buf.decode())


def pane_summary(resp):
    panes = resp.get("result", {}).get("panes", [])
    return [
        {"pane_id": p.get("pane_id"), "focused": p.get("focused"), "label": p.get("label")}
        for p in panes
    ]


def focused_ids(panes):
    return [p["pane_id"] for p in panes if p["focused"]]


def server_line():
    out = subprocess.run(
        ["ps", "-ax", "-o", "pid,etime,command"], capture_output=True, text=True
    ).stdout
    for line in out.splitlines():
        if "libexec/herdr-patched" in line and "ps -ax" not in line:
            return line.strip()
    return None


def process_scan(name):
    out = subprocess.run(
        ["ps", "-ax", "-o", "pid,command"], capture_output=True, text=True
    ).stdout
    return [l.strip() for l in out.splitlines() if name in l and "grep" not in l]


def step(msg):
    print(msg, flush=True)
    with open(STEPS, "a") as f:
        f.write(msg + "\n")


def main():
    if os.path.exists(STEPS):
        os.remove(STEPS)
    os.makedirs(FRAMES, exist_ok=True)
    failures = []

    # 1. pre-run inventory -------------------------------------------------
    pre = api("pane.list", {}, "p6h-pre")
    if "error" in pre:
        step(f"PRE pane.list error: {pre['error']}")
        return 1
    pre_panes = pane_summary(pre)
    step(f"PRE panes ({len(pre_panes)}): {json.dumps(pre_panes)}")
    step(f"PRE focused: {focused_ids(pre_panes)}")
    pre_scroll = api("pane.get", {"pane_id": FOCUS_PANE}, "p6h-pre-scroll")
    step(f"PRE {FOCUS_PANE} scroll: {json.dumps(pre_scroll.get('result', {}).get('pane', {}).get('scroll'))}")
    srv_pre = server_line()
    step(f"PRE server: {srv_pre}")
    with open(os.path.join(EV, "pane-list-before.json"), "w") as f:
        json.dump(pre, f, indent=2)
    with open(os.path.join(EV, "server-state.txt"), "w") as f:
        f.write((srv_pre or "") + "\n")

    # 2. pre-script: move focus OFF the attach pane so click-to-focus is
    #    observable (the click must move it back). --------------------------
    r = api("pane.focus", {"pane_id": OFF_FOCUS}, "p6h-pre-script")
    step(f"PRE-SCRIPT pane.focus {OFF_FOCUS} -> {json.dumps(r.get('result', r.get('error')))[:200]}")
    chk = api("pane.list", {}, "p6h-pre-script-chk")
    step(f"PRE-SCRIPT focused: {focused_ids(pane_summary(chk))}")

    # 3. canonical harness run (24x80) -------------------------------------
    # Mouse bytes are staged raw via the --at key mechanism (the harness
    # writes the payload bytes verbatim to the PTY master).
    cmd = [
        HARNESS,
        "--rows", "24", "--cols", "80", "--timeout", "26",
        "--log", LOG, "--raw", RAW,
        "--at", "0.3:resize:80x24",
        "--at", "0.6:sigwinch",
        # (1) CLICK-TO-FOCUS: SGR left down+up on the content area.
        "--at", "2.0:key:\x1b[<0;11;6M",
        "--at", "2.2:key:\x1b[<0;11;6m",
        # (1b) Ctrl+click -> link activation (off a link: handled=false,
        #      still proves the ctrl branch dispatches pane.link.activate).
        "--at", "3.0:key:\x1b[<16;21;8M",
        "--at", "3.2:key:\x1b[<16;21;8m",
        # (4) TERMINAL-MODE WHEEL: up then down (scrollback scroll).
        "--at", "4.0:key:\x1b[<64;10;5M",
        "--at", "4.4:key:\x1b[<65;10;5M",
        # enter copy mode (prefix+[).
        "--at", "5.0:key:\x02",
        "--at", "5.3:key:[",
        # (2) DRAG-SELECT: down (anchor), drag, drag, up (copy_on_select).
        "--at", "6.0:key:\x1b[<0;11;6M",
        "--at", "6.4:key:\x1b[<32;16;9M",
        "--at", "6.8:key:\x1b[<32;22;9M",
        "--at", "7.2:key:\x1b[<0;22;9m",
        # (4b) COPY-MODE WHEEL: scroll the copy view.
        "--at", "8.0:key:\x1b[<64;10;10M",
        "--at", "9.0:key:q",
        # scratch tab for the resize proof: create, select it, split.
        "--at", "10.0:key:\x02",
        "--at", "10.3:key:c",
        "--at", "11.0:key:\x02",
        "--at", "11.3:key:9",
        "--at", "12.0:key:\x02",
        "--at", "12.3:key:|",
        # (3) BORDER DRAG-RESIZE: left border dragged right (shrink),
        #     then right border dragged left (grow).
        "--at", "14.0:key:\x1b[<0;1;13M",
        "--at", "14.4:key:\x1b[<32;6;13M",
        "--at", "14.8:key:\x1b[<0;6;13m",
        "--at", "15.6:key:\x1b[<0;80;13M",
        "--at", "16.0:key:\x1b[<32;75;13M",
        "--at", "16.4:key:\x1b[<0;75;13m",
        # close the scratch tab, re-select the focus pane, FINAL click
        # (restores server focus to w9:p1Q for a clean post-run inventory).
        "--at", "17.5:key:\x02",
        "--at", "17.8:key:X",
        "--at", "18.5:key:\x02",
        "--at", "18.8:key:5",
        "--at", "20.0:key:\x1b[<0;11;6M",
        "--at", "20.2:key:\x1b[<0;11;6m",
        # detach.
        "--at", "22.0:key:\x02",
        "--at", "22.3:key:d",
        "--", "sh", "-c", f"exec {CLIENT} --config {CONFIG} {FOCUS_PANE}",
    ]
    step(f"HARNESS cmd: {json.dumps(cmd)}")
    t0 = time.time()
    h = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    step(f"HARNESS exit={h.returncode} after {time.time() - t0:.1f}s")
    if h.stderr.strip():
        step(f"HARNESS stderr: {h.stderr.strip()[:2000]}")
    if h.returncode != 0:
        failures.append(f"harness exit {h.returncode}")

    # 4. raw-byte evidence checks ------------------------------------------
    with open(RAW, "rb") as f:
        raw = f.read()
    checks = {
        "host mouse DECSET enable (crossterm 1000/1002/1003/1015/1006)":
            b"\x1b[?1000h\x1b[?1002h\x1b[?1003h\x1b[?1015h\x1b[?1006h" in raw,
        "host mouse teardown (herdr clear set)":
            b"\x1b[?1006l\x1b[?1016l\x1b[?1015l" in raw,
        "(1) click-to-focus note":
            b"focus w9:p1Q (click)" in raw,
        "(1b) ctrl+click link activation note":
            b"link activate" in raw,
        "(4) terminal-mode wheel scroll note":
            b"scrolled w9:p1Q ->" in raw,
        "(2) drag-select grew (characterwise selection status)":
            b"c sel" in raw,
        "(2) copy_on_select copied on release":
            b"copied " in raw and b" chars" in raw,
        "(2) reverse-video selection highlight (P6f composed '7' attr)":
            b";7;" in raw or b"\x1b[7m" in raw,
        "(3) border drag-resize changed the rect":
            b"resized w9:p" in raw,
    }
    for name, ok in checks.items():
        step(f"EVIDENCE {name}: {'ok' if ok else 'MISSING'}")
        if not ok:
            failures.append(f"evidence: {name}")

    # 5. frames -------------------------------------------------------------
    fr = subprocess.run(
        [RENDER, "--raw", RAW, "--rows", "24", "--cols", "80",
         "--out", FRAMES, "--colors=1"],
        capture_output=True, text=True, timeout=60,
    )
    nframes = len([x for x in os.listdir(FRAMES) if x.startswith("frame-") and x.endswith(".txt")])
    step(f"FRAMES: render_capture exit={fr.returncode} frames={nframes}")
    if fr.returncode != 0:
        failures.append(f"render_capture exit {fr.returncode}")
    if nframes == 0:
        failures.append("no frames captured")

    # 6. post-run inventory + preservation ---------------------------------
    post = api("pane.list", {}, "p6h-post")
    post_panes = pane_summary(post)
    post_focused = focused_ids(post_panes)
    step(f"POST panes ({len(post_panes)}): {json.dumps(post_panes)}")
    step(f"POST focused: {post_focused}")
    post_scroll = api("pane.get", {"pane_id": FOCUS_PANE}, "p6h-post-scroll")
    step(f"POST {FOCUS_PANE} scroll: {json.dumps(post_scroll.get('result', {}).get('pane', {}).get('scroll'))}")
    with open(os.path.join(EV, "pane-list-after.json"), "w") as f:
        json.dump(post, f, indent=2)

    # scripted focus restoration if the final click did not land on w9:p1Q.
    if post_focused != [FOCUS_PANE]:
        r = api("pane.focus", {"pane_id": FOCUS_PANE}, "p6h-restore")
        step(f"RESTORE pane.focus {FOCUS_PANE} (was {post_focused}) -> {json.dumps(r)[:200]}")
        post = api("pane.list", {}, "p6h-post-restore")
        post_panes = pane_summary(post)
        post_focused = focused_ids(post_panes)
        step(f"POST-RESTORE focused: {post_focused}")

    srv_post = server_line()
    step(f"POST server: {srv_post}")
    venule_post = process_scan("client/client")
    step(f"POST leaked venule: {json.dumps(venule_post)}")

    # assertions ------------------------------------------------------------
    pre_ids = sorted(p["pane_id"] for p in pre_panes)
    post_ids = sorted(p["pane_id"] for p in post_panes)
    if len(post_panes) != 8:
        failures.append(f"post pane count {len(post_panes)} != 8")
    if pre_ids != post_ids:
        failures.append(f"pane set changed: {pre_ids} -> {post_ids}")
    if post_focused != [FOCUS_PANE]:
        failures.append(f"post focus {post_focused} != ['{FOCUS_PANE}']")
    if srv_pre is None or srv_post is None:
        failures.append("server process missing pre/post")
    else:
        pid_pre = srv_pre.split()[0]
        pid_post = srv_post.split()[0]
        if pid_pre != pid_post:
            failures.append(f"server pid changed {pid_pre} -> {pid_post} (restarted!)")
    if venule_post:
        failures.append(f"leaked venule: {venule_post}")

    step(f"RESULT: {'PASS' if not failures else 'FAIL'}")
    for f_ in failures:
        step(f"  failure: {f_}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())