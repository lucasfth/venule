# DESIGN — P6g: EXECUTE shell-type [[keys.command]] bindings

Status: designed on top of main @ feb04e7 (P6f). Grounding read from the
pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only —
plus LIVE probes against the running server (0.9.5, pid 1672, never
restarted; evidence under `evidence/command-bindings/`). Tag v2026.0.0-beta
and the GitHub Release were cut by the parent — P6g adds NO tag/release.

Mission: Lucas's live config binds `prefix+g` to a shell command
(`"$HERDR_BIN_PATH" plugin pane open --plugin herdr-omni --entrypoint
picker`). venule parses the binding (P3b) but substitutes its built-in
substring picker. venule must EXECUTE the configured shell command — opening
the real herdr-omni plugin — render it, and let keystrokes reach it.

## 1. How herdr models and runs [[keys.command]] (grounding)

### 1.1 The config model

`CommandKeybindConfig` (herdr-src src/config/keybinds.rs:123-151):

- `key: BindingConfig` — the binding (e.g. `prefix+g`); a prefix chord or a
  modified direct chord.
- `command: String` — the command text.
- `type` (serde rename) / `action_type: CommandKeybindType` —
  `shell` (DEFAULT) | `pane` | `popup` | `plugin_action`
  (keybinds.rs:111-118, snake_case serde).
- `description: Option<String>` — user label.
- `width`/`height: Option<PopupSize>` — popup geometry only.

venule's P3b parser already captures all of it (`client/config.blood`
`CommandBind { keys, action_type, command, description }`).

### 1.2 Execution on keypress — the client-shell path

herdr's own client never executes the command text itself. The flow
(src/client/shell/actions.rs:182-270):

1. The client holds a `ClientShellSnapshot` projection
   (src/protocol/wire.rs:916-952) whose `commands: Vec<ClientShellCommand>`
   field (wire.rs:1006-1013) carries, per [[keys.command]] entry:
   `command_id`, `binding_label`, `binding_labels`, `action`, `description`.
2. On a keypress matching a custom-command binding, the client resolves the
   binding to a `command_id` (exact id match first, then a unique
   `binding_labels` match — actions.rs:184-205) and sends the API method
   `command.invoke` with `CommandInvokeParams { command_id, workspace_id?,
   tab_id?, pane_id?, selection? }` (src/api/schema/commands.rs:4-17) — the
   focused ids come from the snapshot.
3. The server (`App::handle_command_invoke`, src/app/custom_commands.rs:
   82-118) resolves the id against its `EndpointCommandRegistry`, focuses
   the target pane/tab/workspace, and executes by action type
   (custom_commands.rs:214-227):
   - `Shell` → `spawn_custom_command` (custom_commands.rs:275-295):
     `/bin/sh -lc <command>` (src/platform/macos.rs:192-201
     `raw_command_argv(command, "-lc")`), DETACHED (stdin/stdout/stderr
     null), child env additions (custom_commands.rs:236-273):
     `HERDR_SOCKET_PATH`, `HERDR_BIN_PATH` = server `current_exe`,
     `HERDR_ACTIVE_WORKSPACE_ID/TAB_ID/PANE_ID/PANE_CWD`; cwd = the focused
     pane's cwd.
   - `Pane`/`Popup`/`PluginAction` → server-side pane/popup/plugin actions.
   - Errors surface as `command_not_found` ("custom command manifest is
     stale; reload configuration") or `command_failed`.

### 1.3 command_id provenance — why the plain API alone cannot run bindings

`command_id` = `cmd_{pid}-{nanos}-{counter}_{index}`
(custom_commands.rs:15-48); the registry is rebuilt at app init and on
config reload (src/app/mod.rs:616, 846), so ids change across restarts and
reloads. The manifest is projected ONLY through the client-shell endpoint
(src/server/client_shell.rs:265 `commands: app.client_shell_command_manifest()`).
The plain JSON API (herdr.sock — venule's transport) has `command.invoke`
(src/api/schema.rs:68-69) but NO method listing commands — verified live:
`command.invoke` with a bogus id answers
`{"error":{"code":"command_not_found","message":"custom command manifest is
stale; reload configuration"}}` (evidence/command-bindings/probe_api.log).
The endpoint protocol lives on the SECOND socket `herdr-client.sock`
(src/server/socket_paths.rs:16-34: derived from `HERDR_SOCKET_PATH` by
inserting `-client`), speaking bincode-framed `ClientMessage`/`ServerMessage`
(src/protocol/wire.rs:1656-1711: `[u32LE len][bincode payload]`).

### 1.4 The endpoint protocol (what venule must speak)

Handshake (src/server/client_transport.rs:738-785, src/protocol/endpoint.rs):

- Client → `ClientMessage::EndpointControl { kind: "endpoint.hello.v1",
  data: <JSON EndpointClientHello> }` (endpoint.rs:47-77: generation=1,
  cell_width_px/cell_height_px, surface_size {cols,rows}, pixel_mouse,
  direct_graphics, endpoint_keybindings, mouse_capture, surface_active,
  surface_reuse/delta/scroll, snapshot/surface/input/blob codec lists;
  required codecs: `shell.snapshot.v1`, `shell.surface.v1`,
  `shell.input.semantic.v1`, `shell.blob.v1` — endpoint.rs:141-155).
- Server → `ServerMessage::EndpointControl { kind: "endpoint.welcome.v1",
  data: <JSON EndpointServerWelcome> }` (endpoint.rs:157-183).
- The server then pushes:
  - **snapshots** as `EndpointControl { kind: "shell.snapshot.v1",
    data: <JSON ClientShellSnapshot> }` (endpoint.rs:112-118
    `snapshot_message` — serde_json INSIDE the bincode envelope): the full
    projection incl. `commands`, `focused_workspace_id/tab_id/pane_id`,
    workspaces/tabs/panes/agents (wire.rs:916-952).
  - **pane surfaces** as `ServerMessage::PaneSurface(PaneSurfaceFrame)`
    (bincode struct; src/server/render_stream.rs:207): `boot_id`,
    `projection_revision`, `surface_revision`, `frame: FrameData`,
    `panes: Vec<PaneSurfacePane>`, `splits: Vec<PaneSurfaceSplit>`,
    `popup: Option<Box<ClientShellPopupSurface>>`, `graphics`
    (wire.rs:1268-1281). `ClientShellPopupSurface` (wire.rs:1312-1322):
    `terminal_id`, `title`, `width/height: Option<PopupSize>`,
    `frame: FrameData`, `mouse_reporting`, `sgr_pixel_mouse`,
    `pixel_width/height`. `FrameData` (wire.rs:763-777): `cells:
    Vec<CellData>` (row-major, len = width*height), `width`, `height`,
    `cursor: Option<CursorState>`, `hyperlinks: Vec<String>`,
    `graphics: Vec<u8>`. `CellData` (wire.rs:697-709): `symbol: String`,
    `fg: u32`, `bg: u32` (herdr packed colors — 0x00 named/reset, 0x01
    indexed, 0x02 RGB — the SAME packing venule's P6f `client.ansi.CellStyle`
    already models), `modifier: u16` (ratatui bits + underline-style bits
    12-15 — same as venule's MOD_* constants), `skip: bool`,
    `hyperlink: Option<u32>`.
  - Other messages venule must tolerate (observed live): tags 6
    (WindowTitle), 8 (MouseCapture), 12 (ClientShellSnapshot legacy
    bincode), 17 (ClientShellKeyboardReportAll), 19 (PaneSurfacePatch).
    Frames are length-delimited, so unknown tags are skipped by offset.

Popup input (client → server): `ClientMessage::ClientShellPopupInput {
terminal_id, events: Vec<ClientPaneInputEvent> }` (wire.rs:509,
1239-1246 → src/server/headless.rs:2458-2495: the server checks
`terminal_id` against the CURRENT popup and delivers the events to the
popup's terminal runtime). `ClientPaneInputEvent` (wire.rs:161-186):
`Key { code: ClientKeyCode, modifiers: u8, kind: ClientKeyKind,
repeat_count: u16, shifted_codepoint: Option<u32>, generated_text:
Option<String>, tracks_release: bool, physical_key_id: Option<u32>,
windows_record: Option<WindowsKeyRecord> }` | `TextCommit(String)` |
`Mouse {...}` | `Paste(String)`. The real client shell sends TextCommit for
printable text (client/shell/input.rs:265-277) and `Key` events for special
keys (input.rs:1176-1186 `from_terminal_key`). Routing: while a popup is
open, `route_key_press` returns the popup target for EVERY key
(input.rs:632-634) — the popup gate precedes prefix/mode handling.

### 1.5 bincode 2.0.1 wire encoding (empirically characterized)

herdr pins `bincode = "2"` / Cargo.lock 2.0.1. The standard config does NOT
use LEB128; it uses WIDTH-CLASSIFIED integers (verified with a standalone
bincode 2.0.1 probe and against live traffic —
evidence/command-bindings/probe_endpoint.log):

- `v <= 250`      → `[v]` (1 byte)
- `v <= 65535`    → `[0xfb][u16 LE]`
- `v <= 2^32-1`   → `[0xfc][u32 LE]`
- else            → `[0xfd][u64 LE]`

This applies to every integer field (u8/u16/u32/u64), String/Vec length
prefixes, AND enum variant tags. `bool` = 1 byte; `Option<T>` = 1-byte tag
(0=None, 1=Some) + T; `String` = width-classed byte length + UTF-8;
`char` = raw UTF-8 without length (not needed by venule).

Frozen variant tags (herdr-src wire.rs frozen tests, 2695-2775):
`ClientMessage`: TerminalHello=0, Input=1, …, ClientShellHello=11,
ClientShellResize=12, ClientShellPaneInput=13, **ClientShellPopupInput=14**,
ClientShellEndpointRequest=15, …, **EndpointControl=20**.
`ServerMessage`: Welcome=0, Terminal=1, …, ClientShellSnapshot=12,
**PaneSurface=13**, SemanticNotification=14, ClientShellError=15, …,
PaneSurfacePatch=19, **EndpointControl=20**.
`ClientPaneInputEvent`: Key=0, **TextCommit=1**, Mouse=2, Paste=3.
`ClientKeyCode`: Backspace=0, Enter=1, Left=2, Right=3, Up=4, Down=5,
Home=6, End=7, PageUp=8, PageDown=9, Tab=10, BackTab=11, Delete=12,
Insert=13, Esc=14, Char=15, F=16, Null=17. `ClientKeyKind`: Press=0,
Repeat=1, Release=2. Modifier bits are crossterm 0.29 KeyModifiers
(crossterm-0.29.0/src/event.rs:841-846): SHIFT=0x01, CONTROL=0x02,
ALT=0x04, SUPER=0x08, HYPER=0x10, META=0x20.

### 1.6 $HERDR_BIN_PATH — where it comes from

The herdr SERVER sets it; clients never expand it:

- pane environments: `apply_pane_base_env` (src/integration/env.rs:28-33)
  sets `HERDR_BIN_PATH` = `launch_executable()` (the server binary) plus
  `HERDR_SOCKET_PATH` for every pane;
- shell-command children: `custom_command_env` (custom_commands.rs:250-254)
  sets `HERDR_BIN_PATH` = server `current_exe`;
- plugin pane launches (src/app/api/plugins/panes.rs:273-278).

Live value on this machine: `/Users/lucasfreytorreshanson/.local/libexec/
herdr-patched` (the running server binary; visible in the pane env of any
herdr pane — verified `env | grep HERDR`). Because venule executes bindings
through `command.invoke` (§1.2), the SERVER expands `$HERDR_BIN_PATH` —
venule performs no expansion at all. (A venule-side spawn would have had to
inherit `HERDR_BIN_PATH` from its own herdr-pane environment; that path is
documented in §4 as the rejected alternative.)

### 1.7 What `plugin pane open` does, and why popups are invisible to herdr.sock

`herdr plugin pane open --plugin ID --entrypoint ID` (src/cli/plugin.rs:
688-810) is a thin CLI: it sends `plugin.pane.open`
(`PluginPaneOpenParams { plugin_id, entrypoint, placement?, width?,
height?, workspace_id?, target_pane_id?, direction?, cwd?, env?, focus }`)
over herdr.sock and prints the response. The server
(src/app/api/plugins/panes.rs) opens the plugin manifest's entrypoint pane —
for Lucas's herdr-omni (`~/.config/herdr/plugins/herdr-omni/herdr-plugin.toml`)
the `picker` entrypoint is `placement = "popup"`, 90%×90%, command
`./bin/herdr-omni`.

A popup is `state.popup_pane` (src/app/popup.rs:67-171): a PTY terminal
floating over the UI, NOT part of any tab layout. Consequences on the plain
API (all verified live, probe_api.log):

- `pane.list` / `session.snapshot` enumerate tab-layout panes only
  (src/app/creation.rs:163-198) → the popup never appears (8 panes before
  and after opening it).
- `pane.read` / `pane.send_text` / `pane.send_keys` resolve ids through the
  tab layout (src/app/ids.rs:107-145 `parse_pane_id` → `find_pane` →
  `ws.pane_state`) → a popup pane_id is unresolvable there.
- No popup events exist (src/api/schema/events.rs has no popup variants).
- `popup.close` (src/app/api.rs:1210-1214) closes it; when the omni process
  exits, `PaneDied` auto-closes the popup (app/api.rs:209-217).

So the popup is WRITE-ONLY on venule's transport: openable
(`plugin.pane.open` / `command.invoke`), closable (`popup.close`), but
neither enumerable nor readable nor addressable by pane id. The ONLY
channel that exposes popup CONTENT and accepts popup INPUT is the endpoint
(`ClientShellPopupSurface` + `ClientShellPopupInput`).

### 1.8 Live verification (evidence/command-bindings/)

(The probes are Blood now — `probe_api` / `probe_endpoint` binaries in
that directory; the `.py` originals named below were deleted in the
python-free cleanup. The committed `.log` evidence is unchanged.)

`probe_api.py` / `probe_api.log` (plain API): baseline 8 panes, focus
w9:p1Q; `command.invoke(bogus)` → command_not_found; `herdr plugin pane
open` → ok; popup invisible in pane.list/session.snapshot; `popup.close`
→ baseline restored byte-identically.

`probe_endpoint.py` / `probe_endpoint.log` (endpoint protocol): hello →
welcome (v0.9.5, 40 methods); snapshot JSON carries
`{"command_id": "cmd_1672-1794303866381422000-1_0", "binding_label":
"prefix+g", "binding_labels": ["prefix+g"], "action": "Shell",
"description": "Open Herdr Omni"}` + focused ids (w9/w9:t1/w9:p1Q);
`command.invoke` with that id over herdr.sock → `{"result":{"type":"ok"}}`
→ the REAL omni popup opened; the PaneSurface carried it
(terminal_id=term_663af5691b7de11c, title 'Herdr Omni', 69×19 cells) with
omni's own UI — "Herdr Omni v0.17.2 — Ctrl+Y preview · tab switch · esc",
tabs `[All] (51) Workspaces (10) Agents (3) Tabs (2) Actions (36)`, the
workspace list, RGB colors; `TextCommit("p4")` to the popup terminal
changed the cells ("p4" appeared in the popup frame — keystrokes reach
omni); `popup.close` → baseline restored (8 panes, focus w9:p1Q).

## 2. Mechanism decision

**Chosen: API `command.invoke` (herdr's own client-shell execution path) +
the endpoint protocol for the command manifest, popup surface and popup
input. No process spawn in venule; no `$HERDR_BIN_PATH` expansion in
venule.**

Why not the alternatives:

- **(a) `command.invoke` alone on herdr.sock** — blocked: `command_id`
  comes only from the client-shell projection (§1.3). The endpoint snapshot
  unblocks it, and the endpoint is needed anyway for popup display/input
  (§1.7), so the manifest arrives for free.
- **(a') `plugin.pane.open` called directly** — works on herdr.sock, but it
  pattern-matches the command TEXT (`plugin pane open --plugin X
  --entrypoint Y`) instead of executing the configured command; it covers
  only that command shape, not "any shell command he configures" (e.g.
  `echo hi`, `type = "popup"`/`"pane"`/`"plugin_action"` bindings).
  `command.invoke` executes ALL four action types server-side.
- **(b) venule-side process spawn** (`/bin/sh -lc`, std.sys.Process) —
  works, but diverges from herdr's execution path in ways that matter:
  venule would have to supply `HERDR_BIN_PATH` itself (its herdr-pane
  environment carries it, but a venule started outside herdr would not —
  the command would fail with sh's error), and `HERDR_ACTIVE_*`/cwd parity
  would be venule's approximation of the server's focused-pane state.
  `command.invoke` gets all of that from the server exactly as herdr's own
  client gets it. Kept as a documented fallback idea only.

The chosen mechanism is 1:1 with herdr's client shell: same projection →
same id resolution → same `command.invoke` → same server-side execution →
same popup surface → same popup input routing.

## 3. venule design

### 3.1 New module `client/endpoint.blood`

- `connect(client_socket_path) -> i32 raw fd` (from_raw/-1 pattern; the
  client socket path is derived from venule's API socket path by inserting
  `-client`, mirroring herdr's derivation — socket_paths.rs:36-50),
  followed immediately by `send_hello(fd, rows, cols)` — the §1.4
  `endpoint.hello.v1` payload. **A bare connect is silent**: the server
  pushes nothing (no welcome, no snapshot, no surface) until the hello
  arrives — proven live (the first proof run connected bare, the manifest
  stayed empty, and every command binding fell back to the built-in
  picker; sending the hello fixed it). surface_size = venule's real
  host grid (the popup geometry derives from it).
- Per-tick `drain`: `std.sys.Net.readable(fd)` gate → `recv_upto` into a
  persistent `rx` buffer → extract complete `[u32LE len]`-framed messages →
  dispatch by ServerMessage tag:
  - 20 EndpointControl → kind `endpoint.welcome.v1` (ignored) /
    `shell.snapshot.v1` → parse the snapshot JSON (std.json): store the
    `commands` manifest (binding_label(s), command_id, action, description)
    + `focused_workspace_id/tab_id/pane_id`; other kinds ignored.
  - 13 PaneSurface → bincode-decode the struct SEQUENTIALLY up to the
    `popup` field (boot_id, 2×u64, main FrameData walked-and-discarded,
    panes walked, splits walked) and store the popup: `terminal_id`,
    `title`, cells (symbol + fg/bg/modifier → `client.ansi.CellStyle` —
    the P6f packing is identical), frame width/height. `popup = None`
    clears the stored popup (close detection — omni's esc/enter exits the
    process and the server auto-closes; `PaneDied` path).
  - other tags → skipped by frame length (no decode).
- `command_id_for(manifest, key_label) -> Option<str>` — exact match of
  the config key string (case-folded, trimmed) against the manifest entry's
  `binding_label`/`binding_labels` (the herdr client shell's fallback
  resolution, actions.rs:193-205, minus its uniqueness requirement —
  documented divergence: venule takes the first match).
- `popup_send_text(terminal_id, text)` / `popup_send_key(terminal_id,
  label)` — encode `ClientShellPopupInput`: printable label → TextCommit;
  named keys → Key events (enter/bs/esc/tab/shift+tab/up/down/left/right/
  home/end/f1-f4; `ctrl+X`/`alt+X` → Char(X) + crossterm modifier bits).
  venule sends Press with `tracks_release = false` (no release tracking —
  herdr's own TextCommit path has no key tracking either; documented).
- `send_popup_close` is NOT exposed: omni closes itself (esc/enter) and the
  server auto-closes on process exit; venule also calls `popup.close`
  (existing api pattern) only if the endpoint dies while a popup is stored
  — hmm, no: documented — venule leaves popup lifecycle to omni + the
  server (parity: the popup is server state and survives a client
  disconnect in both clients).

### 3.2 `client/api.blood` — `command_invoke`

`command_invoke(command_id, workspace_id, tab_id, pane_id) -> (bool, str)`
over the existing `call()` NDJSON pattern: `{"id":...,"method":"command.invoke","params":{"command_id":...,"workspace_id":...,"tab_id":...,"pane_id":...}}`
(the focused ids from the latest snapshot — herdr client-shell parity,
actions.rs:244-250). Returns (ok, error message) — `command_not_found` /
`command_failed` / transport errors become venule notes.

### 3.3 `client/keymaps.blood` — command bindings execute

- New action `VenuleAction::Command { command: str, key: str }` (the
  command text + the raw config key string for manifest matching).
- `build_table` step 2: EVERY `[[keys.command]]` binding now yields
  `.Command { command, key }` — the P3b `is_picker` heuristic (command text
  contains "omni"/"picker" → `.Picker`) is REMOVED from the table build.
- The built-in picker becomes a FALLBACK decided at dispatch time (§3.4).
  Tests asserting the old `.Picker` mapping are updated (P3b row-12
  fixtures): with a command binding present the table yields `.Command`.

### 3.4 `client/main.blood` — dispatch, rendering, input

- Startup: connect the endpoint (best effort; note on failure — venule
  degrades to the built-in picker / Recognized notes, exactly as before).
  The endpoint fd follows the `from_raw`/`close_quiet(move fd)` linear
  pattern (raw -1 sentinel when disconnected).
- Every tick (after key processing, before render): `endpoint.drain` —
  keeps the snapshot manifest and popup state fresh.
- `.Command` dispatch (prefix mode or direct):
  1. `command_id_for(manifest, key)` → `command_invoke(id, focused ids)`.
  2. On ok: note "command invoked (<label>)" — the popup (or pane) appears
     via the next surface; nothing else.
  3. On failure (no manifest / no id / server error): FALLBACK — if the
     command text looks omni-ish (contains "omni" or "picker", the P3b
     heuristic) enter the built-in picker with note
     "command binding unresolved — built-in picker"; otherwise
     `.Recognized`-style note. The built-in picker NEVER fires while a
     command binding executes successfully (no double-fire).
- Popup mode: when the drain stores a popup (`popup_active`), the render
  dispatch checks it FIRST (herdr's popup gate precedes overlays/modes —
  input.rs:632): a bordered cell-based overlay panel (title bar = the
  popup's title; cells → SGR through the existing `client.ansi.sgr_for` /
  `CellStyle` — identical color packing, §1.4) centered on the host
  terminal; the normal grid/sidebar view is replaced while it is open
  (same contract as the picker/copy views). Keys while `popup_active` ALL
  route to the popup (`popup_send_text` / `popup_send_key`) — herdr parity
  (input.rs:632-634): the popup gate precedes prefix mode, copy mode and
  pass-through; venule's rename overlay is likewise superseded while the
  popup is open (documented).
- Popup close: the next surface with `popup = None` clears `popup_active`
  and the normal view returns (no explicit close call — §3.1).
- Preservation: the endpoint connection is a READER; the only server
  mutations are the `command.invoke` the user triggers (that IS the
  feature) and whatever omni does. `pane.list`/focus are untouched.

### 3.5 Built-in picker fate (mission requirement)

herdr uses the command binding whenever one exists (§1.2) — so venule's
built-in picker is now a FALLBACK ONLY: it fires when a `[[keys.command]]`
binding is present but cannot be executed (endpoint down / manifest stale /
`command.invoke` error) and the command text is omni-ish. With NO command
binding configured, `prefix+g` is simply unbound (herdr parity — herdr's
omni IS the binding; there is no default picker), and the built-in picker
code path stays reachable only through the degraded-fallback route. Both
facts are documented in PROGRESS.md; no silent double-fire.

## 4. Risks / documented divergences

- Label matching is exact-string (case-folded) between the config key and
  the manifest `binding_label(s)`; herdr normalizes binding strings further
  (aliases). A config key written in a shape herdr normalizes differently
  than verbatim would fall to the picker fallback with a note. (Lucas's
  live config matches verbatim: "prefix+g" == binding_label "prefix+g".)
- command_id staleness across server restart/reload: the manifest refreshes
  via pushed snapshots; a stale id surfaces as `command_not_found` → the
  documented fallback path.
- Popup cursor/graphics: venule renders popup CELLS only (the cursor field
  and kitty graphics in the popup frame are not rendered — omni's TUI
  paints its own cursor affordances; documented).
- The endpoint is a second server connection (herdr-client.sock); it
  coexists with the real client shell (verified live — the probe connection
  did not disturb Lucas's session).
- Surface stream volume: full surfaces (~10-50KB) stream continuously;
  venule drains per tick and decodes sequentially — acceptable at venule's
  30Hz loop (the client shell does the same work per frame).