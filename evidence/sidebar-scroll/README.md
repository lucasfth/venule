# S4 — sidebar scrolling parity (independent scroll state + wheel + scrollbar)

Scope: `evidence/sidebar-scroll/`. Finishes the PARTIAL S4 from commit `b563b09`
(clipped the overflow window but derived the offset from the selected row).

Parity target: herdr 0.9.5 + Lucas's `client.patch`. `client.patch` changes
workspace-row RENDERING (title-row alignment, group-toggle rect, endpoint label
— `client.patch:292-367`) and only plumbs `agent_scroll` through the render
signatures (`client.patch:48,68,223,320`); it does NOT change scroll behavior.
So the scroll baseline is herdr source: `.refs/herdr-src/src/client/shell/
sidebar.rs:268-362`, `scroll.rs`, `mouse.rs:1914-1930`, `state.rs:885,1202-1218`,
`src/ui/scrollbar.rs:37-69`.

## What herdr does (the model ported here)

- **Independent scroll state.** `workspace_scroll: usize` (state.rs:885) is the
  list's top visible row — NOT derived from the selection. The render clamps it
  to the largest fitting start every frame (sidebar.rs:295-303 re-derives
  `*state.workspace_scroll` from `list_scroll_metrics`).
- **Scrollbar on overflow.** `show_scrollbar = max_offset_from_bottom > 0 &&
  body.width > 1` (sidebar.rs:298); the track takes the body's rightmost column
  and the content shrinks by one (`content_width`, sidebar.rs:299, 357-362).
  Track glyph `▕` in `surface_dim`, thumb `▕` in `overlay0` (scroll.rs:81-104);
  thumb geometry = `scrollbar_thumb` (src/ui/scrollbar.rs:37-69):
  `thumb_len = round(viewport*track/total)` clamped `[1,track]`,
  `thumb_top = round(scroll*(track-thumb_len)/max_offset)`.
- **Wheel = one row per notch.** ScrollUp over the list body ->
  `saturating_sub(1)`; ScrollDown -> `+1` clamped to `workspace_max_scroll`
  (mouse.rs:1914-1930). The pane wheel's `mouse_scroll_lines` scaling does NOT
  apply to the list.
- **Reveal on selection move.** `reveal_workspace` (state.rs:1202-1218): a
  hidden target scrolls to the TOP row (`target.min(max_scroll)`); a target not
  in the list does NOTHING (`position() -> None`). The render-side focused
  reveal uses minimal advance (`list_scroll_start_to_reveal`, scroll.rs:56-77).
- **Keybindings: NONE.** `KeybindAction` (src/input/keybindings.rs:20-77) has
  no scroll variant. Scroll input is wheel + scrollbar drag + reveal-on-move.
  venule matches: no dedicated scroll key is added.

## Changes (file:line)

`client/sidebar.blood`:
- `sidebar_max_offset` (:235) — flat-list max offset (total - viewport).
- `sidebar_walk` (:249) — one walk over the groups -> `(total_lines,
  sel_line, found)`; mirrors the frame assembly (machine header on change, one
  line per non-empty space row, each agent row). `found=false` when no row
  matches `sel` (herdr's `position() -> None`).
- `sidebar_wheel_scroll` (:275) — ±1 per notch, clamped (mouse.rs:1914-1930).
- `sidebar_scroll_for` (:293) — clamp + reveal: above-window -> top-row jump,
  below-window -> minimal advance (scroll.rs:56-77); inside -> untouched.
- `scrollbar_thumb_pos` (:311) — herdr `scrollbar_thumb` geometry, integer
  round-half-up (== herdr f32 `.round()` for these non-negative values).
- `space_row_has_value` (:538) + `configured_space_rows` (:546) — shared
  predicate so the walk and the frame never drift on line count.
- `sidebar_frame` (:595) — new trailing `scroll: u64` param (independent
  state, NOT sel-derived); clamps to max offset, clips the window
  (`list_window`), and on overflow reserves the rightmost content column for
  the scrollbar (track `▕` surface_dim / thumb `▕` overlay0, panel bg kept —
  herdr's cell is bg-Reset, a documented capture-level divergence).

`client/main.blood`:
- `sidebar_scroll` / `sidebar_sel_prev` state (:570-571).
- wheel routing (:947) — over the sidebar column (full frame in sidebar_mode,
  left column in the tiled view) -> `sidebar_wheel_scroll`, before the grid's
  pane-scroll fallback. `sidebar_column_width` (:3805) computes the column.
- per-tick maintenance (:3613) — clamp the offset every frame; EDGE-triggered
  reveal on `sel` changes only (a wheel scroll away from the selection
  persists); not-found selection leaves the offset untouched.
- `sidebar_display_groups` (:3785) — the groups AS RENDERED (attach tokens +
  remote catalog sections), shared by the wheel clamp, the per-tick maintenance
  and `render_once` so the line count matches the drawn list.
- `render_once` (:3820+) — takes `sidebar_scroll`, passes it to both
  `sidebar_frame` call sites.

## PTY proof (`proof.sh`, live herdr server, read-only)

Forced overflow: the live server carries 2 agent panes + a 7-entry remote
catalog, so the sidebar list is ~18 lines; a 14-row PTY gives a 12-row body ->
overflow (max offset 6) + a live scrollbar. The sidebar renders as the tiled
view's LEFT column (default mode — `--sidebar` collapses the column when the
server is tiled). Wheel = SGR mouse over that column (col 5 < width 26); an
early ESC closes the server-pushed Omni popup (which gates the mouse loop).

Frames (`frames/`, `render_capture --colors=1`), sidebar column + thumb tracked
by the `▕` fg color (thumb=overlay0 `108;112;134`, track=surface_dim
`30;30;46`):

- `frame-01..03` — offset 0, pre-sync all-panes model (thumb_len 6).
- `frame-04..08` — offset 0, agent-panel model: machine header + "agents" +
  2 agent rows + neo/mini/vps1/freyr visible; thumb at the TOP (rows 0-7).
  The selection `[1/9] w6:p1` is a SHELL pane absent from the agent panel,
  so no row carries the marker and `sidebar_walk` reports found=false — the
  wheel is therefore fully decoupled from the selection (no reveal tug).
- `frame-09` — wheel-down #1: offset 1 ("agents" at top), thumb shifted +1.
- `frame-11..13` — wheel-down #2/#3/#4: offset 2 -> 3 -> 4. `frame-13`
  (**offset 4**): window shows neo/mini/vps1/freyr/**mimer/gimle** — the tail
  revealed (mimer+gimle were hidden at offset 0); thumb at rows 3-10. The
  head (machine header + agents + agent rows) scrolled out; the status line
  stays `[1/9] w6:p1`. This is the independent-state property.
- `frame-14..15` — wheel-up #1/#2: offset 4 -> 3 -> 2, thumb rising.

Thumb geometry cross-check (content_rows=12, max_offset=6 -> total=18,
thumb_len=round(12*12/18)=8, max_thumb_top=4): offset 0 -> thumb_top 0
(frames 04-08), offset 1 -> 1 (frame 09), offset 4 -> round(4*4/6)=3 (frame
13). Matches the rendered `▕` colors exactly. The selection-marker / reveal
path (selection INSIDE the list) is covered by the unit tests below; this
run's selection is off-list, which demonstrates the stronger property — the
wheel moves the offset with zero selection coupling.

**List scrolled, not truncated:** the window advances and reveals the tail
(mimer/gimle) instead of pinning the head and replacing the tail with a count
(the pre-`b563b09` `… +N more` behavior).

**Preservation held** (`layout-before.json` vs `layout-after.json`):
`focused_pane_id":"w6:p1"`, `zoomed":false` identical before/after. The
client is a viewer — the wheel handler and the reveal only write the local
`sidebar_scroll`; they issue no pane.focus / pane.close / zoom call. (An
earlier run's before/after differed only because the live server closed 3
transient sub-agent panes mid-run — server-side lifecycle, not the client.
pid drifts; `panes-before/after.json` recorded.)

## Tests

`client/sidebar.blood` +6 regression tests (suite 206 -> 212, all green; one
flaky live-API scratch test rerun once per the shared rules):
- `sidebar_walk counts the rendered lines and locates the selection`
- `sidebar scroll offset advances independently of the selection` (the
  b563b09 sel-derived offset would render from line 0; scroll=3 renders from
  line 3; sel does not move the window; over-max clamps)
- `wheel steps the sidebar offset one row per notch and clamps`
- `reveal moves the offset only when the selection leaves the window`
- `scrollbar renders on overflow and stays hidden without it` (+ thumb tracks
  the offset)
- `scrollbar_thumb_pos matches the herdr scrollbar_thumb geometry`

## Honest residuals

1. **Scrollbar drag not implemented.** herdr mouse.rs:1976-2000 grabs the thumb
   / clicks the track to jump. Only wheel + reveal are wired here.
2. **Reveal-path choice.** herdr has two reveal paths (keyboard-nav
   `reveal_workspace` top-row jump; focus-change `list_scroll_start_to_reveal`
   minimal advance). venule's `sel` follows SERVER focus (P7), so the minimal
   (focus-driven) semantics are used; the top-row jump for an above-window
   target is shared by both herdr paths. Not-found -> no change (herdr parity).
3. **Single offset for a conflated list.** venule's sidebar is one flat list
   (agents + workspace groups + remote catalog sections); herdr has separate
   `workspace_scroll` and `agent_scroll`. One independent offset is the correct
   adaptation to venule's single list, not a 1:1 map of herdr's two states.
4. **Full-frame `--sidebar` wheel path unproven live.** With a tiled server
   `--sidebar` collapses the column (`render_once` sw=0), so the live proof
   exercises the tiled LEFT-column path. The full-frame path (sidebar_mode &&
   !ep_tiled -> `sidebar_column_width` = cols) is wired and unit-covered but
   not live-proven (needs a non-tiled endpoint).
5. **Row gating simplified.** In the tiled view the wheel is gated by COLUMN
   only (`me.col < sidebar_width`), not by herdr's `workspace_body` rect
   (which excludes the header/footer rows). In sidebar_mode the whole frame is
   the list, so any row scrolls.