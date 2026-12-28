# DESIGN — P6j: FIDELITY REMAINDER (PARITY PUSH)

Status: COMPLETE — three scope items from the AUDIT §4 P6j remainder:
(1) kitty graphics protocol, (2) live scrollback during copy mode,
(3) modified-chord / kitty-protocol input fidelity. Item 3 COMMITTED
(d917286 + the surface-liveness fix §1.6) and PROVEN end-to-end
(evidence/p6j/input). Item 2 COMMITTED (3bc2965) and PROVEN
(evidence/p6j/live-copy; §3). Item 1's WIRE PATH IMPLEMENTED (scene
decode) and PROVEN (evidence/p6j/graphics; §2); pixel EMISSION deferred
with the rationale in §2.4. Grounding read from the pinned herdr source
`.refs/herdr-src` (rev 2ecf19a9, v0.9.5, protocol 22) — read-only — and
probed against the live server (pid 1672 at the previous worker's run;
the server restarted at 15:54 to pid 1716 before this worker's session —
identical pane set; never restarted DURING any work; scratch-only
mutations). Blood-only tooling (no new Python); `blood
check`/`test` after every step; conventional commits, each increment pushed.

Baseline: main @ 05a68a5 (P6i complete: client 129/129, harness 20/20);
item 3 @ d917286 (client 133/133). Current: client 139/139, harness 20/20.

---

## 1. Item 3 — modified-chord / kitty-protocol input fidelity

### 1.1 herdr grounding (read, not approximated)

**Host-side protocol setup** (`src/client/terminal_setup.rs:76-125`,
`src/input/model.rs:277-335`, `src/terminal_modes.rs:40-57`):
- At setup herdr pushes the kitty keyboard enhancement flags
  `PushKeyboardEnhancementFlags(ime_compatible_keyboard_enhancement_flags())`
  = DISAMBIGUATE_ESCAPE_CODES | REPORT_EVENT_TYPES | REPORT_ALTERNATE_KEYS
  = bits 1|2|4 = **7** → the wire sequence `\x1b[>7u` (crossterm 0.29).
- modifyOtherKeys is enabled ONLY for specific hosts
  (`host_modify_other_keys_mode`, model.rs:296-335): TMUX set → Mode2
  (`\x1b[>4;2m`); WEZTERM_PANE or ALACRITTY_WINDOW_ID or
  TERM_PROGRAM=wezterm → Mode1 (`\x1b[>4;1m`); otherwise NONE.
- Teardown: `PopKeyboardEnhancementFlags` → `\x1b[<1u`; modifyOtherKeys
  reset `\x1b[>4;0m` only when it was enabled (terminal_setup.rs:685-700).
- The host capability probe (`query_host_capabilities`) only feeds the
  refresh logic (whether the host confirmed the protocol); the initial push
  is unconditional. Venule skips the probe (documented divergence — the
  refresh path is UG7-adjacent).

**Input decoding** (`src/input/parse.rs`, the conformance oracle):
`parse_terminal_key_sequence` tries, in order:
1. **kitty key sequence** (`parse_kitty_key_sequence`, parse.rs:13-101):
   `\x1b[` + `keycode[:shifted[:base_layout]]` + `;` + `modifiers[:event_type]`
   + [`;` + `associated_text (codepoints joined by ':')`] + `u`.
   - modifiers is 1-BASED; `value - 1` is the bitmask, herdr bit order
     (key_modifiers_from_u8, parse.rs:463-489): bit0=SHIFT, bit1=ALT,
     bit2=CONTROL, bit3=SUPER, bit4=HYPER, bit5=META (crossterm bits differ;
     herdr translates).
   - event_type: absent/"1"=Press, "2"=Repeat, "3"=Release
     (parse_kitty_event_type, parse.rs:379-387).
   - functional codepoints map through `kitty_codepoint_to_keycode`
     (parse.rs:389-460): 8/127→Backspace, 9→Tab, 13/57414→Enter, 27→Esc,
     57364..57375→F1..F12, 57376..57398→F13..F35, 57399..57416→keypad chars
     (0-9 . / * - + = ,), 57417..57426→arrows/PageUp/PageDown/Home/End/
     Insert/Delete, 57427..57440→media, 57441..57454→modifier keys, else
     `char::from_u32` → Char.
   - **shift recovery**: a shifted alternate that differs from the codepoint
     forces SHIFT even when the modifier field omits it (parse.rs:80-88).
   - **non-Latin ctrl chords** (parse.rs:54-77): Ctrl alone on a key whose
     script is non-Latin and whose base-layout key is one Ghostty maps to a
     control byte (`a-z 0-9 / \ ]` minus `i m`) rewrites the code to the
     base-layout key (Ctrl+с → Ctrl+c); Ctrl+Shift keeps the layout char.
   - associated text: colon-joined codepoints → generated text; control
     chars refused (WezTerm's matching_control_associated_text exception
     keeps Enter/Backspace/Tab/Esc keys but drops the text field).
2. **modifyOtherKeys** (`parse_modify_other_keys_sequence`, parse.rs:165-176):
   `\x1b[27;` + `modifiers` + `;` + `codepoint` + `~` (Press only).
3. **legacy** (`parse_legacy_key_sequence`, parse.rs:178-236 + specials
   238-376): ESC+char → alt+char (recursive, shift preserved on uppercase);
   ESC+ctrl byte → ctrl+alt+char; ctrl bytes 1-26 → ctrl+letter, 28-31 →
   ctrl+\ ] ^ _; `\x1b\x7f` → alt+backspace; the special-sequence table
   (arrows/home/end/pageup/pagedown/insert/delete/F1-F12/SS3 keypad,
   `\x1b[Z` → shift+tab) INCLUDING the kitty-host bare `CSI P/Q/S` → F1/F2/F4
   (#4403, parse.rs:275-278) and the xterm MODIFIED forms
   (`parse_xterm_modified_special_sequence`, parse.rs:300-356):
   `\x1b[1;<mods>[:<event>]<A-DHFPQRS>` and `\x1b[<code>;<mods>[:<event>]~`
   for code 2/3/5/6/11-15/17-21/23/24 (insert/delete/pageup/pagedown/F1-F12).

**Binding label space** (`src/config/keybinds.rs`): `parse_key_combo`
(1281-1350) accepts modifier tokens ctrl/control, shift, alt/option/meta,
cmd/command/super, hyper in ANY order before exactly one key token;
`format_key_combo` (1173-1218) is the canonical order **ctrl, alt, shift,
super(cmd on macOS), hyper, meta** + key; uppercase char tokens fold to
lowercase + SHIFT; `normalize_key_combo` (1406-1414) folds Tab+SHIFT →
BackTab (shift removed). Matching (`key_parts_match_combo`, 1425-1490) is
exact (code, modifiers) with char case-insensitivity when both sides carry
SHIFT, plus a legacy uppercase/no-shift ≟ lowercase/shift fallback.

**Pane input transport**: herdr's client delivers keys to panes as
`ClientMessage::ClientShellPaneInput { pane_id, events:
Vec<ClientPaneInputEvent> }` over the endpoint connection (client/shell.rs:72,
wire.rs:580-584) — `ClientPaneInputEvent::Key { code, modifiers, kind,
repeat_count, shifted_codepoint, generated_text, tracks_release, ... }`
(wire.rs:161-179, from_terminal_key wire.rs:313-332). Press/Repeat/Release
all reach the pane (input.rs:395-447: herdr-consumed presses keep their
release with herdr; forwarded presses release to the pane).
The NDJSON API path (`pane.send_keys`, app/api_helpers.rs:11-50) parses each
token through the SAME `parse_key_combo` and encodes via
`runtime.encode_terminal_key` (the pane app's negotiated protocol) — so
code+modifiers ride losslessly; the token vocabulary has NO kind/repeat/
shifted/generated fields.

**Event-kind routing** (input.rs:395-447): Press → route_key_press (binding/
prefix/passthrough dispatch); Repeat → repeat lease plan (forwarded to the
pane); Release → forwarded to the pane ONLY if the press was forwarded
(herdr-consumed presses swallow their release).

### 1.2 venule gap (before)

- No kitty enhancement flags / modifyOtherKeys on the host terminal — the
  host never REPORTS kitty sequences, so venule only ever sees legacy bytes.
- `decode_keys` (keymaps.blood:412) handles legacy ESC/CSI/SS3/UTF-8 only:
  a kitty sequence decodes to "csi" (final `u` unhandled); `\x1b[1;5A`
  (ctrl+up) decodes to bare "up" (param dropped); `\x1b[27;2;120~`
  (modifyOtherKeys ctrl+x) decodes to "csi"; bare `CSI P/Q/S` (kitty-host F1/
  F2/F4) decode to "csi".
- The label space has no explicit-modifier chords: "ctrl+shift+x",
  "alt+shift+x", "ctrl+up", "shift+up", "ctrl+delete" are unrepresentable
  (shift folds into char case; shift+named is dropped by the binder).
- `pane_input_for` forwards only ctrl+/alt+/ctrl+alt+ chords; a
  ctrl+shift chord reaches .None ("no pane input").

### 1.3 venule design

**Host side** (host_term.c): `venule_term_init` additionally writes
`\x1b[>7u` (herdr's ime-compatible flags, verbatim value) after the 2004
enable; `venule_term_restore` writes `\x1b[<1u` (pop) and, iff modifyOtherKeys
was enabled, `\x1b[>4;0m`. modifyOtherKeys enablement mirrors herdr's env
gate (getenv in C): TMUX → `>4;2m`; WEZTERM_PANE / ALACRITTY_WINDOW_ID /
TERM_PROGRAM=wezterm → `>4;1m`. (herdr checks the same env in Rust; C-side
getenv is the shim-native equivalent.)

**Decoder** (keymaps.blood): CSI sequences whose final byte is `u` route to
decode_kitty_body (herdr parse_kitty_key_sequence), plus:
final `P`/`Q`/`S` bare → f1/f2/f4 (kitty-host bare forms, herdr #4403);
params containing `;`: `\x1b[1;<mods>[:<event>]<A-D H F P Q R S>` and
`\x1b[<code>;<mods>[:<event>]~` (decode_xterm_special / decode_xterm_tilde,
herdr parse_xterm_modified_special_sequence) and `\x1b[27;<mods>;<cp>~`
(decode_modify_other_keys);
the full `kitty_codepoint_to_keycode` table (kitty_code_label);
shift recovery from the shifted alternate (herdr parse.rs:80-88);
- non-Latin ctrl-chord base-layout rewrite (herdr parse.rs:54-77 + the
  script-range table + ghostty_maps_ctrl_to_physical_key);
- event kinds: Release (3) → the event is DROPPED (documented divergence §1.5:
  venule's pane-input transport is the NDJSON token path, which carries no
  kind; herdr forwards releases over ClientShellPaneInput). Repeat (2) →
  forwarded as an ordinary key event (auto-repeat preserved).
- Explicit-modifier label construction: canonical order ctrl+alt+shift
  (herdr format_key_combo order); shift-only on a char folds to uppercase
  (existing space preserved); shift+tab folds per BackTab normalization;
  shift on other named keys stays explicit ("shift+up"); super → "cmd"
  (macOS label, herdr super_modifier_label).

**Binder** (keymaps.blood parse_binding_labels/apply_modifiers): accept the
herdr modifier-token vocabulary (ctrl/control, shift, alt/option/meta,
cmd/command/super, hyper) and produce the SAME canonical labels the decoder
produces — including explicit chords (ctrl+shift+x, alt+shift+x, ctrl+up,
shift+up, ctrl+delete) and the extended named-key table (pageup/pagedown/
home/end/insert/delete/f1..f255).

**Pass-through** (keymaps.blood pane_input_for): general modifier-chord
parsing — consume leading modifier tokens (any order), then forward
`<canonical label>` as ONE pane.send_keys token when the key part is a
herdr vocabulary token, an f-token, or a single codepoint (the server's
parse_key_combo accepts the full chord; encode_api_keys encodes it for the
pane app's negotiated protocol — api_helpers.rs:34-47, verified live in §1.4).

### 1.4 live verification (send_keys chord vocabulary)

Probed the LIVE 0.9.5 server (pid 1672) over herdr.sock with a scratch
focus:false tab (w9:tMK / w9:pRE, closed after): `pane.send_keys` with each
canonical chord token. Result — the server's parse_key_combo accepts every
chord whose key part is a vocabulary token / f-token / single codepoint,
and rejects the named keys it has no token for:

| token | server |
|---|---|
| ctrl+shift+x / alt+shift+x / ctrl+alt+shift+x | ok |
| ctrl+up / shift+up / ctrl+down | ok |
| shift+f1 / alt+ctrl+j / ctrl+alt+1 | ok |
| cmd+x / ctrl+space / ctrl++ | ok |
| shift+tab / ctrl+shift+tab | ok |
| ctrl+delete / ctrl+pageup | invalid_key (unsupported) |

So `pane_input_for` forwards exactly the tokens the server accepts, and
named-key chords over delete/insert/home/end/pageup/pagedown are .None
(reported, never silently swallowed) — matching herdr's own server-side
parse_key_combo rejection. (No regression: pre-P6j `ctrl+delete` was .None
too — the old chord parser only matched ctrl+/alt+/ctrl+alt+ prefixes.)

### 1.5 divergences

- **Release events are DROPPED.** venule pushes REPORT_EVENT_TYPES (flag
  bit 2), so the host reports Press/Repeat/Release. venule's pane-input
  transport is the NDJSON `pane.send_keys` token path, which carries no
  kind field — forwarding a release as the press label would double-fire
  every key. herdr forwards releases over `ClientShellPaneInput`
  (ClientPaneInputEvent::Key.kind, wire.rs:161-179) to kitty-protocol pane
  apps. Venule loses release fidelity (Repeat IS forwarded, so auto-repeat
  is preserved). Deferring the ClientShellPaneInput kind-fidelity upgrade
  is a label→event refactor beyond P6j's scope.
- **Named-key chords over non-token keys are .None** (ctrl+delete etc.) —
  the server has no token; herdr's endpoint path carries them semantically.
  Character/arrow/f-key chords forward (verified §1.4).
- **Generated text (IME) is not carried.** The kitty associated-text field
  and modifyOtherKeys have no venule label-space analogue; the character
  label is forwarded instead. IME composition is UG14/deferred (Lucas:
  da-DK, no CJK IME configured).
- **The non-Latin ctrl-chord base-layout rewrite is ported** (parse.rs:
  54-77 + the script-range table + ghostty_maps_ctrl_to_physical_key) for
  parity, though Lucas's da-DK layout is Latin (the rewrite never fires
  for him).
- **No host capability probe.** herdr queries the host for its confirmed
  kitty flags (query_host_capabilities) to drive the refresh path; venule
  pushes the flags unconditionally and skips the probe (the refresh path
  is UG7-adjacent). On a host that does not support the protocol the push
  is a no-op and the legacy decode paths still work.
- **modifyOtherKeys is env-gated identically to herdr** (TMUX→Mode2,
  wezterm/alacritty→Mode1, else none). Lucas runs Ghostty (no modifyOther-
  Keys), so the kitty-flags path is the live one.

### 1.6 Surface-liveness gap — found while proving item 3, fixed

The previous worker's item-3 live proof (`evidence/p6j/input/proof.sh`)
ended RESULT: FAIL — the two chord-render checks red even though the
client decoded and forwarded every chord. This worker recovered the
diagnosis instead of discarding it:

- **Instrumentation** (temporary P6JDBG eprintlns in main.blood,
  since reverted — the repo pattern puts diagnostics in probes): every
  forward reported `ok=true`; the kitty sequences decoded correctly
  (`batch n=2 key0=alt+a` from `\x1b[97;3u`, `key0=ctrl+shift+x` from
  `\x1b[120:88;6u` — shift recovery works). The client-side input path
  was sound; the RENDERED FRAMES never showed the echoes.
- **Isolation probe** (`client/p6j_surface_probe.blood` — new, committed):
  connects the endpoint (herdr-client.sock), declares a surface, drains
  with venule's REAL decode path, logs every surface-frame arrival, while
  driving pane-content changes over the herdr.sock API at fixed times.
  Before the fix: 5 full frames in 13s; markers (cat -v echo, `^[a`,
  `^X`) arrived 1s-6.5s late or never.
- **Root cause** (herdr server, read): two surface-streaming paths —
  (a) full render (`render_and_stream`, headless/render.rs:445) sends a
  complete `PaneSurface` frame (tag 13) — venule decoded it;
  (b) the RETAINED surface path (`render_retained_pane_surface_and_stream`,
  headless/retained_surface.rs:227) sends `PaneSurfacePatch` (tag 19,
  wire.rs:1299-1310) for PTY-only content changes — pane output without a
  projection change. Venule's `process_message` SKIPPED tag 19 ("every
  other tag … skipped by frame length"), so live pane output never
  reached the tiled view: the surface advanced only when a full render
  happened to be triggered (the client's own API forwards, projection
  changes) and those raced the echoes. The real herdr client APPLIES the
  patches (client/shell/surface_patch.rs:106-167).
- **Fix** (endpoint.blood, committed): `decode_pane_surface_patch` —
  herdr-faithful client-side application: baseline validation (boot +
  projection revisions equal, `base_surface_revision` == current rev,
  `surface_revision` == +1), reject while a popup shows, every updated
  pane must exist with matching geometry (`pane_geometry_matches`), every
  row non-empty + frame-fitting + contained in an updated pane's
  `inner_rect` (or scrollbar column), then all-or-nothing apply (rows
  overwrite cells, pane metadata replaces, revision advances). The pane
  list decode is shared with tag 13 (`decode_surface_panes`). The cursor
  field is dropped (venule retains no cursor — the full-frame path drops
  it too). A rejected patch is dropped (herdr parity: its client
  recomposes from the stale surface; the next full render re-syncs).
- **After**: probe markers arrive within 0-20ms of the events (vs
  1s-6.5s/frozen); 13 surface frames vs 5. The item-3 proof re-runs to
  RESULT: PASS — frames 12-15 render `^[a` and `^X` through the tiled
  view; preservation holds (8=8 panes, identical pane_id sets, focus
  w9:p47, server pid stable, zero label leaks). Client 137/137 (4 new
  tag-19 tests: apply, stale-base/rev-gap/boot/proj rejects, row
  containment reject, unknown/geometry-drifted pane rejects), harness
  20/20.
- **Canonical-mode double echo (pane-side artifact, documented)**: the
  herdr pane PTY runs zsh with `icanon echo icrnl` (live `stty -a`
  evidence). API-sent text is echoed TWICE when a foreground program is
  reading: the driver echo (echoctl renders ESC as `^[`) plus the
  program's own echo (`cat -v` prints `^[a`). zsh prompt editing shows
  one copy (the line executes, no re-echo). This is universal herdr
  behavior (the same bytes ride any client's input path) — not
  venule-specific; the proof's markers match either copy.
- **Scratch hygiene**: the diagnosis used scratch tabs (p6j-diag*,
  p6j-sprobe*) — all closed; focus restored to the w9:p47 baseline;
  `ps` shows no leaked `cat`/zsh processes; the final proof run
  verifies 8=8 panes + zero label leaks.

---

## 2. Item 1 — kitty graphics protocol (assessment + wire path)

### 2.1 herdr's actual support (read, not approximated)

herdr's graphics stack is REAL and SPRAWLING:

- **Server side**: the pane terminals are vendored libghostty-vt, which
  parses the kitty graphics protocol and stores images (vendored
  `src/terminal/kitty/graphics*.zig`; the C API
  `terminal/c/kitty_graphics.zig`). The server collects a
  `SurfaceGraphicsScene` per connection — "complete desired placements
  plus only the image bytes not already sent for the current live scene on
  this connection" (wire.rs:1256-1265) — via
  `kitty_graphics::surface::collect_scene` (surface.rs:575+) with a
  per-connection `DeliveryCache` (surface.rs:30-37: delivered assets + a
  bounded offscreen set, MAX_OFFSCREEN_IMAGES 16 / 64MB).
- **Wire**: the scene rides `PaneSurfaceFrame.graphics` (wire.rs:1279) on
  tag-13 full frames. `PaneSurfacePatch` (tag 19) has NO graphics field
  (wire.rs:1299-1310) — when a retained update carries graphics, the
  server re-sends a graphics-capable full surface message instead
  (retained_surface.rs:518-530: "The published row patch cannot carry
  images"). A separate `ServerMessage::Graphics { bytes }` (wire.rs:1399-
  1401) serves terminal-ANSI clients (direct mode).
- **Client side**: herdr's own TUI carries a shared kitty_graphics stack
  — `ClientState`, occlusion, placement diffing and the emitter
  (kitty_graphics/surface.rs, 2455 lines; output.rs ordered writes;
  client/direct_graphics.rs; client/shell/graphics.rs
  `ClientGraphicsCheckpoint`). Placements are computed against the HOST's
  cell size (`cell_width_px`/`cell_height_px` in hello + resize,
  wire.rs:497 — "0 when client-side Kitty graphics are disabled";
  `HostCellSize::is_known` gates collection, kitty_graphics.rs:34-36).
- Config: `terminal.kitty_graphics` default TRUE (model.rs:261-262).
  AUDIT's own entry: AUDIT-drop-in.md:85 (P6j PLANNED; needs host
  cell-size query).

### 2.2 Wire facts — verified empirically (each a real failure first)

The live probe (scratch pane → herdr server → venule decode) established:

1. **Introducer**: APC `ESC _ G` — NOT `ESC G` (vendored
   graphics_command.zig:133: "the 'G' in the APC sequence,
   i.e. \"\\x1b_G\""). With `ESC G` nothing parses (no response at all).
2. **Actions**: `a=t` = TRANSMIT-ONLY (stores, places nothing);
   `a=T` = transmit_and_display (graphics_command.zig:230-237). A
   transmit-only image never appears in a scene's placements.
3. **Payload**: raw `f=32` RGBA is herdr's emission idiom
   (server/headless/tests/native_graphics.rs:575:
   `\x1b_Ga=T,f=32,t=d,i=7,p=3,s=1,v=1,c=1,r=1,q=2;/wAA/w==\x1b\\`); a
   hand-built `f=100` PNG answered `i=1;EINVAL: invalid data`
   (graphics_exec.zig:1099). Success answers `i=1,p=1;OK`.
4. **Placeholder**: image cells hold U+10EEEE
   (graphics_unicode.zig:14), HIDDEN from text reads while graphics are
   enabled (pane/terminal.rs:2390/3213 `hide_kitty_placeholders`) — so a
   text read cannot prove placement; the SCENE is the signal. (zsh's PS2
   in this config renders as a dim `∙` — an unterminated quote leaves the
   shell at PS2; that bullet is NOT an image cell.)
5. **Delivery**: the scene arrives on the first graphics-capable frame
   after placement (retained path re-sends a full surface); assets ride
   ONCE per connection (DeliveryCache), placements repeat as the desired
   state on every frame.

### 2.3 What P6j implemented (this increment)

- `client/endpoint.blood`: `GraphicsPlacement` struct +
  `SurfaceState.graphics_placements`/`graphics_assets`; the tag-13 tail
  (`graphics`, the LAST PaneSurfaceFrame field) is now DECODED instead of
  skipped — `decode_graphics_key` + `decode_graphics_scene` on venule's
  existing width-classed primitives. The asset's pixel DATA is skipped
  (width-classed length + `c.i` advance); placements decode fully
  (identity inlined from the repeated key — wire.rs:1238-1256);
  retained keys decode-and-discard.
- **Key shape discovery**: `SurfaceGraphicsAssetKey.source` is NOT a bare
  enum tag — `SurfaceGraphicsSource::Terminal` carries a
  `SurfaceGraphicsTarget` enum (Pane{pane_id}/Popup{terminal_id} —
  wire.rs:1149-1165) plus an `image_id` u32; `PaneLayer` carries two
  strings. The first implementation read a bare tag and misaligned — the
  probe's garbage fields were pane-id BYTES (`fmt=119`='w', `dlen=57`='9',
  `fp=58`=':'). The corrected decoder consumes every byte exactly.
- `test_surface_frame_payload` appends an empty scene (the decoder now
  parses the field); unit test "decode_graphics_scene reads placements,
  skips asset pixels" builds the TRUE wire key shape and asserts exact
  consumption (`c.i == raw_len`).
- `client/p6j_graphics_probe.blood` — the diagnostic that drives a real
  image into a scratch pane over the API and logs every decoded scene.
  Evidence: `evidence/p6j/graphics/` (probe-output.txt + PROOF-NOTES.md):
  `assets=1 placements=1`, `PLACE x=0 y=1 cols=1 rows=1 img=1x1 fmt=1
  dlen=4 lpid=1 z=0`, assets=0 afterwards (cache hit), 12 scene frames.

### 2.4 Deferred: pixel emission (documented, not half-built)

Emission needs, in order: (a) RETAINING the asset data bytes (skipped at
decode) + a per-connection asset cache; (b) chunked upload to the host
(herdr's `encode_kitty_data`, KITTY_CHUNK_BYTES=3072, and its emit
idiom: cursor save `\e7`, absolute position, `a=T` upload, restore —
kitty_graphics.rs:839-843); (c) placement diffing against host state —
place new/changed, delete removed (`a=d,d=I,i=` image deletes; herdr's
tests surface.rs:1253/1318/1403); (d) occlusion/clipping on pane
move/resize (the server already clips via `clipped_placement`,
kitty_graphics.rs:495+, but the HOST keeps old pixels until told);
(e) the REAL host cell size (venule's hello hardcodes 8x16 — placement
pixels depend on it; herdr queries the host, terminal_geometry per the
AUDIT note); (f) host capability detection (kitty/ghostty/wezterm speak
the protocol; blood's caps_replies already models
`kitty_graphics_queried` — pkg/terminal/caps_replies.blood:341);
(g) the direct-graphics raw-bytes mode for terminal-ANSI clients.

**Why deferred**: the faithful client-side stack is ~600+ lines of
state machine (herdr's surface.rs emitter/ClientState); the harness's
text-frame model cannot prove pixels (only emitted bytes in the raw
capture); and no venule user path has shown image pressure yet (pi
panes DO emit images — herdr's DeliveryCache comment names pi — so this
is the right deferral point). The wire foundation is committed,
unit-proven and probe-proven, making emission a well-scoped follow-up.

### 2.5 Divergences (documented)

- venule decodes the scene SUMMARY (placements + asset count) and
  discards pixel data; herdr's client retains and uploads pixels.
- venule has no ClientState/host-graphics tracking yet (no deletes,
  no occlusion) — nothing is emitted, so nothing goes stale.
- hello hardcodes `cell_width_px:8, cell_height_px:16` (endpoint.blood
  hello) — acceptable for decode; WRONG for pixel-accurate emission.
- `FrameData.graphics` (raw Vec<u8>, wire.rs:774-775) is still skipped
  in decode_framedata — the omni-popups' image path stays unimplemented.

---

## 3. Item 2 — live scrollback during copy mode

### 3.1 The gap

P6b's copy mode froze its scrollback at entry: one
`pane.read source=recent` snapshot, never refreshed (DESIGN-p6b-copy-
mode.md deferred it — "herdr live-updates via content_revision"). A
running build/agent/loop was invisible while reading history.

### 3.2 herdr grounding (read + live-verified)

- herdr #3812: "Copy mode stays active while output continues" —
  herdr's copy view IS the live surface: `client_copy_surface_coherent`
  (composition.rs:728-739) validates the incoming surface's geometry +
  scroll metrics against the copy state; the copy view renders from the
  continuously updated surface, not a frozen buffer.
- `enter_copy_mode` (copy_mode.rs:73-82) takes `content_revision` from
  the RECEIVED surface (`self.pane_surface.panes[].content_revision`) —
  the client-side surface state is the liveness source, exactly as
  venule's endpoint retains it (tag 13 + tag 19).
- Stale async search results are dropped on revision change
  (copy_mode.rs:427; the guard at 794-802).
- **Live-server verification of the two scroll positions** (w9 probe
  pane, NDJSON API): `offset_from_bottom == 0` → the view TRACKS live
  output (visible TRK-320/321 → TRK-325/326 while offset stays 0,
  max 102→107); `offset_from_bottom > 0` → RE-PIN: offset += new lines,
  max += new lines, visible content stands (offset 8→13 / max 31→36).

### 3.3 venule design (snapshot model, herdr-equivalent semantics)

- Entry (`.CopyMode`): remember `copy_pane_id` + `copy_content_rev` =
  the surface pane's `content_revision` (no extra API call — the
  endpoint retains it).
- Poller (every 3rd tick, ~100ms, while copy mode is active): scan
  `ep_session.surface.panes` for the target; when its content_revision
  moved, re-read the 1000-line snapshot and re-apply it:
  - **tracking** (cursor AND viewport at the bottom — the entry state or
    after G): follow the new bottom (herdr offset-0). Requiring the
    cursor too stops tracking from swallowing an up-arrow move inside a
    bottom viewport.
  - **pinned** (anything else): keep the window position by index +
    clamp (herdr re-pin). Exact while the 1000-line window evicts
    nothing — UG19's cap is the documented divergence.
- Search matches stand (index-preserving); herdr drops stale async
  results on revision change — venule recomputes on the next n/N.

### 3.4 The title-vs-content revision discovery

`pane.get`'s `revision` (PaneInfo, wire.rs:483) is the terminal's TITLE
revision — `TerminalState.revision` increments ONLY on a stripped-title
change (terminal/state.rs:272-281). It stood at 2 through 60 lines of
pane output (instrumented probe). The real content counter is the
surface's `content_revision` (backed by the runtime's `content_seq`
AtomicU64 — pane.rs:3336; the read/scroll/search APIs guard on it,
api/panes.rs:253-269). `api.blood` keeps `pane_get_revision` as an
utility with the caveat documented + a live test.

### 3.5 Proof (evidence/p6j/live-copy, RESULT: PASS)

Two PTY-harness runs (bash-only proof.sh; the client renders 24x80 under
the harness — the host.blood ioctl fallback — so the copy window is 22
rows):

- **RUN A (tracking)**: a LIVE-1..60 loop emits while copy mode is open
  at the bottom; 30 distinct copy frames; the first window (LIVE 1..21)
  slides to the last (LIVE 34..54) — the view follows live output (a
  frozen pre-P6j view keeps one window forever).
- **RUN B (re-pin)**: scrollback cleared (ESC[3J — live-verified
  226→2 lines), PIN-1..80 loop, copy mode entered, `g` to the top at
  PIN ~58: the pinned window STANDS (max PIN 21) while the loop keeps
  emitting (a pre-pin tracking frame reached PIN ≥ 45), then `G` shows
  the newer content (final frame max PIN 73) — output demonstrably
  continued during the pin.
- Preservation: pane.list 8=8, identical pane_id sets, focus w9:p47,
  server pid 1716 never restarted, zero scratch leaks, scratch tab
  closed.

### 3.6 Divergences

- Index-preserving pinning is exact only while the snapshot evicts
  nothing (UG19's 1000-line cap): with a >1000-line burst during a pin,
  window positions shift by the eviction count (herdr's surface model
  re-pins against unbounded history).
- Polling is client-side (~100ms); herdr is push-based via the surface
  stream. The endpoint's tag-13/19 traffic makes the revision counter
  effectively event-driven — the poll only gates the re-read.
- Search matches are not recomputed on refresh (stale until the next
  n/N); herdr invalidates async results on revision change.
- Selection anchors clamp to the new snapshot but are not re-anchored
  to shifted content (same eviction caveat).

### 3.7 Test counts

client 139/139 (item 2's `pane_get_revision` live test + the item-1
scene decode test), harness 20/20, `blood check` ok in both packages.

---

## 4. Final state

- Pushed: 561e3b7 (item 3 tag-19 fix), 57a0cb9 (§1.6 doc), 669a19a
  (item-3 proof PASS), 3bc2965 (item 2 implementation), aa4ec1d (item-2
  proof PASS), + this item-1 increment (decode + probe + evidence + docs).
- Proven: item 3 (chord round-trip through the tiled view), item 2
  (live tracking + re-pin with preservation), item 1's wire path (scene
  decode from live frames).
- Deferred with rationale: pixel emission (§2.4), UG19 eviction caveat
  under pin (§3.6), popup-frame graphics (§2.5).
- Server: pid 1716 throughout; baseline w9:p47 focus preserved;
  every scratch tab closed; zero label leaks at every checkpoint.
