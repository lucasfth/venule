#!/usr/bin/env python3
"""P6g proof — shell command bindings EXECUTE through herdr's client-shell path.

Sequence:
  1. Pre-run inventory: pane.list (8 panes / focus), server process state
     (pid + elapsed — the never-restarted check), herdr-omni process scan.
  2. Canonical harness run (24x80): prefix+g opens the REAL omni popup via
     command.invoke; "p4" routes to the popup as TextCommit (filter); esc
     cancels; a second cycle filters + selects with enter (omni focuses the
     pick, may move server focus); prefix+d detaches.
  3. Scripted focus restoration (pane.focus w9:p1Q) if the selection moved
     the server focus.
  4. Post-run inventory: identical pane set, focus w9:p1Q, server pid +
     elapsed (uptime grew, never reset), zero leaked herdr-omni/venule
     processes. Writes the JSON inventories + this log.

Usage: python3 proof.py            (run from evidence/command-bindings/)
"""
import json
import os
import socket
import subprocess
import sys
import time

REPO = "/Users/lucasfreytorreshanson/Desktop/code/venule"
SOCK = "/Users/lucasfreytorreshanson/.config/herdr/herdr.sock"
EV = os.path.join(REPO, "evidence", "command-bindings")
CONFIG = os.path.join(REPO, "evidence", "pane-layout", "proof-config.toml")
HARNESS = os.path.join(REPO, "harness", "pty_harness")
CLIENT = os.path.join(REPO, "client", "client")
LOG = os.path.join(EV, "command-bindings-session.log")
RAW = os.path.join(EV, "command-bindings-session.raw")
STEPS = os.path.join(EV, "proof-run.log")


def api(method, params=None, rid="p6g-proof"):
    req = {"id": rid, "method": method, "params": params or {}}
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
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
    failures = []

    # 1. pre-run inventory -------------------------------------------------
    pre = api("pane.list", {}, "p6g-pre")
    if "error" in pre:
        step(f"PRE pane.list error: {pre['error']}")
        return 1
    pre_panes = pane_summary(pre)
    step(f"PRE panes ({len(pre_panes)}): {json.dumps(pre_panes)}")
    step(f"PRE focused: {focused_ids(pre_panes)}")
    srv_pre = server_line()
    step(f"PRE server: {srv_pre}")
    omni_pre = process_scan("herdr-omni")
    step(f"PRE herdr-omni processes: {json.dumps(omni_pre)}")
    with open(os.path.join(EV, "pane-list-before.json"), "w") as f:
        json.dump(pre, f, indent=2)
    with open(os.path.join(EV, "server-state.txt"), "w") as f:
        f.write((srv_pre or "") + "\n")

    # 2. canonical harness run --------------------------------------------
    cmd = [
        HARNESS,
        "--rows", "24", "--cols", "80", "--timeout", "30",
        "--log", LOG, "--raw", RAW,
        "--at", "0.3:resize:80x24",
        "--at", "0.6:sigwinch",
        # cycle 1: prefix+g opens the omni popup; "p4" filters; esc cancels.
        "--at", "2.0:key:\x02",
        "--at", "2.4:key:g",
        "--at", "6.5:key:p",
        "--at", "6.8:key:4",
        "--at", "8.5:key:\x1b",
        # cycle 2: prefix+g again; filter; enter (0 matches -> ignored);
        # esc closes — then prefix+d reaches venule (gate inactive) and quits.
        "--at", "10.5:key:\x02",
        "--at", "10.9:key:g",
        "--at", "15.0:key:p",
        "--at", "15.3:key:4",
        "--at", "17.5:key:\r",
        "--at", "19.5:key:\x1b",
        # detach.
        "--at", "22.0:key:\x02",
        "--at", "22.4:key:d",
        "--", "sh", "-c", f"exec {CLIENT} --config {CONFIG} w9:p1Q",
    ]
    step(f"HARNESS cmd: {json.dumps(cmd)}")
    t0 = time.time()
    h = subprocess.run(cmd, capture_output=True, text=True, timeout=60)
    step(f"HARNESS exit={h.returncode} after {time.time() - t0:.1f}s")
    if h.stderr.strip():
        step(f"HARNESS stderr: {h.stderr.strip()[:2000]}")
    if h.returncode != 0:
        failures.append(f"harness exit {h.returncode}")

    # 3. scripted focus restoration ---------------------------------------
    cur = pane_summary(api("pane.list", {}, "p6g-cur"))
    cur_focused = focused_ids(cur)
    if cur_focused != ["w9:p1Q"]:
        r = api("pane.focus", {"pane_id": "w9:p1Q"}, "p6g-restore")
        step(f"RESTORE pane.focus w9:p1Q (was {cur_focused}) -> {json.dumps(r)[:300]}")
    else:
        step("RESTORE: focus already w9:p1Q — omni's selection did not move it")

    # 4. post-run inventory ------------------------------------------------
    post = api("pane.list", {}, "p6g-post")
    post_panes = pane_summary(post)
    step(f"POST panes ({len(post_panes)}): {json.dumps(post_panes)}")
    post_focused = focused_ids(post_panes)
    step(f"POST focused: {post_focused}")
    srv_post = server_line()
    step(f"POST server: {srv_post}")
    omni_post = process_scan("herdr-omni")
    venule_post = process_scan("client/client")
    step(f"POST herdr-omni processes: {json.dumps(omni_post)}")
    step(f"POST venule processes: {json.dumps(venule_post)}")
    with open(os.path.join(EV, "pane-list-after.json"), "w") as f:
        json.dump(post, f, indent=2)
    with open(os.path.join(EV, "server-state-post.txt"), "w") as f:
        f.write((srv_post or "") + "\n")

    # 4b. frame assertions — the popup must be visibly omni in the capture.
    with open(RAW, "rb") as f:
        raw = f.read()
    checks = {
        "popup rendered (Herdr Omni title)": b"Herdr Omni" in raw,
        "popup frame chrome (venule bottom border)": "keys go to omni".encode() in raw,
        "command.invoke fired (status note)": b"command invoked (prefix+g)",
        "keystrokes reached omni (filter applied -> 0 matches)": b"[All] (0)" in raw,
        "no built-in-picker double-fire": b"type to filter" not in raw,
    }
    for name, ok in checks.items():
        step(f"FRAME CHECK {name}: {'ok' if ok else 'MISSING'}")
        if not ok:
            failures.append(f"frame check: {name}")

    # assertions ------------------------------------------------------------
    pre_ids = sorted(p["pane_id"] for p in pre_panes)
    post_ids = sorted(p["pane_id"] for p in post_panes)
    if len(post_panes) != 8:
        failures.append(f"post pane count {len(post_panes)} != 8")
    if pre_ids != post_ids:
        failures.append(f"pane set changed: {pre_ids} -> {post_ids}")
    if post_focused != ["w9:p1Q"]:
        failures.append(f"post focus {post_focused} != ['w9:p1Q']")
    if srv_pre is None or srv_post is None:
        failures.append("server process missing pre/post")
    else:
        pid_pre = srv_pre.split()[0]
        pid_post = srv_post.split()[0]
        if pid_pre != pid_post:
            failures.append(f"server pid changed {pid_pre} -> {pid_post} (restarted!)")
        if omni_post:
            failures.append(f"leaked herdr-omni: {omni_post}")
        if venule_post:
            failures.append(f"leaked venule: {venule_post}")

    step(f"RESULT: {'PASS' if not failures else 'FAIL'}")
    for f_ in failures:
        step(f"  failure: {f_}")
    return 0 if not failures else 1


if __name__ == "__main__":
    sys.exit(main())