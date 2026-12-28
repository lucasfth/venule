#!/usr/bin/env python3
"""P6f grounding probe: what does pane.read format=ansi actually return?

Read-only against the live herdr server except one scripted scratch tab
(focus:false), closed at the end. Mirrors the venule api.blood protocol:
newline-delimited JSON over ~/.config/herdr/herdr.sock, one request per
connection, server closes after each response.
"""
import json, os, socket, sys, time

SOCK = os.path.expanduser("~/.config/herdr/herdr.sock")

def api(method, params, rid="probe"):
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(SOCK)
    req = json.dumps({"id": rid, "method": method, "params": params}) + "\n"
    s.sendall(req.encode())
    buf = b""
    while True:
        chunk = s.recv(262144)
        if not chunk:
            break
        buf += chunk
    s.close()
    return json.loads(buf.decode())

def show(name, text):
    print(f"===== {name} ({len(text)} chars) =====")
    # Render escapes visibly: ESC -> <ESC>, and show repr of first 1200 chars.
    vis = text.replace("\x1b", "<ESC>")
    print(repr(vis[:1600]))
    print(f"===== end {name} =====")
    print()

def main():
    out = {}
    pl = api("pane.list", {})
    panes = pl["result"]["panes"]
    print(f"baseline: {len(panes)} panes; focused:",
          [p["pane_id"] for p in panes if p.get("focused")])

    created = api("tab.create", {"label": "venule-p6f-probe", "focus": False})
    tab_id = created["result"]["tab"]["tab_id"]
    pane_id = created["result"]["root_pane"]["pane_id"]
    print(f"scratch: tab={tab_id} pane={pane_id}")

    # Generate colored output: 16-color, bold, dim, italic, underline, blink,
    # inverse, 256-color, truecolor, plus a plain line for baseline.
    cmd = (
        "printf '\\x1b[31mRED16\\x1b[0m \\x1b[32mGREEN16\\x1b[0m "
        "\\x1b[1mBOLD\\x1b[22m \\x1b[2mDIM\\x1b[22m "
        "\\x1b[3mITALIC\\x1b[23m \\x1b[4mUNDER\\x1b[24m "
        "\\x1b[5mBLINK\\x1b[25m \\x1b[7mINVERSE\\x1b[27m "
        "\\x1b[38;5;204C256FG\\x1b[0m \\x1b[48;5;22mC256BG\\x1b[0m "
        "\\x1b[38;2;255;128;0TRUE24FG\\x1b[0m \\x1b[48;2;0;0;128TRUE24BG\\x1b[0m "
        "\\x1b[91mBRIGHTRED\\x1b[0m PLAINTAIL\\n'"
    )
    api("pane.send_text", {"pane_id": pane_id, "text": cmd})
    api("pane.send_keys", {"pane_id": pane_id, "keys": ["enter"]})

    ansi = None
    txt = None
    for i in range(300):
        r = api("pane.read", {"pane_id": pane_id, "source": "visible",
                              "format": "ansi", "lines": 30, "strip_ansi": False})
        t = r["result"]["read"]["text"]
        # The echoed command line carries LITERAL backslash-x-1-b text; the
        # EXECUTED printf output carries real ESC (0x1b) bytes. Require both
        # the marker and a real ESC so we capture the styled screen, not echo.
        if "\x1b[" in t and "PLAINTAIL" in t:
            ansi = t
            r2 = api("pane.read", {"pane_id": pane_id, "source": "visible",
                                   "format": "text", "lines": 30, "strip_ansi": True})
            txt = r2["result"]["read"]["text"]
            print(f"styled output visible after {i} poll(s); format echo:",
                  r["result"]["read"]["format"])
            break
        time.sleep(0.1)
    if ansi is None:
        print("MARKER NEVER APPEARED", file=sys.stderr)
        api("tab.close", {"tab_id": tab_id})
        sys.exit(1)

    show("format=ansi visible", ansi)
    show("format=text visible", txt or "")

    with open(os.path.join(os.path.dirname(__file__), "probe-ansi-visible.txt"), "w") as f:
        f.write(ansi)
    with open(os.path.join(os.path.dirname(__file__), "probe-text-visible.txt"), "w") as f:
        f.write(txt or "")
    # Byte-level: the exact ESC positions in the ansi text.
    with open(os.path.join(os.path.dirname(__file__), "probe-ansi-escapes.txt"), "w") as f:
        f.write(json.dumps(ansi))  # JSON-escaped: \u001b visible

    closed = api("tab.close", {"tab_id": tab_id})
    print("tab.close:", closed["result"])
    pl2 = api("pane.list", {})
    still = [p["pane_id"] for p in pl2["result"]["panes"] if p["pane_id"] == pane_id]
    print(f"scratch gone: {not still}; panes now: {len(pl2['result']['panes'])}")
    focused2 = [p["pane_id"] for p in pl2["result"]["panes"] if p.get("focused")]
    print("focused after:", focused2)

if __name__ == "__main__":
    main()