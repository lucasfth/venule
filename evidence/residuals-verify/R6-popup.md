# R6 (audit R7 + O3 follow-up) — popup scope/geometry: FIXED

**Verdict: FIXED.** The audit's R7 divergence ("venule invokes the real
command and renders the popup, but full-view rather than floating") is
resolved for ALL THREE popup classes, verified against the live herdr
0.9.5 server (herdr-patched pid 54807) at 100x30.

## What was broken (audit R7, source-grounded)

- The P6g omni popup rendered FULL-VIEW (`client/render.blood popup_frame`
  at rows x cols, replacing the desktop — main.blood "P6g: while an omni
  popup is open its surface replaces the grid/sidebar").
- herdr FLOATS every popup over the composed desktop:
  - server popup (surface.popup): composition.rs:561-593 — resolve outer
    rect via popup_size.rs:49-86 `resolve_popup_geometry` against
    `layout.pane_surface`, clear it, accent-bordered Block (Borders::ALL,
    accent border_style, title, panel_bg), blit the popup frame at
    `geometry.inner` (blit_pane_surface shell.rs:246-279 clips to the area).
  - utility overlays: overlays.rs:264-279 `popup()/popup_with_width_cap` —
    fixed target size clamped to (area.width - width_cap, area.height - 2),
    centered in the FULL buffer; help = popup(area, 76, 22) (1125),
    settings = popup(area, 76, 22-or-integrations-height)
    (settings_overlay.rs:42-50), confirm = popup(area, 64, 6) red border
    (1258-1300).
- O3 (f9b4470) had composed help/settings/confirm over the desktop but with
  near-full-screen panel sizes (rows-4 x cols-8; confirm 58x3) — NOT herdr's
  fixed popup geometry — and left the omni popup full-view.

## The fix (this branch)

- `client/overlays.blood`:
  - `compose_popup_in` — compose_popup generalized to a sub-region (herdr
    centers the server popup inside pane_surface, utility overlays inside
    the full buffer); `compose_popup` delegates (full-screen region).
  - `resolve_popup_geometry` + `resolve_popup_size_hint` — faithful ports of
    popup_size.rs:12-18/49-86 (default half-area, floors 6x4, caps at area,
    centered; inner = outer inset 1 with the terminal_cols quirk
    inner_w = outer_w - 3 when outer_w - 2 > 4; Percent hints resolve
    against the area).
  - `popup_panel` — the composition.rs:577-593 panel: accent border + title
    on panel_bg, popup frame blitted inside (clipped), panel bg beyond.
  - `popup_panel_size` — herdr's popup()/popup_with_width_cap clamp (fixed
    target vs area.width - cap / area.height - 2; tiny-screen fallback to
    the full panel size, documented).
  - `confirm_frame` restructured to herdr's 6-row geometry (red border,
    " confirm close" red-bold title, message detail, blank row, the hint
    split on "·" into confirm-on-red / cancel-on-surface0 bold buttons —
    herdr's button styles, overlays.rs:281-287/1258-1300). venule keeps its
    y/n/esc interaction (superset of herdr's enter/esc, overlay_input.rs:
    885-895). Compressed gracefully below 6 rows.
- `client/endpoint.blood`: PopupState now RETAINS the server's size hints
  (hint_width/height + kind: 0 None / 1 Cells / 2 Percent —
  ClientShellPopupSize wire.rs:1283-1286; the old decode dropped Percent).
  The frame-priority width/height flatten is unchanged (blit size).
- `client/main.blood`:
  - omni popup branch: desktop base + `resolve_popup_geometry(hints resolved
    against the pane-surface area (sidebar_width, 1, cols - sidebar_width,
    rows - 1) — herdr layout.pane_surface config.rs:393-437)` +
    `popup_panel` + `compose_popup_in`. Degenerate area -> desktop only
    (herdr: geometry None -> popup not rendered).
  - confirm/help/settings callers: `popup_panel_size(64, 6, ...)`,
    `popup_panel_size(76, 22, ...)`, `popup_panel_size(76, settings_height,
    ...)` with herdr's integrations-section growth formula
    (settings_overlay.rs:42-50; the integration-messages term drops —
    venule carries none).

## Live evidence (evidence/residuals-verify/)

`r6-popup-proof.sh` — PTY harness at 100x30 against the live server:
prefix+? (help), prefix+g (omni command via the live [[keys.command]]
binding), prefix+D (confirm-close, cancelled with n). Focus preserved
(w9:p12Y before == after), panes preserved.

Measured from the captured frames (frames-r6/, manifest.txt):

| popup | measured (1-based) | herdr formula | match |
|-------|--------------------|---------------|-------|
| help | rows 5-26, cols 13-88 = 76x22 at (12,4) | popup(area,76,22): x=(100-76)/2=12, y=(30-22)/2=4 | EXACT |
| confirm | rows 13-18, cols 19-82 = 64x6 at (18,12) | popup(area,64,6): x=(100-64)/2=18, y=(30-6)/2=12 | EXACT |
| omni popup | rows 3-28, cols 31-96 = 66x26 at (30,2) | resolve_popup_geometry vs pane_surface (26,1,74,29): x=26+(74-66)/2=30, y=1+(29-26)/2=2 | EXACT |

(Sidebar width 26 = Lucas's config `sidebar_min_width = 26` clamping the
default; the omni popup's 66x26 comes from the server's size hints resolved
against the 74x29 pane-surface area.)

- frame-08-88x29.txt: help popup — "┌─ venule · help" top border at row 5,
  keybind entries, "└─ [1/63] / filter..." bottom at row 26; desktop content
  visible in the left margin (cols 1-12).
- frame-21-82x30.txt: confirm popup — red border, "confirm close" title,
  message, buttons; raw session log shows the exact CUP placement
  `\x1b[13;19H` (= 0-based (12,18)) and the red/bold styling
  (243;139;168 = catppuccin red).
- frames-r6/frame-14..17: omni popup — "┌─ Herdr Omni ─...─┐" at row 3
  col 31, the omni picker content blitted inside ("Search · @ workspaces ·
  > agents · : actions", "[All] (41) ..."), and the desktop fully visible
  around it (row 1 tab bar "Personal Z", row 2 pane border "┌ Herdr Blood",
  row 30 mode bar "command invoked (prefix+g)").
- r6-session.log: the popup CUP runs (rows 3-28 at col 31) and the desktop
  base write preceding them — floating composition, not replacement.

## Residual (documented)

- Popup-frame GRAPHICS (FrameData.graphics inside the popup surface) stay
  undecoded (endpoint.blood decode_framedata skips the field — DESIGN-p6j
  §2.5); herdr's blit also clears them (shell.rs:279 `target.graphics.clear()`),
  so this matches herdr's popup path.
- Popup cursor: the server popup's CursorState is retained in the frame
  decode but popup_panel does not render it (herdr's blit_pane_surface
  carries the cursor into the composed frame; venule's popup panel renders
  cells only — the P6g documented divergence, unchanged).
- Tiny-screen (< 8 cols / < 6 rows) fallback differs from herdr's None
  (venule renders the full-panel-size fallback; documented).

## Tests

- 6 new overlays.blood tests (R6: geometry vectors from herdr's
  popup_size.rs test module — 80%/40% over 100x30 -> (10,9,80,12)/(11,10,
  77,10); full-terminal 100%; Cells(4) minimum-width; 5-wide None; default
  half-area; hint-kind resolution; popup_panel_size clamp; compose_popup_in
  region centering; popup_panel bordered blit; confirm_frame 6-row
  structure). Full suite: 212/212 green (baseline 206 + 6).