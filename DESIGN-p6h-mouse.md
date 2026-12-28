# DESIGN-p6h-mouse.md — venule P6h: MOUSE support (herdr parity)

Mission: venule currently has NO mouse support (keyboard only). herdr has a
full mouse model (src/client/shell/mouse.rs, ~2400 lines). This phase grounds
herdr's model (§1-§2), implements the CORE interactions (§3-§4), and records
divergences/deferrals (§5). Proof: evidence/mouse/ (§6).

Repo state at phase start: main @ 22ca0bf (license commit; P6g at 483a483).
Tag v2026.0.0-beta + GitHub Release already cut by the parent — NOT touched
here. Pinned herdr source: .refs/herdr-src (rev 2ecf19a9, v0.9.5, read-only).

---

## §1 herdr's mouse model — grounding (read-only sources)

### §1.1 Host-terminal capture: which DECSET modes, written when

herdr's client shell is a crossterm app. Host mouse capture is enabled in
`src/client/terminal_setup.rs` (`set_mouse_capture`, lines 615-648):

- gated by the config `ui.mouse_capture` — **default true**
  (src/config/model.rs:1207 `mouse_capture: true`; Lucas's live config does
  NOT override it — verified ~/.config/herdr/config.toml `[ui]` holds only
  sidebar_min_width/prompt_new_tab_name).
- on non-Windows the enable is crossterm 0.29's `EnableMouseCapture`
  (Cargo.toml: `crossterm = "0.29"`). The vendored crossterm 0.29.0 source
  (nix store) writes, in order (src/event.rs:321-336):

      ESC[?1000h  (normal tracking: press/release)
      ESC[?1002h  (button-event tracking: drags)
      ESC[?1003h  (any-event tracking: ALL motion)
      ESC[?1015h  (rxvt encoding: coords > 223)
      ESC[?1006h  (SGR encoding: coords > 223, preferred over rxvt)

- `DisableMouseCapture` writes the inverses in reverse order:
  `ESC[?1006l ESC[?1015l ESC[?1003l ESC[?1002l ESC[?1000l`.
- herdr's teardown additionally clears every mouse-related mode via
  `DISABLE_HOST_MOUSE_REPORTING_SEQUENCE` (src/terminal_modes.rs:3-4):
  `ESC[?1006l ESC[?1016l ESC[?1015l ESC[?1005l ESC[?1003l ESC[?1002l
  ESC[?1000l ESC[?9l` — written unconditionally at setup start and on
  restore (set_mouse_capture calls clear_host_mouse_reporting BEFORE the
  enable; the guard's restore clears again).
- The server side (src/server/headless/render.rs:105-173
  `stream_host_mouse_capture_mode`) keeps host capture on when
  `shell_mouse_capture` (the config) OR a child pane requests mouse
  reporting — with the default config, capture is simply always on.

**Net effect (what matters for venule):** with Lucas's config, herdr's host
terminal runs with 1000+1002+1003+1015+1006 enabled for the whole session;
SGR (1006) is the preferred encoding, so ALL host mouse reports arrive as
SGR sequences. 1003 means bare-motion `Moved` events also arrive.

### §1.2 Mouse escape-sequence parsing (crossterm 0.29 = herdr's parser)

herdr consumes crossterm `MouseEvent`s; crossterm's unix parser
(src/event/sys/unix/parse.rs) dispatches (parse_csi, lines 137-215):

- `ESC [ < ... M|m`  -> **SGR mouse** (parse_csi_sgr_mouse, 718):
  payload `<Cb ; Cx ; Cy`, final `M` = press/drag/wheel, final `m` = release
  (a `Down` re-encoded as `Up`). Cb is the RAW button code.
- `ESC [ M Cb Cx Cy` -> **X10/normal mouse** (parse_csi_normal_mouse, 690):
  exactly 6 bytes; Cb and both coords carry +32.
- `ESC [ <digits> ; <digits> ; <digits> M` -> **rxvt mouse**
  (parse_csi_rxvt_mouse, 663): Cb and coords carry +32; final byte `M` only.

`parse_cb` (lines 763-811) — the single source of event semantics:

      button_number = (cb & 0b11) | ((cb & 0b11000000) >> 4)
      dragging      = cb & 0b100000
      (0,F)=Down(Left)   (1,F)=Down(Middle)  (2,F)=Down(Right)
      (0,T)=Drag(Left)   (1,T)=Drag(Middle)  (2,T)=Drag(Right)
      (3,F)=Up(Left)     (3,T)|(4,T)|(5,T)=Moved
      (4,F)=ScrollUp  (5,F)=ScrollDown  (6,F)=ScrollLeft  (7,F)=ScrollRight
      modifiers: shift = cb&4, alt = cb&8, ctrl = cb&16

Coordinates are 1-based; crossterm subtracts 1 (top-left = 0,0).

### §1.3 Event -> action map (src/client/shell/mouse.rs handle_mouse)

Routing order (handle_mouse, lines 630-2360): overlays -> onboarding ->
popup gate -> chrome drags -> **selection drag/finish (mode-agnostic)** ->
in-progress-selection scroll -> the per-kind match. The load-bearing parts:

| Event / hit | herdr action | Source lines |
|---|---|---|
| Left Down on pane, pane has mouse_reporting | raw mouse forwarded to the pane PTY; gesture held until Up | 2222-2231 |
| Left Down on pane content (no mouse_reporting) | `Selection::anchor(pane, row, col)` starts a selection; **double-click** (same pane, <=350ms, <=1 row/col apart — state.rs:778-783) instead requests WORD selection; then `PaneFocus{pane_id}` | 2232-2280 |
| Left Down on pane's scrollbar rect | `PaneFocus` + scrollbar drag (`PaneScroll` offsets, 33ms-throttled) | 2170-2200 |
| Left Down on a pane-split divider | chrome drag `PaneSplit`; Drag -> `LayoutSetSplitRatio` (ratio clamped 0.1..0.9, 33ms-throttled); Up -> final ratio | 2201-2219, 1146-1195, 1333-1370 |
| Left Down on tab bar / workspace row / agent row / sidebar divider / toggles / scrollbars | tab press (focus on Up), workspace/tab drag-reorder, `PaneFocus` for agent rows, sidebar width/section drags, scrollbar jumps | 1939-2170 |
| Ctrl+Left Down on pane content | `PaneLinkActivate{pane_id, viewport_row, col, ...}` (URL open) | 948-990 |
| Left Drag (selection in progress, any mode) | `update_selection_drag`: cursor follows the mouse; edge autoscroll (immediate jump = dist*3 clamp 3..15, then a 30ms timer, 1 line/tick) | 1740-1750, 206-293 |
| Left Up (selection in progress) | finish; `copy_on_select` (default **true**, model.rs:1208) copies and clears; a just-click (anchor==cursor, never dragged) clears silently | 1752-1775 |
| Right Down | passthrough to pane when the pane owns right-click, else context menus (workspace/tab/pane) | 1786-1850 |
| Middle Down | forwarded to pane when mouse_reporting, else ignored | 2281-2295 |
| Moved | forwarded ONLY to panes with mouse_reporting (hover links otherwise) | 2296-2305 |
| ScrollUp/Down on pane | `PaneFocus` if not focused, then the wheel is forwarded; the SERVER converts wheel to a scrollback scroll of `mouse_scroll_lines` per notch — **default 3** (config.rs:77) — unless the pane's app requested mouse wheel (WheelRouting::MouseReport forwards raw to the PTY) | 2306-2325; server src/server/pane_input.rs:236-300 (apply_scroll), 128-175 |
| Scroll on tab bar | PreviousTab/NextTab bindings | 1852-1875 |
| Scroll on sidebar / workspace body | agent/workspace list scroll | 1876-1905 |
| Copy mode | the SAME selection machinery (mode-agnostic): Down = anchor, Drag = extend, Up = finish/copy; wheel scrolls the copy view (server-side scroll) | 1740-1780, pane_input.rs |

Server-side wheel semantics for a regular pane (pane_input.rs:236-256):
ScrollUp/Down -> `apply_scroll(Wheel, direction, lines=mouse_scroll_lines)`
-> the ghostty viewport moves (scroll_viewport_delta /
set_scroll_offset_from_bottom); Down/Up/Drag/Moved are re-encoded and sent to
the pane PTY (only meaningful when the pane app reads mouse). `pane.read
source=visible` then reflects the scrolled viewport (api_helpers.rs:121-131
read visible_text/visible_ansi after the scroll state moves).

## §2 venule's current state (what exists to reuse)

- client/host.blood + host_term.c: raw mode, poll, unbuffered write. Mouse
  reports will simply arrive in the existing `term_poll_key` byte stream —
  NO C change needed.
- client/keymaps.blood decode_keys: CSI sequences with parameters currently
  fall through to a single "csi" label (mouse bytes are noise today).
- client/main.blood: the 33ms loop, the P6c dispatch order, the note/TTL
  machinery, the P6e resize path (`client.api.pane_resize` + ResizeOutcome
  rect evidence), the P6b copy-mode state (copy_top/cursor/col,
  copy_sel_active/linewise/anchor).
- client/render.blood: copy_frame renders the snapshot with the selection
  model (order_selection/selection_text/selection_counts) — drag-select
  reuses it verbatim. Frame geometry (both frame() and copy_frame()):
  row 0 top border, rows 1..rows-2 content with a 2-codepoint "│ " gutter,
  row rows-1 bottom border; col 0 and col cols-1 are borders, content
  occupies cols 2..cols-2.
- client/api.blood: NDJSON one-request-per-connection wrappers. `pane_focus`
  exists (priv, test-only). Live probes for this phase (evidence/mouse/
  probe logs) verified: `pane.get {pane_id}` -> `result.pane.scroll =
  {offset_from_bottom, max_offset_from_bottom, viewport_rows}`;
  `pane.scroll {pane_id, offset_from_bottom}` -> PaneInfo envelope;
  `pane.link.activate {pane_id, viewport_row, col}` -> accepted
  (`{"type":"pane_link_activated","handled":false}` off-link).
- client/config.blood: parses ALL of config.toml into entries; `[ui]` keys
  are already parsed (ui.sidebar_min_width etc.) — only the accessors are
  missing.

## §3 venule's mouse model (the design)

### §3.1 Host capture (parity: §1.1)

- Enable, after the alt-screen write and config load, gated by
  `ui.mouse_capture` (default true): the crossterm set
  `ESC[?1000h ESC[?1002h ESC[?1003h ESC[?1015h ESC[?1006h`.
- Teardown: herdr's unconditional clear set
  `ESC[?1006l ESC[?1016l ESC[?1015l ESC[?1005l ESC[?1003l ESC[?1002l
  ESC[?1000l ESC[?9l` (a superset of the crossterm disable; matches herdr's
  actual teardown). Registered as a defer at main() top level (after the
  existing cleanup defers) so it runs on EVERY exit path.
- Capture stays on across modes (terminal/copy) exactly as herdr's config
  gate does; mode handling is client-side.

### §3.2 Parsing (parity: §1.2) — new client/mouse.blood

`parse_stream(chunk, carry) -> (Vec<MouseEvent>, Vec<u8> rest, Vec<u8> carry)`:

- MouseEvent = { kind: u64 (0 Down, 1 Up, 2 Drag, 3 Moved, 4 ScrollUp,
  5 ScrollDown, 6 ScrollLeft, 7 ScrollRight — crossterm's kinds), button
  (0 left, 1 middle, 2 right), col, row (0-based), shift/alt/ctrl }.
- Mirrors crossterm's dispatch: SGR (`ESC[<`), X10 (`ESC[M` 6-byte), rxvt
  (`ESC[<digits>...M`). parse_cb bit math identical (§1.2), including the
  SGR `m`-final Down->Up rule and the +32 offsets for X10/rxvt.
- NON-mouse bytes pass through to client.keymaps.decode_keys UNCHANGED —
  decode_keys is not modified, so all existing key behavior is byte-identical.
- SPLIT sequences: a trailing partial mouse sequence (ESC `[` followed by
  `<`, `M`, or a digit, with no final byte yet) is carried to the next poll
  read; everything else behaves exactly as today (a lone trailing ESC still
  decodes "esc"; a partial non-mouse CSI still decodes "alt+[").
- Malformed mouse candidates fall through to decode_keys (today's noise
  path) rather than failing.

### §3.3 Routing (parity: §1.3, adapted to venule's single-pane views)

Mouse events are routed per VIEW, independently of the key-mode state —
matching herdr (handle_mouse never checks prefix/resize key modes):

- **Popup active** (P6g): mouse ignored (deferred, §5).
- **Picker / rename active**: mouse ignored (deferred, §5).
- **Copy mode** (copy_active):
  - Left Down in the content area -> selection ANCHOR at the mapped
    snapshot cell: abs_row = copy_top + (row-1) clamped to the snapshot,
    col = (col-2) clamped to the line length; anchor = cursor = the cell,
    linewise = false, sel_active = true. A Down replaces any existing
    selection (herdr's Selection::anchor take-and-replace).
  - Left Drag -> the cursor follows the mouse (the selection end; herdr's
    cursor-IS-the-end model). Edge autoscroll: a drag at the top/bottom
    content edge arms a direction; the 33ms loop tick then scrolls copy_top
    1 line/tick and re-projects the cursor to the edge row — herdr's
    tick_selection_autoscroll (30ms, 1 line/tick) on venule's existing tick.
  - Left Up -> finish: a just-click (anchor==cursor, never dragged) clears
    silently (herdr is_just_click); a real selection with
    `ui.copy_on_select` (default true) copies via the P6b clipboard path
    (pbcopy, OSC 52 fallback) and clears the selection; with the config off
    the selection is retained for y (venule's existing flow).
  - Wheel ScrollUp/Down -> scroll the copy view by
    `ui.mouse_scroll_lines` (default 3): copy_top clamped to [0, max_top].
    The selection is absolute-line-based, so it survives the view scroll
    (herdr's scroll_in_progress_selection projection is a no-op here).
- **Grid view (terminal mode)**:
  - Hit regions from the frame geometry: row 0 / row rows-1 = vertical
    border handles; col 0 / col cols-1 = horizontal border handles;
    everything else = content. (Corners count as vertical handles.)
  - Left Down on CONTENT, ctrl held -> `pane.link.activate` at the mapped
    cell (herdr's Ctrl+click; wire name verified live).
  - Left Down on CONTENT (no ctrl) -> **click-to-focus**: `pane.focus` on
    the selected pane + a status note. herdr focuses the pane under the
    cursor; venule renders ONE pane, so the clicked pane is always
    panes[sel] — the call restores the server focus to the displayed pane
    (the observable parity effect: focus follows the click).
  - Left Down on a BORDER -> starts a **resize drag** (grab cell + handle
    id) AND focuses the pane (herdr's pane-rect click focuses).
  - Left Drag during a resize drag -> `pane.resize` steps: vertical handle
    -> up/down by the drag's dy sign; horizontal handle -> left/right by
    the dx sign; one step per moved Drag event (each event = user motion;
    the server applies herdr's default 0.05 ratio step — the same path P6e's
    resize mode uses). The ResizeOutcome rect rides the status note (P6e
    pattern). Direction semantics are herdr's (layout.rs:300-325
    resize_focused: right/down = ratio grows, left/up = shrinks).
  - Wheel ScrollUp/Down on content -> **terminal-mode pane scroll**:
    `pane.get` for the current offset_from_bottom, target = offset ±
    mouse_scroll_lines clamped to [0, max_offset_from_bottom], `pane.scroll`
    — the server-side wheel semantics of §1.3 (scrollback scroll, 3/notch).
    The next 33ms re-render shows the scrolled viewport (visible reads
    respect it). A status note carries the offset for the proof.
  - Right/Middle Down, Moved -> ignored (deferred, §5).

### §3.4 Preservation

The server focus is moved ONLY by the explicit click-to-focus / wheel-focus
calls (every call carries an explicit pane_id — the P6a invariant). The
resize drag changes the selected pane's rect (the P6e precedent); the proof
drives it on a SCRATCH tab and closes the scratch, restoring the pre-run
focus by script when needed (P6g proof.py pattern).

## §4 What is implemented vs deferred

IMPLEMENTED (core):
1. Host mouse capture enable/teardown (crossterm/herdr sequences, config
   gate on ui.mouse_capture).
2. SGR/X10/rxvt mouse parsing with carry (crossterm-identical semantics).
3. Click-to-focus (grid view content click -> pane.focus + note).
4. Ctrl+click -> pane.link.activate.
5. Drag selection in copy mode (anchor/drag/finish, edge autoscroll on the
   existing tick, copy_on_select default-true copy with OSC 52 fallback).
6. Wheel scroll: copy view (copy mode) and pane scrollback (terminal mode,
   via pane.get+pane.scroll, 3 lines/notch default).
7. Border drag-resize (grid view border handles -> pane.resize steps, P6e
   path, rect note).
8. Config accessors: ui.mouse_capture (true), ui.copy_on_select (true),
   ui.mouse_scroll_lines (3) — herdr defaults, Lucas's config verified to
   not override any of them.

DEFERRED (documented, not silently dropped — §5).

## §5 Divergences and deferred interactions (explicit)

herdr's mouse.rs is broad; venule's views are single-pane full-screen
frames. The following are deferred (each an explicit decision, not an
oversight):

1. **Pane-grid hit testing**: herdr hit-tests a GRID of panes + sidebar +
   tab bar + workspaces + scrollbars. venule renders ONE pane per view, so
   there are no inter-pane dividers, no clickable sidebar rows, no tab bar.
   Click-to-focus therefore always targets the displayed pane.
2. **Sidebar / tab-bar / agent-row / workspace clicks**: deferred (no such
   hit regions in venule's views; the sidebar view is a text list whose row
   -> pane map is not exposed).
3. **Scrollbar drag + scrollbar rects**: venule renders no scrollbar; the
   wheel covers scrolling.
4. **Split-divider drag (LayoutSetSplitRatio)**: venule has no split
   divider to grab; border drag-resize (§3.3) uses the P6e pane.resize path
   instead — DISCRETE steps per drag event vs herdr's continuous ratio.
   Documented divergence; the resize evidence is the rect note.
5. **Word selection (double-click)**: herdr's request_word_selection
   operates on the pane surface; venule's copy model has no word gesture.
   Double-click currently behaves as two clicks (anchor/just-click).
6. **Terminal-mode selection on the live screen**: herdr starts a selection
   anchor even in terminal mode (drag-select over the LIVE pane). venule's
   grid frame() has no selection rendering; drag-select is implemented in
   COPY mode (where the P6b/P6d selection model lives). Terminal-mode
   clicks focus only.
7. **Right-click context menus / right-click passthrough**: no menus in
   venule; ignored.
8. **Middle-click**: herdr forwards it only to mouse_reporting panes;
   ignored.
9. **Moved events (1003)**: parsed and ignored — venule has no hover-link
   or mouse_reporting pane channel. (1003 is still enabled for capture
   parity; the parser handles Moved without noise.)
10. **Raw mouse forwarding to the pane PTY** (panes whose app reads the
    mouse, e.g. vim): herdr forwards Down/Up/Drag/wheel to the pane when
    the pane reports mouse. venule's NDJSON API has no pane-mouse channel;
    the wheel instead scrolls the scrollback (§1.3 server default). For a
    mouse-reading app inside a venule pane, wheel scrolls instead of
    reaching the app — documented divergence.
11. **Popup/picker/rename mouse**: ignored while those views are open.
12. **Selection autoscroll immediacy**: herdr jumps dist*3 (clamp 3..15)
    immediately at the edge; venule scrolls 1 line per tick while the drag
    holds at the edge (no immediate jump).
13. **Host-capture dynamic toggling**: herdr's server can turn host capture
    off when no pane wants it and the config disables it; venule keeps the
    config-gated capture on for the session.

## §6 Proof plan (evidence/mouse/)

One canonical harness run (24x80, proof config = the P6e/P6g
evidence/pane-layout/proof-config.toml), staged mouse bytes via the
harness --at key mechanism (raw escape sequences, the $'\x1b...' pattern of
the P6b/P6e runs):

0. Pre-inventory (python, NDJSON): 8 panes, focus w9:p1Q, w9:p1Q rect +
   scroll offset, server pid+elapsed (never-restarted check). Script: move
   focus to w6:p1 so the click-to-focus has an observable effect.
1. Click-to-focus: stage SGR left-down+up on the content; frame note
   "focus w9:p1Q" + post-run focus back on w9:p1Q.
2. Ctrl+click: stage cb=16 down/up; pane.link.activate (handled:false off
   a link) — parse+dispatch proof, no crash.
3. Wheel scroll (terminal mode): stage ScrollUp/ScrollDown; notes carry
   offset 0->3->0; frame content shifts (visible reads respect the
   viewport).
4. Copy mode: prefix+[ ; stage down/drag/up drag-select (frames show the
   selection range + reverse video; copy_on_select copies on release —
   note) ; stage wheel (view scrolls).
5. Scratch resize: prefix+c (scratch tab), prefix+9 select, prefix+| split,
   stage a left-border drag right + a drag left (pane.resize steps, rect
   notes), prefix+shift+x close the scratch tab.
6. prefix+d detach (exit 0). Frames replayed via harness/render_capture;
   post-inventory: identical pane set, focus w9:p1Q, rect/offset restored
   or documented, zero leaked processes, server pid+elapsed unchanged.

Unit tests: client/mouse.blood parser tests (SGR/X10/rxvt forms, parse_cb
truth table, carry/split, passthrough identity), client/api.blood live
scroll tests (scratch pane), client/config.blood accessor tests.

## §7 Risks

- R1: a terminal that ignores 1006 and honors only 1000/1002 sends X10/rxvt
  forms — handled by the parser (§3.2), untestable here beyond unit fixtures.
- R2: pane.resize on a pane with no split in the drag direction is a
  no-op (herdr's nearest_resize_split .or_else — P6e documented the same);
  the proof drives a side-by-side scratch pair so horizontal steps land.
- R3: the 33ms loop re-renders every tick, so drag updates appear within
  one tick — no extra repaint plumbing needed (herdr needs its repaint
  interval machinery because it composites on demand).

## §8 Implementation record (what shipped)

Files changed (all on top of main @ 22ca0bf, no history rewrite):

- **client/mouse.blood** (NEW) — the SGR/X10/rxvt mouse-sequence parser
  (§3.2): `MouseEvent` (crossterm kind/button/mods), `cb_kind` (the
  parse_cb truth table), `parse_stream(chunk, carry) -> (events, rest,
  carry)` keeping decode_keys untouched + the partial-carry reassembly.
  7 unit tests (the parse_cb table, all three encodings, carry/split,
  passthrough identity, malformed/unsupported passthrough, interleaving).
- **client/main.blood** — (a) the host mouse DECSET enable (crossterm set,
  gated by `ui.mouse_capture`) after the alt-screen write + the teardown
  defer (herdr clear set) on every exit path; (b) the loop's
  `parse_stream` wiring (mouse events route before the chunk's keys);
  (c) the per-view mouse router (§3.3): copy-mode drag-select + edge
  autoscroll on the 33ms tick + copy-view wheel, grid click-to-focus /
  ctrl+click link-activate / border drag-resize / pane-scrollback wheel;
  (d) the P6h mouse state declarations.
- **client/api.blood** — `pane_focus` priv→pub (click-to-focus); new
  `ScrollInfo` + `pane_get_scroll` (pane.get scroll) + `pane_scroll`
  (pane.scroll, absolute offset) + `pane_link_activate`
  (pane.link.activate); the `call()` transport fix (§8.1); a live scroll
  lifecycle test.
- **client/config.blood** — `ui_mouse_capture` / `ui_copy_on_select` /
  `ui_mouse_scroll_lines` accessors (herdr defaults true/true/3; Lucas's
  config overrides none — verified); a fixture test.
- **client/render.blood** — `CopyFrameInput.note` + the copy_frame status
  note segment (§8.2); the 8 existing copy_frame test literals updated
  with `note: ""` (byte-identical status — they pass unchanged).

### §8.1 api.blood call() transport fix (enabling, behavior-preserving)

The P2 `call()` did a SINGLE `recv_upto(fd, bytes, 262144)`. Blood's
`read_from_fd_upto` reads ONCE (one syscall), so a response larger than
the kernel buffer at first read truncated → incomplete JSON → parse
failure. The copy-mode 1000-line recent read of a dense pane (100-260KB
ANSI) hit this: every large pane showed `[COPY] r1/0`. CONFIRMED
PRE-EXISTING (the stashed baseline reproduces r1/0 on w9:p1Q; small panes
worked). Fixed by looping `recv_upto` until it returns 0 (the server
closes after each response — the P2 contract), the accumulate-until-
drained pattern `client.endpoint.drain` already uses, 4MB guard. Small
responses are behaviorally identical. After: w9:p1Q copy mode yields
`[COPY] r1000/1000`. This is the only foundational change; it adds reads,
never changes a parsed result.

### §8.2 CopyFrameInput.note (enabling, behavior-preserving)

Copy-mode notes were never rendered (CopyFrameInput carried no note), so
the P6b/P6d in-copy-mode notes and the P6h copy_on_select/wheel notes were
invisible. Added `note: str`; copy_frame appends ` · <note>` after
`[COPY] r…/…` when non-empty (empty = byte-identical status — the pre-P6h
behavior). main.blood passes the live transient note. This makes the copy
evidence ("copied 276 chars") visible and fixes the pre-existing gap.

### §8.3 Final status

- IMPLEMENTED (§4): host capture enable/teardown; SGR/X10/rxvt parsing +
  carry; click-to-focus; ctrl+click link-activate; copy-mode drag-select
  (anchor/drag/finish + edge autoscroll + copy_on_select); wheel scroll
  (copy view + pane scrollback via pane.get/pane.scroll); border
  drag-resize (pane.resize steps); the three [ui] config accessors.
- DEFERRED (§5, documented not dropped): pane-grid hit testing, sidebar /
  tab-bar / agent-row clicks, scrollbar drag, continuous split-ratio drag
  (venule uses discrete pane.resize), word selection (double-click),
  terminal-mode selection on the live screen, right/middle click,
  Moved-event hover, raw mouse forwarding to mouse_reporting pane PTYs,
  popup/picker/rename mouse, autoscroll immediacy, dynamic host-capture
  toggling.
- Proof: evidence/mouse/ — PASS (proof.py exit 0), 34 frames, nine
  evidence checks green, preservation clean, server never restarted.
  `blood test` 83/83 (warm), check ok, lint exit 0, build ok.
