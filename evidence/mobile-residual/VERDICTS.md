# Audit mobile residuals R2 + R3 — verdicts

Branch: `residuals/mobile-r2-r3` (based on main 5c6f097). Not pushed.

Parity target: herdr 0.9.5 (`.refs/herdr-src` @ 2ecf19a) +
`~/Desktop/code/config/configs/herdr/client.patch` (the patch carries no
mobile hunks — grep-verified, 0 "mobile" matches across its 28 hunks — so
0.9.5 is the baseline for both items).

Audit items closed (evidence/parity-audit-DIVERGENCES.md numbering):
- R2 (~line 285) — "Mobile switch button is not a fully equivalent touch
  target".
- R3 (~line 292) — "Mobile header omits/folds agent summary and blocked
  badge".
- Plus the `outer_focused` hardcode noted in residuals2/VERDICTS.md
  (DESIGN-p10 §5).

Live-server preservation baseline (recorded before the proof run,
re-verified after): focused `w9:p1SZ`, `zoomed: false` (the live state
drifted since the residuals2 baseline — w9:p12Y/zoomed — from parallel
work; the proof asserts before == after within its own run).
`layout-before/after.json` + `panes-before/after.json` are the recorded
pairs.

---

## R2 — switch button touch target: **FIXED**

**herdr baseline** (the touch path):
- `client/shell/mobile.rs:60-69` — `render_mobile_header` records
  `hits.mobile_switch = button` (the last `min(MOBILE_BUTTON_WIDTH, w)`
  columns of the header, full header height).
- `mobile.rs:944-1105` — `handle_mobile_mouse`: outside the switcher, a
  left press inside `mobile_switch` (Terminal/Resize mode) opens the
  switcher (`mobile_switcher_scroll = 0`, mode = Navigate); inside the
  switcher, wheel scrolls (±2/notch, clamped to `mobile_max_scroll`), a
  press on `mobile_close` closes, presses on item targets activate
  (`mobile_targets` — sections carry no target and are consumed as
  no-ops), every other event is consumed.
- `actions.rs:151-159` — the switcher is the SAME state the
  WorkspacePicker keybind (default `prefix+w`, config/model.rs:1132)
  drives.

**The fix**:
- `client/mobilelayout.blood`: `switch_button_hit` / `switcher_close_hit`
  / `switcher_item_row` — the hit areas above (the switcher's hits match
  venule's own `switcher_frame` geometry: one header row, items below
  the rule — the frame's documented deviation, mobilelayout.blood
  header).
- `client/main.blood` (mouse routing, after the copy-mode block): the
  mobile gate (mobile layout active, no overlay — popup/picker/menu/
  whatsnew/announcement/wt overlays + copy mode consume above; navigate/
  confirm/help/settings exclude, mirroring herdr's `overlay.is_some()`
  gate, state.rs:280-292). The switch-button press opens the switcher
  through the SHARED keyboard-path state (`mobile_switcher_active/sel/
  scroll` + the same `switcher_items`/`next_selectable` seeding); inside
  the open switcher, wheel/close/item taps run the herdr semantics;
  item activation runs through the extracted `mobile_switcher_activate`
  — the keyboard `enter` path was refactored onto the same function
  (no duplicated activation logic; the keyboard path is unchanged in
  behavior).

**Evidence**:
- Unit: 5 new mobilelayout tests (hit-area geometry incl. narrow
  terminals + one-row headers; agent-summary shapes; header geometry).
- PTY (`evidence/mobile-residual/proof.sh`, 50x20 < 64 threshold, live
  server): run A — a synthetic SGR left press at row 0 col 44 (inside
  the 10-column button) opens the switcher; the FINAL captured frame IS
  the open switcher (`frames-a`, 5 frames). Runs B/C — item tap (row 4 =
  the focused workspace) and close-button tap each return the desktop
  2-row header (`frames-b` 7, `frames-c` 6; the switcher frame is
  captured mid-run in both). Runs D/E — keyboard regression:
  `prefix+w` opens (final frame = switcher, `frames-d`), `esc` closes
  (final frame = desktop + the mode-bar note the keyboard path set,
  `frames-e` 8). `VERDICT ... tap_open=true item_tap_close=true
  close_tap=true keyboard_open=true keyboard_close=true ...` — all 17
  assertions green (`proof-exit=0`).
- Preservation: focus + zoom + pane set identical before/after all five
  runs.

**Residuals (documented, not hidden):**
- The switcher's tap areas key on venule's own one-row switcher header
  (herdr's switcher header is two rows — `render_mobile_switcher:394-401`
  `header_height = area.height.min(2)`); the frame geometry is the
  documented mobilelayout deviation, and the tap areas match what is
  rendered.
- The harness text-frame model cannot prove a real finger touch — the
  proofs establish the SGR press/release bytes route to the shared
  switcher state (same limitation class as DESIGN-p6h §5.11).

---

## R3 — mobile header content (agent summary + blocked badge): **FIXED**

**herdr baseline**:
- `client/shell/config.rs:396-399` — the mobile header is
  `rows.min(2)` rows; `pane_surface` starts below it
  (`rows.saturating_sub(header_height)`).
- `mobile.rs:50-73` — `render_mobile_header`: status area
  (`button.x - area.x - 1` wide) + one gap column + the button.
- `mobile.rs:75-145` — `render_header_status`: icon + label (label
  `truncate_end` to `name_width - 4`) left, compact tab status
  right-aligned; when the header is 2 rows, `render_agent_summary`
  occupies the second row across the status width.
- `mobile.rs:147-201` — `render_header_button`: "│" border column on
  every row, "switch" centered on row 2 when the header is 2 rows
  (`label_y = area.y + 1`), else row 1; the blocked badge
  (`status_icon(Blocked)`, red) replaces the button's top-right corner
  cell (`mobile.rs:186-199`) when any agent is blocked.
- `mobile.rs:236-359` — `render_agent_summary`: blocked/done/working/
  idle counts only (unknown agents drop out of herdr's counts array);
  " no agents" at zero, " all idle" when nothing is pending; else
  "<sym> <n> <label>" segments joined " · " fitted to the width with
  the remainder omitted " …". Dots style special-cases blocked "◉" and
  done "●"; working/idle are text-only; other indicator styles use
  `status_icon` for every status. The first segment starts at
  `area.x + 1`.

**The fix**:
- `client/mobilelayout.blood`: `header_height` (rows.min(2)),
  `truncate_end_to` (ui/text.rs:7-20, codepoint-counted like the
  module's existing truncate — ASCII-safe for the header),
  `agent_summary`, `blocked_agents`, and `header_lines` — the full
  herdr geometry (status area + gap column + button, badge corner,
  2-row label placement). `header_line` (the old one-row helper) was
  dropped — its geometry is now `header_lines(..., rows=1)`; its
  baseline test was migrated verbatim onto `header_lines`.
- `client/main.blood`: `mobile_header_for(cfg, cols, rows, ...)` builds
  the 1-or-2-row header (agent summary at the status width + the
  blocked badge when `blocked_agents`); the surface DECLARATION (hello
  + resize) now subtracts the header height in mobile mode (herdr
  config.rs:398-399) — this also closes the residuals2 "surface is
  rows-1 vs herdr's rows-2" deviation.
- `client/desktop.blood`: `desktop_frame` renders the 1-or-2-row header
  and starts the surface below it; `desktop_bottom_row` shows the last
  declared surface row (herdr's mode-bar-over-surface-bottom-row
  semantics unchanged).

**Evidence**:
- Unit: the mobilelayout tests above (header geometry 1/2-row, badge
  corner, summary shapes incl. dots/symbols indicators + omission " …")
  + the desktop.blood two-row-header frame test (surface below the
  header, mode bar overwrite, rows==3/rows==2 degenerates).
- PTY: every run's desktop frames carry the 2-row header —
  `frames-e` final frame: ` ● [2] pers…  tab m3m4-wire-probe · 2/2 │` /
  ` 1 working                              │ switch  ` (the agent
  summary row "1 working" — the live huginn agent reported working
  during the run; earlier frames show "no agents"/"all idle" per the
  live snapshot). `header_2row=true agent_summary=true` in the VERDICT.
- Preservation: focus + zoom + pane set identical before/after.

**Residuals (documented, not hidden):**
- The BLOCKED BADGE could not be proven against the live server — no
  blocked agent exists in it (the only live agent, huginn, reports
  idle/working). The badge shape is unit-proven (`header_lines` tests
  assert the corner replacement for both indicator styles); the live
  path (`blocked_agents` -> `status_icon("blocked")` -> badge) is the
  same code the unit tests exercise.
- Per-span colors (herdr's bold-first/dim-later summary styling, the
  red badge, the status icon color) are style-only in ratatui;
  venule's text frames do not carry them (mobilelayout.blood header
  comment).
- The rows==1 degenerate keeps venule's hint-only frame shape (the P2
  frame() rows==1 contract, desktop.blood) rather than herdr's 1-row
  header — pre-existing degenerate handling, unchanged.
- Label truncation counts codepoints, not display columns (the
  module's documented header approximation; CJK labels approximate).

---

## `outer_focused` hardcode: **FIXED**

- herdr: `state.rs:951` `outer_focused: Option<bool>`; `input.rs:316-329`
  sets it on OuterFocusGained/Lost (`raw_input.rs:1045-1046` — the
  `\x1b[I` / `\x1b[O` sequences); `input_source.rs:28` pauses the
  reconcile on `Some(false)`; `endpoints.rs:459` defaults to focused.
- venule already extracted the focus sequences
  (`client.keymaps.extract_focus`, main.blood) but hardcoded `true` in
  the IME reconcile call (residuals2/VERDICTS.md, DESIGN-p10 §5). Now:
  `let outer_focused = true` initial state; gained (`\x1b[I`) sets it
  true (the existing repaint + host-appearance query kept), lost
  (`\x1b[O`) sets it false; the reconcile consumes it (herdr's
  focus-loss pause). Venule has no link hover / input leases /
  ClientShellFocus to mirror on loss — recorded state is the whole
  divergence-relevant surface.

---

## Test counts

- Baseline main (5c6f097): 273/273 (re-verified in the worktree before
  any edit; the two live-API scratch tests passed — no rerun needed).
- After: 279/279 (273 + 5 mobilelayout + 1 desktop). The baseline
  "header_line places the status left ..." test was migrated onto
  `header_lines` (the wrapper was dropped — see R3); its assertions are
  unchanged.
- `blood build` ok; `blood lint` zero errors (the repo baseline carries
  the same advice/warning classes; the new `header_line` unwired-export
  warning was resolved by dropping the wrapper).

## Proof reproduction

`bash evidence/mobile-residual/proof.sh` — five 8-second harness runs
at 50x20 against the live server + render_capture + the preservation
checks; exits 0 with the VERDICT line above. The harness exit codes
(124 = timeout, the client never quits) are recorded per run.