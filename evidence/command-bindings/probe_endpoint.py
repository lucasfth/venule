#!/usr/bin/env python3
"""P6g grounding probe — herdr CLIENT-SHELL ENDPOINT protocol on
herdr-client.sock, verified against the live 0.9.5 server (pid 1672).

Wire format (grounded in herdr-src + bincode 2.0.1 empirical encoding):
  frame = [u32LE len][bincode payload]
  bincode 2.0.1 standard config — width-classed integers:
    v <= 250        -> [v]
    v <= 65535      -> [0xfb][u16LE]
    v <= 2^32-1     -> [0xfc][u32LE]
    else            -> [0xfd][u64LE]
  (applies to u8/u16/u32/u64 fields, String/Vec lengths, enum variant tags)
  bool = 1 byte; Option<T> = 1-byte tag (0/1) + T.
  ClientMessage::EndpointControl = tag 20 {kind, data}
  ClientMessage::ClientShellPopupInput = tag 14 {terminal_id, events}
  ClientPaneInputEvent::TextCommit = tag 1
  ServerMessage::EndpointControl = tag 20 {kind, data: JSON}
  ServerMessage::PaneSurface = tag 13 (struct; popup = 7th field)

Plan: hello -> welcome -> open the omni popup via the herdr CLI (exactly
what the [[keys.command]] binding runs) -> capture the PaneSurface ->
decode the popup cells (omni's own UI) -> TextCommit a filter string ->
confirm the cells change -> popup.close. Baseline/final: 8 panes, w9:p1Q.
"""
import json
import socket
import struct
import subprocess
import sys
import time

API_SOCK = "/Users/lucasfreytorreshanson/.config/herdr/herdr.sock"
CLIENT_SOCK = "/Users/lucasfreytorreshanson/.config/herdr/herdr-client.sock"


# --- bincode 2.0.1 width-classed reader/writer ------------------------------

def wc_encode(n: int) -> bytes:
    if n <= 250:
        return bytes([n])
    if n <= 0xFFFF:
        return b"\xfb" + struct.pack("<H", n)
    if n <= 0xFFFFFFFF:
        return b"\xfc" + struct.pack("<I", n)
    return b"\xfd" + struct.pack("<Q", n)


class Reader:
    def __init__(self, buf: bytes):
        self.b = buf
        self.i = 0

    def _take(self, n: int) -> bytes:
        out = self.b[self.i:self.i + n]
        self.i += n
        return out

    def int(self) -> int:
        first = self.b[self.i]
        if first < 0xFB:
            self.i += 1
            return first
        if first == 0xFB:
            v = struct.unpack_from("<H", self.b, self.i + 1)[0]
            self.i += 3
            return v
        if first == 0xFC:
            v = struct.unpack_from("<I", self.b, self.i + 1)[0]
            self.i += 5
            return v
        v = struct.unpack_from("<Q", self.b, self.i + 1)[0]
        self.i += 9
        return v

    def u8(self) -> int:
        return self.int()

    def u16(self) -> int:
        return self.int()

    def u32(self) -> int:
        return self.int()

    def u64(self) -> int:
        return self.int()

    def boolean(self) -> bool:
        return self._take(1)[0] != 0

    def string(self) -> str:
        n = self.int()
        return self._take(n).decode("utf-8", "replace")

    def opt_tag(self) -> bool:
        return self._take(1)[0] != 0


def frame(body: bytes) -> bytes:
    return struct.pack("<I", len(body)) + body


def wc_str(s: str) -> bytes:
    b = s.encode()
    return wc_encode(len(b)) + b


def endpoint_control(kind: str, data: str) -> bytes:
    return frame(bytes([20]) + wc_str(kind) + wc_str(data))


def popup_input_text(terminal_id: str, text: str) -> bytes:
    # ClientShellPopupInput{terminal_id, events:[TextCommit(text)]}
    events = bytes([1]) + wc_str(text)  # Vec len 1, TextCommit tag 1
    body = bytes([14]) + wc_str(terminal_id) + wc_encode(1) + events
    return frame(body)


def read_frame(sock: socket.socket, timeout: float):
    sock.settimeout(timeout)
    head = b""
    while len(head) < 4:
        chunk = sock.recv(4 - len(head))
        if not chunk:
            return None
        head += chunk
    (n,) = struct.unpack("<I", head)
    buf = b""
    while len(buf) < n:
        chunk = sock.recv(min(65536, n - len(buf)))
        if not chunk:
            return None
        buf += chunk
    return buf


# --- PaneSurface decode (up to popup; graphics skipped) ---------------------

def decode_framedata(r: Reader) -> dict:
    f = {}
    ncell = r.int()
    cells = []
    for _ in range(ncell):
        c = {}
        c["symbol"] = r.string()
        c["fg"] = r.u32()
        c["bg"] = r.u32()
        c["modifier"] = r.u16()
        c["skip"] = r.boolean()
        c["hyperlink"] = r.u32() if r.opt_tag() else None
        cells.append(c)
    f["cells"] = cells
    f["width"] = r.u16()
    f["height"] = r.u16()
    if r.opt_tag():
        f["cursor"] = (r.u16(), r.u16(), r.boolean(), r.u8())
    else:
        f["cursor"] = None
    nhl = r.int()
    f["hyperlinks"] = [r.string() for _ in range(nhl)]
    f["graphics"] = r._take(r.int())
    return f


def decode_rect(r: Reader):
    return (r.u16(), r.u16(), r.u16(), r.u16())


def decode_popup(r: Reader) -> dict:
    pop = {}
    pop["terminal_id"] = r.string()
    pop["title"] = r.string()
    for key in ("width", "height"):
        if r.opt_tag():
            tag = r.u8()
            pop[key] = ("cells", r.u16()) if tag == 0 else ("percent", r.u8())
        else:
            pop[key] = None
    pop["frame"] = decode_framedata(r)
    pop["mouse_reporting"] = r.boolean()
    pop["sgr_pixel_mouse"] = r.boolean()
    pop["pixel_width"] = r.u32()
    pop["pixel_height"] = r.u32()
    return pop


def decode_pane_surface(r: Reader) -> dict:
    s = {}
    s["boot_id"] = r.string()
    s["projection_revision"] = r.u64()
    s["surface_revision"] = r.u64()
    s["frame"] = decode_framedata(r)
    for _ in range(r.int()):  # panes
        r.string()  # pane_id
        r.u64()  # content_revision
        decode_rect(r)
        decode_rect(r)
        if r.opt_tag():
            decode_rect(r)
        if r.opt_tag():
            r.u64(); r.u64(); r.u64()
        r.boolean(); r.boolean(); r.boolean(); r.boolean()
        r.u32(); r.u32()
    for _ in range(r.int()):  # splits
        r.u8()  # direction tag
        r.u16()  # pos
        decode_rect(r)
        decode_rect(r)
        for _ in range(r.int()):
            r.boolean()
    s["popup"] = decode_popup(r) if r.opt_tag() else None
    return s


def render_rows(f: dict, max_rows: int = 40) -> str:
    lines = []
    for row in range(min(f["height"], max_rows)):
        cells = f["cells"][row * f["width"]:(row + 1) * f["width"]]
        lines.append("".join(c["symbol"] for c in cells).rstrip())
    return "\n".join(lines)


def api(method: str, params: dict, rid: str) -> dict:
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.connect(API_SOCK)
    s.sendall((json.dumps({"id": rid, "method": method, "params": params}) + "\n").encode())
    buf = b""
    s.settimeout(5)
    try:
        while True:
            chunk = s.recv(262144)
            if not chunk:
                break
            buf += chunk
    except socket.timeout:
        pass
    s.close()
    return json.loads(buf.decode()) if buf else {}


def main() -> int:
    base = api("pane.list", {}, "p6g-ep2-base")
    base_ids = sorted(p["pane_id"] for p in base.get("result", {}).get("panes", []))
    print(f"baseline panes ({len(base_ids)}): {base_ids}")

    sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    sock.connect(CLIENT_SOCK)
    hello = {
        "generation": 1, "cell_width_px": 8, "cell_height_px": 16,
        "surface_size": {"cols": 80, "rows": 24},
        "pixel_mouse": False, "direct_graphics": False,
        "endpoint_keybindings": False, "mouse_capture": False,
        "surface_active": True, "surface_reuse": False,
        "surface_delta": False, "surface_scroll": False,
        "snapshot_codecs": ["shell.snapshot.v1"],
        "surface_codecs": ["shell.surface.v1"],
        "input_codecs": ["shell.input.semantic.v1"],
        "blob_codecs": ["shell.blob.v1"],
    }
    sock.sendall(endpoint_control("endpoint.hello.v1", json.dumps(hello)))

    snapshot = None
    first_surface = None

    def drain(seconds: float, label: str, stop_on_popup: bool = False):
        nonlocal snapshot, first_surface
        end = time.time() + seconds
        popup = None
        while time.time() < end:
            payload = read_frame(sock, timeout=max(0.25, end - time.time()))
            if payload is None:
                print(f"[{label}] connection closed")
                return popup
            r = Reader(payload)
            tag = r.int()
            if tag == 20:
                kind = r.string()
                data = r.string()
                if kind == "endpoint.welcome.v1":
                    w = json.loads(data)
                    print(f"[{label}] WELCOME v{w.get('server_version')} "
                          f"error={json.dumps(w.get('error'))} methods={len(w.get('methods', []))}")
                elif kind == "shell.snapshot.v1":
                    snapshot = json.loads(data)
                    cmds = snapshot.get("commands", [])
                    print(f"[{label}] SNAPSHOT rev={snapshot.get('revision')} "
                          f"commands={json.dumps(cmds)[:400]}")
                else:
                    print(f"[{label}] EndpointControl kind={kind} data[:120]={data[:120]}")
            elif tag == 13:
                s = decode_pane_surface(r)
                print(f"[{label}] PaneSurface rev={s['surface_revision']} "
                      f"frame={s['frame']['width']}x{s['frame']['height']} "
                      f"panes={len(base_ids)} popup={'YES' if s['popup'] else 'no'}")
                if first_surface is None:
                    first_surface = s
                if s["popup"]:
                    popup = s["popup"]
                    if stop_on_popup:
                        return popup
            elif tag == 12:
                print(f"[{label}] ClientShellSnapshot(bincode) — legacy variant")
            else:
                print(f"[{label}] ServerMessage tag={tag} len={len(payload)} "
                      f"head={payload[:24].hex()}")
        return popup

    drain(2.5, "post-hello")

    r = subprocess.run(
        ["/opt/homebrew/bin/herdr", "plugin", "pane", "open",
         "--plugin", "herdr-omni", "--entrypoint", "picker"],
        capture_output=True, text=True, timeout=15,
    )
    print("\nplugin pane open rc:", r.returncode, r.stdout.strip()[:120])

    pop = drain(4.0, "after-open", stop_on_popup=True)
    if pop is None:
        print("NO POPUP SURFACE — dumping whatever arrived is done above")
        api("popup.close", {}, "p6g-ep2-close-x")
        sock.close()
        return 1

    print(f"\npopup terminal_id={pop['terminal_id']} title={pop['title']!r} "
          f"size={pop['width']}/{pop['height']} frame={pop['frame']['width']}x{pop['frame']['height']}")
    print("--- POPUP FRAME (omni's own UI) ---")
    print(render_rows(pop["frame"], 45))
    print("--- END ---")

    before = render_rows(pop["frame"])
    sock.sendall(popup_input_text(pop["terminal_id"], "p4"))
    time.sleep(0.8)
    pop2 = drain(3.0, "after-type", stop_on_popup=True)
    if pop2:
        after = render_rows(pop2["frame"])
        print("--- POPUP FRAME AFTER TextCommit('p4') ---")
        print(after and "\n".join(after.splitlines()[:45]))
        print("--- END ---")
        print("cells changed:", before != after)
    else:
        print("no surface after typing")

    cl = api("popup.close", {}, "p6g-ep2-close")
    print("\npopup.close ->", json.dumps(cl)[:120])
    time.sleep(0.4)
    drain(1.0, "after-close")
    sock.close()

    final = api("pane.list", {}, "p6g-ep2-final")
    final_ids = sorted(p["pane_id"] for p in final.get("result", {}).get("panes", []))
    focused = [p["pane_id"] for p in final.get("result", {}).get("panes", []) if p["focused"]]
    print(f"\nfinal panes ({len(final_ids)}): {final_ids} focused={focused}")
    print("baseline == final:", base_ids == final_ids)
    if snapshot:
        print("snapshot commands (grounding for command.invoke):")
        for c in snapshot.get("commands", []):
            print("  ", json.dumps(c))
    return 0


if __name__ == "__main__":
    sys.exit(main())