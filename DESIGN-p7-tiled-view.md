# DESIGN — P7: TILED MULTI-PANE DESKTOP VIEW (the view-model rewrite)

Status: designed on top of main @ 31d519e (P6h + P7a/P7b). Grounding read
from the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) —
read-only — and LIVE-probed against the running server (pid 1672, never
restarted). Mission (AUDIT UG1, size L): herdr's defining surface is the
**tiled desktop** — every pane of the active workspace rendered SIMULTANEOUSLY
under a tab bar, with pane chrome and a mode bar. venule rendered ONE pane at
a time (the P2 single-pane `frame()`); this phase rewrites the view model to
herdr's tiled desktop and wires the P6h-deferred layout clicks against the
real pane grid.

## 1. The architectural fact (herdr grounding)

herdr's TUI is the **client shell**: the SERVER does all VT emulation and
computes the workspace layout, then pushes a **tiled, styled surface of the
whole active tab** plus the chrome data; the client blits it and owns mouse +
chrome (`AUDIT-drop-in.md` §1; `ClientShellSnapshot` wire.rs:916-952,
composition `client/shell/composition.rs:34-37,311-352`, layout
`client/shell/state.rs:57-62,1221-1237`).

Concretely (herdr-src rev 2ecf19a9):

- **The server renders the tiled surface.** `ui::compute_tab_surface_for`
  (`ui/tab_surface.rs:52`) lays the focused tab's panes out; `render_panes` /
  `render_pane_borders` (`ui/panes.rs:484-706`) draw each pane's content at
  its `inner_rect` plus the border cells, the split-divider cells and the
  scrollbar lane; a ZOOMED pane fills the whole tab (`ui/panes.rs:324-387`).
  The result is one `FrameData` — a `width*height` row-major array of
  `CellData { symbol, fg, bg, modifier, skip, hyperlink }` (wire.rs:697-777)
  — carried in `ServerMessage::PaneSurface` (`PaneSurfaceFrame`,
  wire.rs:1268-1281) together with `panes: Vec<PaneSurfacePane>` (per-pane
  `rect`/`inner_rect`/`focused`/scroll metrics, wire.rs:1090-1111) and
  `splits: Vec<PaneSurfaceSplit>` (the draggable BSP handles, wire.rs:\
  1124-1132).
- **The client composes three rows.** `composition.rs:344-352`: render the
  mode bar into the buffer, `blit_pane_surface(&mut frame, &surface.frame,
  layout.pane_surface)`, then `restore_mode_bar` over the area's bottom row.
  The tab bar (`shell/tabs.rs render_tab_bar`) and the sidebar
  (`shell/sidebar.rs render_sidebar`) are rendered client-side from the
  snapshot's `tabs` / `workspaces` / `agents` arrays.
- **surface_size = the pane-surface area.** `ClientShellState::surface_size`
  (`state.rs:1231-1237`) returns `layout(cols, rows).pane_surface` — the grid
  MINUS the tab bar (and the sidebar column when open). The mode bar renders
  INSIDE that area (its bottom row), so only the tab bar is subtracted at
  hello time.
- **Tab-bar labels.** `tabs.rs:374-380 tab_label`: the tab's label, with a
  `" Z"` suffix when the tab is zoomed; the focused tab is highlighted.
- **Mode bar.** `shell/render.rs:31-100 render_mode_bar`: a ` PREFIX `/
  ` NAVIGATE `/` RESIZE `/` COPY ` segment plus hints; herdr omits it in a
  plain terminal mode with no endpoint error.
- **Mouse hit order.** `shell/mouse.rs:2195-2280`: scrollbar → split handle →
  pane rect. A pane-rect click (borders included) pushes `PaneFocus` for that
  pane; a split grab starts `ClientChromeDrag::PaneSplit` and sends
  `layout.set_split_ratio` (`mouse.rs:1182-1190`) with the ratio from
  `pane_split_ratio` (`mouse.rs:441-451`: `(pointer + grab_offset - origin) /
  length`, clamped 0.1..0.9).
- **UG18 resize reflow.** `ClientShellResize` (tag 12, wire.rs:571-583) →
  `ServerEvent::ClientShellResize` → `headless.rs:2240-2260`:
  `client.terminal_size = surface`, `request_repaint`,
  `resize_shell_tab_if_controller` — the pane PTYs reflow to the new surface.
  Before P7 a venule resize only re-rendered locally; the pane PTYs kept
  stale dimensions.

**LIVE ground truth** (`client/surface_probe.blood`,
`evidence/tiled-view/probe-surface.txt`): the server PASSIVELY pushes the
tiled surface to a fresh endpoint connection that hello-declares a surface —
no content change needed. The pushed surface carries the full pane chrome
(titled borders, scrollbar lane `▕`, gaps). With the Personal tab un-zoomed
the surface is a 2×2 grid of four `PaneSurfacePane` rects; with it zoomed, a
single full-bleed pane. The snapshot's `tabs`/`workspaces` arrays carry
label/focused/zoomed for the tab bar.

## 2. venule design

### 2.1 endpoint.blood — keep the surface, read the chrome data

The P6g decoder walked the `PaneSurfaceFrame` main frame and DISCARDED it
("venule renders panes from pane.read, not from the surface"). P7 KEEPS it:

- `Session.surface: SurfaceState { has, boot_id, projection_revision,
  surface_revision, width, height, cells: Vec<PopupCell>, panes:
  Vec<SurfacePane>, splits: Vec<SurfaceSplit> }`. `CellData` maps onto the
  existing `PopupCell` field-for-field (identical fg/bg/modifier packing —
  DESIGN-p6g §1.4), so the surface cells reuse that type.
- `decode_pane_surface` decodes the main frame (cells), every `PaneSurfacePane`
  (rect/inner_rect/scroll/focused/mouse_reporting) and every
  `PaneSurfaceSplit` (direction/pos/area/hit_rect/path) into the session.
- `parse_snapshot` additionally reads the snapshot's `workspaces` and `tabs`
  arrays into `Snapshot.workspaces` / `Snapshot.tabs` (the tab bar's data).
- `resize_frame` / `send_resize` encode `ClientShellResize` (tag 12) for UG18.

### 2.2 desktop.blood — the tiled view model (new module)

`client/desktop.blood` renders the rows x cols desktop frame (the P2
invariant: every row exactly `cols` codepoints wide, escapes invisible):

- **row 0 — tab bar**: the focused workspace's tabs as ` label ` segments,
  the focused tab reverse-videoed, a zoomed tab carrying `" Z"` (herdr
  `tab_label`). Truncated to the width (divergence §3.1).
- **rows 1..=rows-1 — the pane surface**: the server's `surface.cells`
  blitted 1:1. Each `CellData` → `client.ansi.CellStyle` (field-for-field)
  and emitted through the P6f `emit_styled_row` path, so colors compose
  exactly like every other venule view. `skip` cells render their symbol
  (skip is a diff hint, not a visibility flag).
- **row rows-1 — the mode bar** OVERWRITES the surface's bottom row (herdr
  parity: the mode bar renders inside the pane-surface area and is restored
  after the blit). `[MODE] hint` when a mode is active, else the hint.
- The hello declares `surface_size = (cols, rows-1)` — the grid minus the
  tab bar row — so the server renders exactly the area venule blits.
- Degraded: `surface.has == false` renders placeholder rows; `main.blood`
  falls back to the pre-P7 single-pane `frame()` when the endpoint never
  connected at all.

Hit-testing helpers (the P6h-deferred layout clicks): `tab_hit_at`,
`pane_hit_at` (pane rect, borders included), `split_hit_at` (split hit_rect),
and `split_ratio_permille` (herdr's clamp, integer per-mille math — the wire
ratio is serialized `"0.NNN"` by `client.api`).

### 2.3 main.blood — integration

- `render_once` routes the grid view to the tiled desktop (the single-pane
  `frame()` stays as the endpoint-degraded fallback).
- **Selection follows the SERVER focus**: every tick, when the snapshot's
  `focused_pane_id` changes, `sel` is set to that pane (the initial push, a
  click-to-focus, a focus-direction op, or another client's focus move). The
  tiled surface highlights the server focus, so `sel == server focus` keeps
  the highlight, the mode-bar status and the input target consistent.
- `initial_selection` with no CLI arg now picks the SERVER-FOCUSED pane (herdr
  parity — the tiled view renders the focused workspace/tab); the P2 "first
  pane in server order" choice predates the desktop view.
- **UG18**: SIGWINCH re-declares the surface via `send_resize` (the pane PTYs
  reflow, not just a local re-render).
- **The P6h-deferred layout clicks are wired** (DESIGN-p6h §5.1-§5.2):
  pane-grid hit-testing click-to-focus (the clicked pane's rect →
  `pane.focus`), tab-bar clicks → `tab.focus`, split-divider drag →
  `layout.set_split_ratio`, ctrl+click → `pane.link.activate` in the clicked
  pane's inner rect, and the wheel scrolls the pane UNDER THE CURSOR.
- **UG2 tab-scoped navigation**: cycle (prefix+tab / shift+tab) cycles within
  the FOCUSED TAB and moves the server focus (herdr `cycle_pane_*`,
  actions.rs:1058-1082); switch_tab digits (prefix+1..9) select TABS of the
  focused workspace (herdr `actions.rs:975-991`). The flat-list cycle across
  tabs/workspaces (P2/P3) is replaced.
- `api.blood` gains `tab_focus` and `layout_set_split_ratio`.

### 2.4 Preserved (composition, not regression)

Input forwarding (P6a — every call carries an explicit pane_id; the server
focus is moved only by focus ops, never by attach), copy mode (P6b), dispatch
(P6c), search (P6d), pane-layout ops (P6e), color (P6f), command bindings
(P6g), the mouse core (P6h parsing/capture), and the P3a agent sidebar
(machine groups, product icons, status labels via `pane.report_metadata`) —
the sidebar remains a full-view toggle (prefix+b) beside the tiled view.

## 3. Divergences from herdr (documented, deliberate)

1. **Tab-bar truncation, not scroll buttons.** herdr scrolls the tab strip
   when it overflows (`tabs.rs max_tab_scroll`); venule truncates to the
   width. Lucas runs 1 tab/workspace, so the strip never overflows in
   practice.
2. **The mode bar is always drawn.** herdr hides it in a plain terminal mode
   with no endpoint error; venule keeps the row so its status notes (config
   load, transient feedback) have a home. Cost: the surface's bottom row is
   covered — exactly what herdr's own prefix/resize modes do.
3. **Basic-SGR chrome, not the theme palette.** The tab-bar focus highlight
   and mode segment use reverse video; herdr uses its 18-theme palette. The
   theme system is P9/UG6.
4. **One codepoint = one column.** The P2 width approximation; CJK/emoji
   display width is P6i. The server's layout already accounts for display
   width, so a wide glyph misaligns venule's blit until then (same as every
   other venule view).
5. **Full redraw, not incremental patches.** venule re-blits the whole
   surface each 33ms tick; herdr consumes `PaneSurfacePatch` (tag 19) for
   incremental updates. At 30Hz on a local socket the full redraw is fine;
   the patch lane is left unconsumed.
6. **No persistent sidebar column.** herdr keeps the sidebar as a left column
   beside the surface; venule's sidebar is a full-view toggle (prefix+b).
   Toggling does not re-declare the surface (the surface keeps rendering at
   the same size, hidden behind the sidebar view).
7. **The CLI pane arg is subordinate to the server focus.** The tiled view
   renders the server's focused workspace/tab; a CLI arg selecting a pane in
   another workspace is not shown (the selection syncs to the server focus).
8. **Split-divider drag replaces border drag-resize.** P6h's single-pane
   border drag (discrete `pane.resize` steps) is superseded by herdr's real
   split-divider drag (continuous `layout.set_split_ratio`).
9. **The proof orchestrator is bash, not Blood.** `std.sys.command(str)` is
   single-token (no argument splitting, no shell — verified empirically), so
   a pure-Blood orchestrator cannot invoke the harness binaries / herdr CLI /
   ps with arguments without a new C shim. The PTY proof itself runs under
   the BLOOD harness (`harness/pty_harness`, `harness/render_capture`);
   `evidence/tiled-view/proof.sh` is bash orchestration glue (inventory,
   preservation, frame checks, log) — no Python (Lucas's directive).

## 4. Proof (evidence/tiled-view/)

`bash evidence/tiled-view/proof.sh` — one canonical run under the Blood PTY
harness at 100x30 (the client declares a 100x29 surface), staged: resize
(UG18), prefix+b (sidebar), prefix+b (tiled), prefix+[ (copy), q, a
click-to-focus on the pane opposite the pre-run focus + a restore click,
prefix+d (quit). Frames replayed via `harness/render_capture --colors=1`.

- **Headline**: a tiled frame showing ALL panes of the active workspace at
  once — the 2×2 grid of w9:t1 (four titled pane borders, the focused " Personal "
  tab bar, the mode bar). Contrast: the pre-P7 view showed ONE pane.
- Tab bar + pane chrome (borders/gaps/scrollbar lane/zoom) render.
- The P3a sidebar survives beside it: machine groups, Huginn raven (U+EDEA)
  + terminal glyphs, status labels (working/idle/unknown).
- Click-to-focus (the P6h-deferred layout click) moves the server focus and
  notes it ("focus w9:pXX (click)").
- Copy mode (P6b) composes.
- **Preservation**: pane.list 8=8, identical pane_id sets, focus preserved
  (w9:p47 — the live baseline has drifted from the audit's w9:p1Q; the proof
  preserves whatever the current focus is), server pid 1672 unchanged
  (never restarted), zero scratch leaks.

**Zoom-awareness (2026-12-28 drift incident).** The post-merge smoke of the
headline check failed with ONE pane rendered — a server-state drift, not a
client regression: the live tab w9:t1 had drifted to `zoomed=true` (the tab
bar showed the " Z" suffix), and herdr renders a zoomed tab as the focused
pane ALONE over the whole surface (§1: "with it zoomed, a single full-bleed
pane" — `ui/panes.rs compute_pane_infos_for_tab`, `ui/tab_surface.rs:66-74`
drop the splits). The client faithfully blitted the server's one-pane
surface. proof.sh is now zoom-aware: section 1b reads `"zoomed"` from
`herdr pane layout`, unzooms the focused pane when set (`herdr pane zoom
<pane> --off`, confirmed via the response), and restores the pre-run zoom
(`--on`) before the post-run inventory; the zoom state is itself a
preservation check (before == after). Verified both ways against the live
server: unzoomed pre-run → PASS (36 tiled frames); zoomed pre-run →
unzoom → PASS (37 tiled frames) → zoom restored (true → true), focus
w9:p43 held, 8=8 panes, pid 1716.

A bounds bug was found and fixed by the proof: `split_hit_at` looped over
`surface.panes.len()` while indexing `surface.splits[i]` — the live 4-pane /
3-split shape trapped at i=3. Fixed to loop over `splits.len()`; the hit-test
unit test now carries a 2-pane / 1-split surface as a regression guard.

## 5. Deferred gaps (documented, not implemented)

- `PaneSurfacePatch` incremental rendering (§3.5).
- Tab-bar scroll buttons for many tabs (§3.1).
- Theme palette for the chrome (§3.3 — P9/UG6).
- CJK/emoji display width (§3.4 — P6i).
- Scrollbar drag + scrollbar rects (still deferred from P6h §5.3; the wheel
  covers scrolling).
- Workspace operations / Navigate mode (P8/UG3) — the tiled view is
  workspace-scoped to the server focus; no new/rename/close workspace yet.
- The `agents`-only sidebar rows / sort / collapsed groups (UG13/UG17 — the
  all-panes sidebar model is intentional).