# DESIGN — P6e: PANE LAYOUT MANAGEMENT parity (split/zoom/resize/swap/move)

Status: designed on top of main @ 3b31955 (P6d). Grounding read from the
pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only.
Live server: herdr 0.9.5, pid 1672, never restarted. Mission: venule manages
tabs but not pane layout; a drop-in replacement for Lucas must drive herdr's
pane management (split/zoom/resize/swap/move/focus-direction) from the TUI.

## 1. herdr's DEFAULT keybindings for pane operations (grounding)

`KeysConfig::default()` — .refs/herdr-src/src/config/model.rs:1120-1188:

| herdr field | default binding | herdr action |
| --- | --- | --- |
| `split_vertical` | `prefix+v` (side by side) | `SplitVertical` |
| `split_horizontal` | `prefix+minus` (stacked) | `SplitHorizontal` |
| `close_pane` | `prefix+x` | `ClosePane` |
| `zoom` | `prefix+z` (toggle) | `Zoom` |
| `resize_mode` | `prefix+r` (enter resize mode) | `EnterResizeMode` |
| `resize_pane_left/down/up/right` | UNSET (resize-mode keys only) | `ResizePane*` |
| `swap_pane_left/down/up/right` | `prefix+shift+h/j/k/l` | `SwapPane*` |
| `focus_pane_left/down/up/right` | `prefix+h/j/k/l` | `FocusPane*` |
| `cycle_pane_next/previous` | `prefix+tab` / `prefix+shift+tab` | `CyclePane*` |
| (pane move) | **NO TUI BINDING EXISTS** — `KeybindAction`
  (src/input/keybindings.rs:20-95) has `MoveTabPrevious/Next` but no
  MovePane; `pane.move` is reachable via the CLI only
  (`herdr pane move`, src/cli/pane.rs:34) | — |

In resize mode (src/client/shell/input.rs:1042-1070, `route_resize_key`):
`h`/`Left`, `j`/`Down`, `k`/`Up`, `l`/`Right` fire `ResizePane*`; `Esc`,
`Enter`, the resize_mode binding's own right-hand key, or a resize_mode
DIRECT binding exit the mode (`matches_prefix_key`/`matches_direct_key`,
src/config/keybinds.rs:255-265 — the prefix-triggered binding's combo is
the right-hand key, so bare `r` exits when the binding is `prefix+r`).
Every other key — INCLUDING the prefix key `ctrl+b` — is dropped in resize
mode (the Resize mode arm intercepts before any prefix handling; herdr
enters Prefix mode only from the Terminal and Copy arms).

### 1.1 Lucas's live config (~/.config/herdr/config.toml)

Overrides that matter here (config-aware dispatch, P6c model):

- `split_vertical = "prefix+|"` (tmux-style `bind |`) — replaces `prefix+v`
- `split_horizontal = "prefix+-"` — replaces `prefix+minus`
- `reload_config = "prefix+r"` — **collides with the default
  `resize_mode = "prefix+r"`**. herdr's conflict rule (src/config/keybinds.rs:
  1099-1108): a Default-source registration conflicting with an earlier
  User-source registration is silently DISABLED ("kept {first}, disabled
  {field}"). User source registers before Default, so in real herdr with
  Lucas's config **resize mode is keyboard-unreachable** — `prefix+r`
  reloads the config instead. venule's `build_table` already mirrors this
  (client/keymaps.blood step 3 skips defaults on taken labels; the P6c test
  asserts `prefix+r` → ReloadConfig). Consequence for the P6e proof: the
  harness run uses a scratch config (the live config minus the
  `reload_config` override) so herdr's default `resize_mode` binding
  survives — the SAME conflict herdr itself resolves identically. Documented
  divergence: none — this is herdr's own rule; only the proof input config
  differs.
- No overrides for zoom/swap/focus/close_pane/cycle: herdr defaults apply.

### 1.2 herdr's TUI dispatch → API params (grounding)

src/client/shell/actions.rs:1030-1120 (`endpoint_method_for_action`):

- `FocusPane{Left,Down,Up,Right}` →
  `PaneFocusDirection { pane_id: focused_pane, direction: left|down|up|right }`
- `SwapPane{Left,Down,Up,Right}` →
  `PaneSwap { pane_id: focused_pane, direction: Some(dir), source_pane_id: None, target_pane_id: None }`
- `SplitVertical` → `PaneSplit { workspace_id: Some(focused_workspace), target_pane_id: focused_pane, direction: Right, ratio: None, cwd: None, focus: true, right_click: default, env: {} }`
  `SplitHorizontal` → same with `direction: Down`. (SplitDirection is
  `right|down` only — src/api/schema/common.rs:72-75.)
- `CyclePane{Next,Previous}` → client-side position math over the focused
  tab's panes → `PaneFocus { pane_id }` (venule keeps its existing flat-list
  approximation — P3b, unchanged).
- `Zoom` → `PaneZoom { pane_id: focused_pane, mode: Toggle }`
- `ResizePane{Left,Down,Up,Right}` →
  `PaneResize { pane_id: focused_pane, direction: dir, amount: None }`
  (`amount: None` → server default 0.05, clamped to [0, 0.5] —
  src/app/api/panes.rs:734-739.)
- `ClosePane` → `PaneClose { pane_id }` → `{"type":"ok"}`.
- `EnterResizeMode` → client-side mode switch (no API call).

## 2. EXACT param shapes (herdr-src src/api/schema/panes.rs)

```rust
// :19 — split (method "pane.split")
PaneSplitParams {
  workspace_id: Option<String>,      // omit or set; target_pane_id wins
  target_pane_id: Option<String>,
  direction: SplitDirection,         // "right" | "down" (required)
  ratio: Option<f32>,                // omit -> server 0.5
  cwd: Option<String>,
  focus: bool,                       // default false; herdr TUI sends true
  right_click: PaneRightClickTarget, // default "herdr"
  env: HashMap<String,String>,       // default {}
}
// response: {"type":"pane_info","pane":{PaneInfo}} (app/api/panes.rs:142)

// :64 — swap (method "pane.swap"); all fields optional, but the TUI sends
// pane_id + direction (direction-form) — NOT source/target (target-form).
PaneSwapParams {
  pane_id: Option<String>,
  direction: Option<PaneDirection>,  // "left"|"right"|"up"|"down"
  source_pane_id: Option<String>,
  target_pane_id: Option<String>,
}
// response: {"type":"pane_swap","swap":PaneSwapResult}
//   PaneSwapResult (:521) { changed: bool, reason: Option, source_pane_id: String,
//                           target_pane_id: Option<String>, focused_pane_id: String,
//                           layout: PaneLayoutSnapshot }

// :76 — move (method "pane.move")
PaneMoveParams {
  pane_id: String,                   // required
  destination: PaneMoveDestination,  // tagged {"type": "..."}:
  //   Tab { tab_id, target_pane_id: Option, split: SplitDirection, ratio: Option<f32> }
  //   NewTab { workspace_id: Option<String>, label: Option<String> }
  //   NewWorkspace { label: Option<String>, tab_label: Option<String> }
  focus: bool,                       // default false; the CLI defaults true
}
// response: {"type":"pane_move","move_result":PaneMoveResult}
//   PaneMoveResult (:542) { changed, reason, previous_pane_id,
//     previous_workspace_id, previous_tab_id, pane: PaneInfo,
//     source_layout, target_layout, created_workspace }

// :109 — zoom (method "pane.zoom")
PaneZoomParams { pane_id: Option<String>, mode: PaneZoomMode } // "toggle"|"on"|"off"
// response: {"type":"pane_zoom","zoom":PaneZoomResult}
//   PaneZoomResult (:572) { changed, zoom_changed, focus_changed, reason,
//     pane_id, focused_pane_id, zoomed: bool, layout }

// :128 — layout query (method "pane.layout")
PaneLayoutParams { pane_id: Option<String> }
// response: {"type":"pane_layout","layout":PaneLayoutSnapshot}
//   PaneLayoutSnapshot (:593) { workspace_id, tab_id, zoomed: bool,
//     area: Rect, focused_pane_id, panes: Vec<PaneLayoutPane>, splits: Vec<PaneLayoutSplit> }
//   PaneLayoutPane (:612) { pane_id, focused, rect: {x,y,width,height} }

// :222 — focus direction (method "pane.focus_direction")
PaneFocusDirectionParams { pane_id: Option<String>, direction: PaneDirection } // required
// response: {"type":"pane_focus_direction","focus":PaneFocusDirectionResult}
//   (:646) { changed, reason, source_pane_id, focused_pane_id: Option<String>, layout }

// :229 — resize (method "pane.resize")
PaneResizeParams {
  pane_id: Option<String>,
  direction: PaneDirection,          // required
  amount: Option<f32>,               // omit -> server default 0.05 (ratio)
}
// response: {"type":"pane_resize","resize":PaneResizeResult}
//   (:663) { changed, reason, pane_id, focused_pane_id, layout }
```

## 3. venule design

### 3.1 New actions (client/keymaps.blood)

`VenuleAction` gains: `SplitVertical`, `SplitHorizontal`, `Zoom`,
`ResizeMode`, `SwapPane(dir)`, `FocusPane(dir)`, `ClosePane`, `MovePane`.

`action_for_field` mapping (config-aware per the P6c dispatch model — the
bindings come from the effective table, so Lucas's overrides apply):

- `split_vertical` → `SplitVertical`; `split_horizontal` → `SplitHorizontal`
- `zoom` → `Zoom`; `resize_mode` → `ResizeMode`; `close_pane` → `ClosePane`
- `swap_pane_{left,down,up,right}` → `SwapPane("left"|"down"|"up"|"right")`
- `focus_pane_{left,down,up,right}` → `FocusPane(dir)` — **upgrade**: the
  P3b flat-list approximation mapped these to CyclePrev/CycleNext; herdr
  drives directional server focus (PaneFocusDirection). venule now matches
  herdr. `cycle_pane_next/previous`, `next/prev_tab`, agent/workspace
  cycling keep the documented flat-list approximation (unchanged behavior).
- `move_pane` (venule extension, see 3.2) → `MovePane`.

### 3.2 pane.move trigger — documented venule extension

herdr has NO TUI binding for pane move (KeybindAction has no MovePane; the
CLI `herdr pane move` is the only surface). venule binds `MovePane` to
`prefix+m` **iff the label is free** in the effective table (checked after
user overrides + commands + defaults, so a config that binds prefix+m wins —
config-aware). Semantics: move the SELECTED pane to a NEW TAB in its current
workspace (`PaneMoveDestination::NewTab { workspace_id, label: None }`,
`focus: true` — the herdr CLI's default focus). This is the only move
destination reachable without a prompt; `--tab <id>` / `--new-workspace`
stay CLI/API-only (documented gap, §5).

### 3.3 Resize mode (client/main.blood)

New `resize_active` state, mirroring herdr's Resize MODE (not a one-shot):

- entry (`ResizeMode` action): `resize_active = true`; query
  `pane.layout { pane_id }` and report the selected pane's rect in the
  status note ("resize mode WxH — h/j/k/l · r/esc exit").
- while active, EVERY key is consumed (herdr's Resize arm intercepts before
  prefix handling — `ctrl+b` does NOT enter prefix mode):
  - `esc`, `enter`, or the resize_mode binding's own right-hand label
    (looked up from the effective table — config-faithful: `prefix+r` →
    bare `r` exits) → exit, back to the previous view chain (copy state,
    if retained, resumes — herdr's `copy_or_terminal_mode`).
  - `h`/`left`, `j`/`down`, `k`/`up`, `l`/`right` → `pane.resize { pane_id,
    direction }` (amount omitted — server default 0.05, herdr parity);
    the result's layout snapshot yields the new rect for the status note;
    `changed: false` → "resize <dir>: unchanged" (e.g. no neighbor).
  - everything else → dropped.
- copy-mode interaction: `prefix+r` from copy mode enters resize mode with
  the copy state retained (herdr: prefix arm → EnterResizeMode → mode
  switch; exit returns via copy_or_terminal_mode). venule keeps
  `copy_active` untouched across resize mode.

### 3.4 Layout-change handlers → API + re-render (client/main.blood)

Every handler: call the API with the params from §1.2/§2, refresh the
snapshot (`pane.list` + `workspace.list` + `build_groups` — the same
refresh the NewTab/CloseTab handlers already do), adjust `sel`, set the
status note, and re-render (the 33ms loop redraws; `need_clear` on view
rebuilds). venule's grid view is a single-pane screen render (P2/P3a), so
"the pane grid reflects the new layout" = the refreshed pane list drives
selection/indices/sidebar groups, and the status note carries the server
state:

- `SplitVertical/Horizontal` → `pane.split { workspace_id, target_pane_id,
  direction: "right"|"down", focus: true }` → response `result.pane.pane_id`
  = the new pane → select it (herdr focuses it) → note
  "split <old> -> <new> (N in <tab>)" (N = panes in the same tab after the
  split — the two-pane proof).
- `Zoom` → `pane.zoom { pane_id, mode: "toggle" }` → then VERIFY with
  `pane.layout { pane_id }` and report the layout's `zoomed` flag ("zoom
  <pane>: ON/OFF (pane.layout)") — the proof's "confirm the zoomed state".
  Selection follows `focused_pane_id` when it changed.
- `SwapPane(dir)` → `pane.swap { pane_id, direction: dir }` → note
  "swapped <source> <-> <target>" (or "unchanged" with `changed: false`);
  select `focused_pane_id`.
- `FocusPane(dir)` → `pane.focus_direction { pane_id, direction: dir }` →
  on `changed` select `focused_pane_id`, note "focus <dir> -> <pane>";
  else "no pane <dir> (focus unchanged)" — herdr has no fallback cycle.
- `ClosePane` → `pane.close { pane_id }` → refresh; select the refreshed
  list's `focused` pane (the server decides where focus lands), else clamp.
- `MovePane` → `pane.move { pane_id, destination: {"type":"new_tab",
  "workspace_id": <ws>}, focus: true }` → note "moved <pane> -> tab <id>"
  (tab id from `result.move_result.pane.tab_id`); selection stays on the
  moved pane (found by pane_id in the refreshed list).

### 3.5 API surface (client/api.blood)

New typed wrappers over the existing `call()` connect→send→recv→close
pattern, each owning its Cursor pipeline (the P2 ownership rule):
`pane_split`, `pane_zoom`, `pane_resize`, `pane_swap`,
`pane_focus_direction`, `pane_move_new_tab`, `pane_close`,
`pane_layout_info` (zoomed + selected pane's rect). Small owned result
structs; `check_error` on every envelope; optional nested fields via
`get_field` + `.Some` within one scope. A live lifecycle test (scratch
tab focus:false → split → 2 panes → zoom on/off verified via pane.layout →
resize changed → move → close → gone → inventory preserved) joins the
existing rename/input live tests.

### 3.6 Preservation

Lucas's real 8 panes are untouched structurally: the proof drives ONLY
scripted scratch (tab created focus:false, all layout ops target the
scratch panes via the client selection). herdr's split/zoom/move carry
`focus: true` (herdr/CLI parity), so SERVER focus leaves w9:p1Q during the
run; the evidence script restores it with `herdr pane focus w9:p1Q` after
the harness exits, before the after-inventory — the before/after contract
(8 panes, identical id sets, focus w9:p1Q, zero leaks) holds exactly.

## 4. Proof plan (STEP 3, harness/pty_harness)

Scratch config `evidence/pane-layout/proof-config.toml` = the live config
minus `reload_config = "prefix+r"` (so herdr's default `resize_mode =
"prefix+r"` survives; reload falls back to its `prefix+shift+r` default).
One harness run, 80x24, exit 0:

1. `prefix+c` → scratch tab (focus:false, label "venule"); digit `9` →
   select the scratch pane [9/9].
2. `prefix+|` (Lucas's split_vertical) → SPLIT: frame shows the new pane
   rendered + "split … (2 in …)" note; pane evidence: 2 panes in the
   scratch tab.
3. `prefix+z` → ZOOM: "zoom …: ON (pane.layout)"; `prefix+z` again → OFF
   (toggle restored before teardown).
4. `prefix+r` → resize mode (rect note); `l` → RESIZE right (new WxH in
   the note — size change confirmed); `esc` → exit.
5. `prefix+H` (shift+h, swap left) → SWAP: "swapped … <-> …".
6. `prefix+L` / `prefix+H` → FOCUS-DIRECTION both ways ("focus … -> …").
7. `prefix+m` → MOVE: "moved … -> tab …" (venule extension).
8. `prefix+shift+x` → close the moved pane's tab; select the remaining
   scratch pane; `prefix+shift+x` → close the scratch tab.
9. `prefix+d` → detach, exit 0.

Evidence: `evidence/pane-layout/` — session log + raw, replayed frames +
manifest (`harness/render_capture`), proof-config.toml, pane/tab inventory
before/after (`herdr pane list` / `herdr tab list`), focus restore receipt,
preservation note. Server never restarted (pid 1672 checked before/after).

## 5. Deferred gaps (documented, not implemented)

- Drag/mouse resize + drag-split (herdr mouse.rs ClientChromeDrag::PaneSplit)
  — venule has no mouse capture.
- `pane.move --tab <id>` / `--new-workspace` destinations (prompt-free TUI
  move covers NewTab only).
- `layout.set_split_ratio` / `layout.export` / `layout.apply` (herdr drives
  ratio via mouse drag; no keybinding).
- `pane.neighbor` / `pane.edges` query actions (herdr exposes them via API
  only; no default keybinding).
- herdr's navigate-mode pane focus (direct h/j/k/l) — venule has no
  navigate mode (P3b, unchanged).
- The automatic-rename plugin boundary (P3b) and the herdr-omni server-side
  overlay (P3b picker approximation) remain as documented.