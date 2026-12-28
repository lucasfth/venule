# DESIGN — P6j: FIDELITY REMAINDER (PARITY PUSH)

Status: IN PROGRESS — three scope items from the AUDIT §4 P6j remainder:
(1) kitty graphics protocol, (2) live scrollback during copy mode,
(3) modified-chord / kitty-protocol input fidelity. Item 3 COMMITTED
(d917286) and PROVEN end-to-end (evidence/p6j/input, RESULT: PASS) after
the surface-liveness fix in §1.6. Items 1-2 pending. Grounding read from the
pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5, protocol 22) —
read-only — and probed against the live server (pid 1672 at the previous
worker's run; the server restarted at 15:54 to pid 1716 before this worker's
session — identical pane set; never restarted DURING any work; scratch-only
mutations). Blood-only tooling (no new Python); `blood
check`/`test` after every step; conventional commits, each increment pushed.

Baseline: main @ 05a68a5 (P6i complete: client 129/129, harness 20/20);
item 3 @ d917286 (client 133/133). Current: client 137/137, harness 20/20.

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
