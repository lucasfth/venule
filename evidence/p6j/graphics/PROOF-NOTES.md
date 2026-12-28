# P6j item 1 — kitty graphics wire-path evidence

**What is proven here:** venule's endpoint decode path sees and decodes the
server's `SurfaceGraphicsScene` (tag-13 `PaneSurfaceFrame.graphics`,
wire.rs:1279) when a pane renders a kitty-graphics image. This is the
wire-side foundation of the core image-rendering path; pixel EMISSION to the
host terminal is deferred (DESIGN-p6j §2.4).

**Evidence:** `probe-output.txt` — a full run of `client/p6j_graphics_probe.blood`
(venule's real endpoint decode path, live server, scratch tab):

```
SUMMARY frames=23 scene_frames=12 last_assets=1 last_placements=1
last_placement=(x=0,y=1,cols=1,rows=1,fp=7719752484870171318)
```

Representative lines:

```
SURF 3061 proj=4 surf=12 graphics assets=1 placements=1
PLACE 3061 x=0 y=1 cols=1 rows=1 img=1x1 fmt=1 dlen=4 fp=7719752484870171318 lpid=1 z=0
SURF 3080 proj=4 surf=13 graphics assets=0 placements=1   (asset delivered once — cache hit)
```

Field validity checks (all consistent with the sent image):
- `img=1x1`, `cols=1 rows=1` — a 1x1 pixel image in 1x1 cells;
- `fmt=1` — `SurfaceGraphicsFormat::Rgba` (wire.rs:1167-1171; f=32 RGBA sent);
- `dlen=4` — 4 raw RGBA bytes (the `/wAA/w==` payload);
- `lpid=1` — the `p=1` placement id; `z=0`;
- `x=0 y=1` — the image cell at the transmit-time cursor position;
- assets=1 on the first scene frame, assets=0 afterwards — the server's
  per-connection `DeliveryCache` (kitty_graphics/surface.rs:30-37) sending
  "only the image bytes not already sent" (wire.rs:1256-1257).

**The command that produced it** (herdr's own emission idiom —
server/headless/tests/native_graphics.rs:575 — verified to answer
`i=1,p=1;OK` on the live pane):

```
printf '\e_Ga=T,f=32,t=d,i=1,p=1,s=1,v=1,c=1,r=1,q=2;/wAA/w==\e\\' + CR
```

**Discovery trail (each a real failure, each now documented in DESIGN-p6j §2.2):**
1. `ESC G` introducer — WRONG; the kitty graphics introducer is APC
   `ESC _ G` (vendored ghostty graphics_command.zig:133 "\x1b_G").
2. `a=t` — TRANSMIT-ONLY (graphics_command.zig:230-237): stores the image,
   creates NO placement. `a=T` is transmit_and_display.
3. Hand-built `f=100` PNG — the VT answered `i=1;EINVAL: invalid data`
   (graphics_exec.zig:1099); raw `f=32` RGBA (ghostty's own test format)
   works.
4. A missing CLOSING single quote left zsh at PS2 ("∙") — the command never
   executed. (PS2 in this zsh/p10k config renders as a dim bullet; that
   "∙" is NOT an image placeholder — the real placeholder is U+10EEEE,
   hidden from text reads while kitty graphics is enabled,
   pane/terminal.rs:2390/3213.)

**Preservation:** the probe creates one scratch tab (closed at the end) and
restores the pre-run focus; the final state re-verified 8=8 panes, focus
w9:p47, server pid unchanged, zero label leaks.

**Unit proof:** `client` test "decode_graphics_scene reads placements, skips
asset pixels" — the synthetic scene payload uses the TRUE wire key shape
(source enum + target enum + pane_id string + image_id — the first
implementation read a bare enum tag and misaligned: fmt=119('w'), dlen=57('9'),
fp=58(':') were pane-id BYTES). The corrected decoder consumes every byte
exactly (assert c.i == raw_len). Client 139/139.