# DESIGN — P6a: interactive INPUT parity

Mission: venule P6a — interactive INPUT parity. venule VIEWs/navigates/manages
panes but could not TYPE into them. This note records the grounding (STEP 1),
the dispatch design, the exact API param shapes, and the deferred gaps.
Pinned reference: `.refs/herdr-src` @ `2ecf19a9` (herdr 0.9.5); live server
0.9.5, protocol 22. All line citations verified against the pinned source.

## 1. How the real herdr client dispatches keys

`src/client/shell/input.rs` — `route_key_press` (line 610) is the classifier,
per key press, in client shell mode:

1. Modal paste shortcut (Ctrl+V / Cmd+V, `is_modal_paste_shortcut_for_platform`,
   line 26) and overlays/popup targets are checked first; those consume the key.
2. Modifier-only keys (`KeyCode::Modifier(_)`) are consumed (line 644).
3. In `ClientShellMode::Terminal` (the normal mode):
   - `resolve_direct_binding` (src/input/keybindings.rs:75) fires **Direct**-trigger
     bindings; the prefix key itself is reserved as Direct so no action can
     hijack it before prefix mode starts (keybinds.rs `reserve_prefix_keys`).
   - `matches_prefix` enters `ClientShellMode::Prefix` and consumes the key.
   - **Everything else targets the focused pane**: `self.focused_pane_id().map(ClientInputTarget::Pane)`
     (input.rs, end of the Terminal arm).
4. In `ClientShellMode::Prefix`, the next key is consumed as a command:
   - prefix again → back to Terminal **and the prefix key is forwarded to the
     pane** (so ctrl+b ctrl+b types ctrl+b into the pane),
   - Esc → cancel, consumed,
   - a resolved prefix binding → executed, consumed,
   - any other key → dropped, back to Terminal.
5. Committed text and paste (`RawInputEvent::Text` / `RawInputEvent::Paste`,
   input.rs lines 248-314) reach the pane only when no overlay is open and the
   mode is Terminal, as `ClientPaneInputEvent::TextCommit` / `::Paste`.
6. Navigate/Copy/Resize modes (entered by bindings such as workspace_picker)
   consume keys for their own purposes; venule has no such modes (P3b doc).

Pane-bound input crosses the wire as `ClientPaneInputEvent`
(`src/protocol/wire.rs:161`), semantic rather than outer-terminal VT bytes:

- `Key { code: ClientKeyCode, modifiers: u8, kind: ClientKeyKind, repeat_count,
  shifted_codepoint, generated_text, tracks_release, physical_key_id, windows_record }`
- `TextCommit(String)`, `Mouse { kind, position, geometry, modifiers, lines }`,
  `Paste(String)`

`ClientKeyKind` (wire.rs:58): `Press | Repeat | Release`.
`ClientKeyCode` (wire.rs:65): `Backspace, Enter, Left, Right, Up, Down, Home,
End, PageUp, PageDown, Tab, BackTab, Delete, Insert, Esc, Char(char), F(u8), Null`.

## 2. The NDJSON input interface venule uses (task decision)

venule keeps its per-request NDJSON model (no streaming protocol reimplementation).
The relevant API methods (`src/api/schema.rs:196-199`) and param shapes
(`src/api/schema/panes.rs:326-345`):

```
pane.send_text  PaneSendTextParams  { pane_id: String, text: String }
pane.send_keys  PaneSendKeysParams  { pane_id: String, keys: Vec<String> }
(pane.send_input PaneSendInputParams { pane_id, text = "", keys = [] } —
 atomic combined variant; not used in P6a)
```

Server-side encoding (`src/app/api/panes.rs:1912/2035`, `src/app/api_helpers.rs`):

- `send_text`: raw bytes to the pane runtime; wrapped in `\x1b[200~ … \x1b[201~`
  **only if the pane has DECSET 2004 (bracketed paste) enabled**
  (`encode_api_text`; runtime.bracketed_paste_enabled, src/terminal/runtime.rs:326).
- `send_keys`: each token goes through `normalize_api_key_alias` ("C-c"→"ctrl+c",
  "+"→"plus") then `config::parse_key_combo` (src/config/keybinds.rs:1281), then
  `runtime.encode_terminal_key` for the pane's negotiated protocol. Invalid
  tokens fail the whole call with `invalid_key` ("unsupported key X") before
  anything is written.

`parse_key_combo` vocabulary (verified live against 0.9.5 on a scratch pane):

- Named: `enter|return`, `esc|escape`, `tab` (+shift → BackTab), `backspace|bs`,
  `left`, `right`, `up`, `down`, `space`, `minus`, `comma`, `period`, `slash`,
  `backslash`, `quote`, `double_quote|double-quote`, `semicolon`, `colon`,
  `percent`, `ampersand`, `backtick`, `plus`, `f<N>` (u8).
- Single codepoints (uppercase folds in SHIFT).
- Chords: `<mod>+<token>` for `ctrl|control`, `alt|option|meta`, `shift`,
  `cmd|command|super`, `hyper`.
- **Rejected live** (`invalid_key`): `delete`, `del`, `home`, `end`, `pageup`,
  `pagedown`, `insert`, `nul`. The streaming `ClientKeyCode` covers all of them
  (Home/End/PageUp/PageDown/Insert/Delete/Null) — the 0.9.5 NDJSON API does not.
  This is a structural gap of the per-request model, documented in §5.

## 3. venule's existing model (grounding)

- `client/api.blood`: one request per unix-socket connection
  (connect → send → recv → close); envelope success/error parsing via `check_error`.
- `client/keymaps.blood`: raw bytes → normalized label space (`decode_keys`);
  herdr config binding strings → `(label, prefix_mode)` table (`build_table`);
  `is_printable` gates single-codepoint text.
- `client/main.blood`: 100ms non-blocking key poll doubles as the redraw tick;
  per label: picker mode → rename mode → prefix mode → prefix-key entry →
  legacy direct aliases (q/Ctrl+C quit, n/p cycle, s sidebar); everything else
  was dropped. Direct table bindings (herdr navigate-mode keys h/j/k/l/up/down)
  are parsed but not activated (P3b doc).

## 4. P6a dispatch design

Classification order in the main key loop (per decoded label) — existing
branches unchanged, one new terminal branch:

1. picker mode (row 12) — unchanged.
2. rename mode (row 11) — unchanged.
3. prefix mode active — the next key is consumed as a command (unchanged;
   unbound prefix keys report "prefix+<key>: unbound" and are dropped — herdr
   parity, §1.4).
4. prefix key → enter prefix mode (unchanged).
5. legacy direct aliases q / Ctrl+C / n / p / s (unchanged; venule-specific,
   documented since P2 — herdr has no direct q/n/p/s bindings, so in real herdr
   these keys type into the pane).
6. **NEW — pass-through: every other key is pane input**, routed by
   `client.keymaps.pane_input_for(label)`:
   - single printable codepoint (`is_printable`, includes " " and UTF-8) →
     `pane.send_text { pane_id, text }`.
   - named/special keys in the send_keys vocabulary → `pane.send_keys
     { pane_id, keys }` with identity tokens (`enter`, `bs`, `esc`, `tab`,
     `shift+tab`, `up`, `down`, `left`, `right`, `f1`..`f12`), `nul` →
     `ctrl+space`.
   - modifier chords (`ctrl+X`, `alt+X`, `ctrl+alt+X` where X is a single
     codepoint or a vocabulary token) → `pane.send_keys` identity — venule's
     chord label space is a subset of `parse_key_combo` by construction.
   - `home`, `end`, `pageup`, `pagedown`, `insert`, `delete` — not expressible
     in the 0.9.5 send_keys vocabulary (§2) → raw xterm normal-mode VT sequence
     via `pane.send_text` (`\x1b[H`, `\x1b[F`, `\x1b[5~`, `\x1b[6~`,
     `\x1b[2~`, `\x1b[3~`). Caveat: a pane with DECSET 2004 wraps the sequence
     as a one-key bracketed paste; shell panes (zsh, verified live) do not set
     it, so the common case is byte-exact.
   - anything unmappable (`csi`, `ss3`, exotic chords) → status note
     "no pane input: <label>" (never silently swallowed).

The decoder (`decode_keys`) gains the legacy special sequences that mirror
herdr's `parse_legacy_special_sequence` (src/input/parse.rs:239): home/end
(`\x1b[H`, `\x1bOH`, `\x1b[1~`, `\x1b[7~`, `\x1b[F`, `\x1bOF`, `\x1b[4~`,
`\x1b[8~`), pageup/pagedown (`\x1b[5~`, `\x1b[6~`), insert/delete
(`\x1b[2~`, `\x1b[3~`), F1-F12 (SS3 `P/Q/R/S` → f1..f4; `\x1b[11~`..`\x1b[24~`
mapped per herdr's table), and ctrl+misc bytes 28-31 → `ctrl+\`, `ctrl+]`,
`ctrl+^`, `ctrl+_` (herdr parse.rs:228-234). Modified chords with CSI
parameters (`\x1b[1;5A` = ctrl+up etc.) keep their pre-P6a decode (bare arrow)
— documented misread, deferred.

Direct table bindings stay "parsed but not activated" (P3b doc preserved).
Consequence, matching herdr Terminal-mode semantics: the navigate-field keys
(h/j/k/l/up/down) now reach the pane instead of being inert, because in real
herdr they only fire in Navigate mode, which venule does not have. A
user-configured **direct** binding (no `prefix+`) would still be inert in
venule while herdr fires it — documented deviation; the live config has none
(all keys.* are prefix-scoped, verified).

Prefix+prefix: herdr cancels prefix mode and forwards the prefix key to the
pane; venule keeps its P3b "stay active" behavior (documented deviation,
preserved per task guardrail).

### Focus model and preservation

Forwarding targets the client-side **selected** pane (`panes[sel]`) with an
explicit `pane_id` on every call. No `pane.focus` call is made: the server's
focused pane (w9:p1Q) is never moved by typing, n/p cycling, or the picker —
the preservation rule holds structurally, not just by cleanup.

### Responsive output

- Key poll timeout 100ms → **33ms** (~30Hz background redraw).
- Transient-note TTLs were sized for 100ms ticks; the decrement now runs every
  3rd iteration so wall-clock durations are preserved (20 ticks ≈ 2s as before).
- Refresh-on-input: the loop renders at the end of every iteration, and
  `render_once` re-reads the selected pane (`pane.read source=visible`) — so a
  forwarded key's echo appears within one 33ms tick plus the pane.read
  round-trip, with no separate wake path needed.

## 5. Deferred gaps (documented, not implemented in P6a)

- **Mouse**: `ClientPaneInputEvent::Mouse` has no NDJSON equivalent in use
  here; venule's decoder does not parse mouse reports (SGR/normal mouse
  sequences misdecode as `csi`/`alt+[` today).
- **Paste**: no bracketed-paste recognition — a terminal paste without app
  bracketing arrives as a rapid key stream and forwards per character via
  send_text; a paste WITH DECSET 2004 on the host side would deliver
  `\x1b[200~…\x1b[201~` bytes venule decodes as `csi`+printables (the markers
  themselves are not filtered).
- **Composition/IME**: no `TextCommit` source — herdr's `host_text_commit`
  path (wire.rs Key → TextCommit promotion for kitty report-all hosts) is
  client-internal; venule forwards the decoded keys instead.
- **Graphics**: kitty graphics protocol is not proxied to panes.
- **Out-of-vocabulary keys over the wire**: home/end/pageup/pagedown/insert/
  delete ride the send_text fallback (§4) instead of semantic key events;
  F5+ with CSI parameters, kitty-protocol chords, `Repeat`/`Release` kinds,
  `shifted_codepoint`/`generated_text` fidelity are not representable in the
  per-request NDJSON model.
- **Modified arrow/function chords**: `\x1b[1;5A`-style sequences decode to the
  unmodified key (pre-existing misread, preserved).

## 6. Proof plan (STEP 3)

Blood PTY harness (`harness/pty_harness`) against the LIVE server, scripted
scratch only: `herdr tab create --no-focus` → attach `client/client <pane>`
under the harness PTY → feed `echo venule-parity-<rand>\r` (printables via
send_text, enter via send_keys) → feed `abc`, left, left, `X`, `\r` (special
keys: the cursor moves, so the executed line is `abXc`, not `abcX`) → quit.
Capture the harness log + raw PTY output, replay through
`harness/render_capture` into frames, and assert the command's OUTPUT and the
`abXc` line appear in the rendered pane. Preservation audit before/after:
8 panes, focus w9:p1Q, 2 tabs, scratch tab closed, server never restarted.
Artifacts under `evidence/parity/`.