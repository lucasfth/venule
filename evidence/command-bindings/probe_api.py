#!/usr/bin/env python3
"""P6g grounding probe — how the live herdr 0.9.5 server exposes shell
command bindings to a plain-JSON API client (venule's transport).

Read-only except for the scripted scratch: open the omni popup via the
herdr CLI (exactly what the [[keys.command]] binding runs), inspect, then
popup.close. Baseline: 8 panes, focus w9:p1Q.

Usage: python3 probe_api.py
"""
import json
import socket
import subprocess
import sys

SOCK = "/Users/lucasfreytorreshanson/.config/herdr/herdr.sock"


def api(method: str, params: dict | None = None, rid: str = "probe") -> dict:
    req = {"id": rid, "method": method, "params": params or {}}
    line = json.dumps(req) + "\n"
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(SOCK)
    s.sendall(line.encode())
    buf = b""
    while True:
        chunk = s.recv(262144)
        if not chunk:
            break
        buf += chunk
        # one request per connection: server closes after the response
    s.close()
    return json.loads(buf.decode())


def pane_summary(resp: dict) -> list:
    panes = resp.get("result", {}).get("panes", [])
    return [
        {
            "pane_id": p.get("pane_id"),
            "focused": p.get("focused"),
            "label": p.get("label"),
            "agent": p.get("agent"),
        }
        for p in panes
    ]


def main() -> int:
    # 1. baseline
    base = api("pane.list", {}, "p6g-base")
    if "error" in base:
        print("pane.list error:", base["error"])
        return 1
    base_panes = pane_summary(base)
    print(f"BASELINE panes ({len(base_panes)}):")
    for p in base_panes:
        print("  ", json.dumps(p))
    focused = [p["pane_id"] for p in base_panes if p["focused"]]
    print("focused:", focused)

    # 2. does command.invoke exist on the plain API socket? (bogus id)
    inv = api("command.invoke", {"command_id": "cmd_probe_nonexistent_0"}, "p6g-inv")
    print("\ncommand.invoke(bogus id) ->", json.dumps(inv)[:300])

    # 3. open the omni popup exactly as the binding runs it.
    r = subprocess.run(
        [
            "/opt/homebrew/bin/herdr", "plugin", "pane", "open",
            "--plugin", "herdr-omni", "--entrypoint", "picker",
        ],
        capture_output=True,
        text=True,
        timeout=15,
    )
    print("\nherdr plugin pane open rc:", r.returncode)
    print("stdout:", r.stdout.strip()[:400])
    print("stderr:", r.stderr.strip()[:400])

    # 4. inspect server state with the popup open.
    after = api("pane.list", {}, "p6g-after-open")
    after_panes = pane_summary(after)
    print(f"\nAFTER OPEN pane.list ({len(after_panes)}):")
    for p in after_panes:
        print("  ", json.dumps(p))
    new_ids = {p["pane_id"] for p in after_panes} - {p["pane_id"] for p in base_panes}
    print("new pane ids vs baseline:", sorted(new_ids))

    snap = api("session.snapshot", {}, "p6g-snap")
    if "result" in snap:
        r = snap["result"]
        print(
            "\nsession.snapshot: workspaces=%d tabs=%d panes=%d layouts=%d agents=%d"
            % (
                len(r.get("workspaces", [])),
                len(r.get("tabs", [])),
                len(r.get("panes", [])),
                len(r.get("layouts", [])),
                len(r.get("agents", [])),
            )
        )
        snap_ids = {p.get("pane_id") for p in r.get("panes", [])}
        print("snapshot pane ids:", sorted(str(i) for i in snap_ids))
        print("snapshot has 'commands' key:", "commands" in r)
    else:
        print("\nsession.snapshot error:", json.dumps(snap)[:300])

    # 5. try reading a candidate popup pane id (if any new pane appeared).
    for pid in sorted(new_ids):
        rd = api("pane.read", {"pane_id": pid, "source": "visible", "format": "text"}, "p6g-read")
        body = json.dumps(rd)
        print(f"\npane.read({pid}) ->", body[:500])

    # 6. close the popup, verify restoration.
    cl = api("popup.close", {}, "p6g-close")
    print("\npopup.close ->", json.dumps(cl)[:200])
    final = api("pane.list", {}, "p6g-final")
    final_panes = pane_summary(final)
    print(f"\nFINAL panes ({len(final_panes)}):")
    for p in final_panes:
        print("  ", json.dumps(p))
    same = {json.dumps(p, sort_keys=True) for p in final_panes} == {
        json.dumps(p, sort_keys=True) for p in base_panes
    }
    print("baseline == final:", same)
    return 0


if __name__ == "__main__":
    sys.exit(main())