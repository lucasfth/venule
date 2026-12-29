# Audit R1 — cell-diff redraw (performance driver)

Parity target: herdr 0.9.5 + Lucas's client.patch. Herdr source consulted at
`/Users/lucasfreytorreshanson/Desktop/code/venule/.refs/herdr-src`.

## What herdr does (verified in source)

- `BlitEncoder` (src/protocol/render_ansi.rs:60-137) keeps the last
  `FrameData`; the first frame or a width/height change is a full redraw,
  later frames diff against the previous frame and write only changed cells
  (`write_changed_cells`, render_ansi.rs:1006-1063).
- Every frame is wrapped in synchronized output: `\x1b[?2026h` ... `\x1b[?2026l`
  (render_ansi.rs:690/726; the file header, render_ansi.rs:22, documents
  `CSI ? 2026 h/l — begin/end synchronized output`). **Mode 2026 is used —
  venule now emits the same brackets.**
- Cells are compared on symbol + fg + bg + modifier + hyperlink
  (`cells_visually_equal`, render_ansi.rs:991-1004); SGR state is tracked per
  frame (`last_sgr`/`last_style`) and adjacent changes batch inline
  (`next_inline_col`); a trailing `\x1b[0m` is emitted when anything was
  written.

## Venule changes

- `client/render.blood` (appended block, lines 1562-2090 — self-contained,
  merge-isolated from the copy-mode worker's region):
  - `Blitter`/`blit_new`/`blit` — previous-frame buffer + cell diff. An
    unchanged frame produces **no output at all**; a changed frame emits only
    dirty runs (`CUP + SGR + text`), every painted frame wrapped in
    `\x1b[?2026h ... \x1b[?2026l`; full `\x1b[H` + body verbatim when the
    buffer is invalid (first paint, resize, row-count change) or explicitly
    invalidated.
  - Per-segment cell diffing via `client.ansi.parse_line` (char + style per
    codepoint — the same comparison herdr makes), cell-grid expansion for
    wide chars, sentinel comparison for width mismatches, zero-width fallback
    (verbatim segment re-emit), CUP-positioned segments (compose_popup panel
    lines) diffed at their positioned origin.
  - `mini_replay`/`grids_equal` — a minimal xterm-model replay (mirrors
    harness/vt.blood) for the deterministic grid-equivalence proof.
  - 6 new tests (all green): identical frame -> no output; single-cell change
    -> minimal escape (one CUP + one cell, unchanged rows skipped); resize ->
    full redraw; invalidation + row-count change -> full redraw;
    CUP-positioned segments diff at their origin; **diff frames render
    identically to full-frame frames** (grid + snapshot equivalence through
    the mini replay).
- `client/main.blood` (redraw-loop routing only):
  - `blitter` declared before the initial render (main.blood:573-580);
    `render_once` now returns the frame body (main.blood:3744-3800) and both
    call sites blit it.
  - All 13 overlay/ view frame writes routed through `client.render.blit`
    (popup, copy, picker, menu, whatsnew, announcement, wt create/open/remove,
    confirm, navigate, help, settings) — main.blood:3397-3560.
  - Buffer invalidation where the grid changes outside the blitter:
    `\x1b[2J` (need_clear, main.blood:3388), attach-mode passthrough frames
    (main.blood:657), the notification card overlay (main.blood:3623).

## Tests

- Baseline 206/206 -> **212/212** (6 new blitter tests). The two known flaky
  live-API scratch tests (tab rename, pane scroll lifecycle) failed once under
  parallel-worker server contention and passed on rerun / in isolation —
  unrelated to this change (both pass with the baseline binary too in
  isolation; they exercise the live socket while 6 subagents hit the server).
- `blood check` ok; `blood lint` warning count unchanged (154 pre-existing,
  0 new).

## PTY proof (evidence/redraw-diff/)

`proof.sh` runs the SAME scripted 12s session (ctrl+b, omni popup keys,
resize 120x30 -> 100x25, esc) through the baseline (full-frame) and blit
binaries against the live herdr server (read-only), then replays both raw
captures through harness/render_capture --colors=1.

| run | raw bytes | frame writes | avg B/frame | max B/frame |
|---|---|---|---|---|
| baseline | 532,114 | 79 | 6,671 | 11,614 |
| blit     | 20,550  | 19 | 1,057 | 7,123  |
| blit2 (noise floor: same binary twice) | 23,092 | 19 | 1,191 | 7,123 |

- **26x fewer total bytes; 6.3x fewer bytes per painted frame.** The largest
  win: 60 of the baseline's 79 frame writes were visually-identical redraws
  (~5-11KB each) — the blitter emits **nothing** for them.
- Keystroke frames in the blit stream are 66-69 bytes
  (`\x1b[?2026h\x1b[H` + one CUP + one SGR + 1-4 chars + `\x1b[0m\x1b[?2026l`)
  vs ~6.7KB full frames in the baseline (blit/session.log timestamps
  1.571-3.836). Status-only changes emit only the status row (279 B at
  0.401). View switches emit per-line CUPs for changed lines only.
- Frame-content comparison: baseline frame-23 vs blit frame-18 (final,
  100x25) are identical except the omni popup's search-field line — server-
  side state (the omni popup persisted across runs with the previous run's
  input). The blit-vs-blit2 runs differ just as much (server surface noise),
  confirming the deltas are timing, not rendering. Final frames carry intact
  borders and no artifacts after the resize.
- The deterministic grid-equivalence unit test (mini replay) proves the
  stronger claim without server noise: blit-stream grids == full-frame-stream
  grids at every frame boundary, including the resize and the identical-frame
  skip.

## Residual / honest notes

- The PTY byte comparison carries live-server surface noise (the focused pi
  pane streams during both runs); blit-vs-blit2 bounds it. The unit-level
  grid-equivalence test is the noise-free proof.
- Per herdr's architecture, venule has no per-pane cursor state in its
  surface protocol, so the blitter emits no per-frame cursor hide/show or
  final cursor anchor (herdr does; the 2026 brackets cover intermediate-CUP
  visibility on supporting terminals). Documented divergence in render.blood.
- While a TUI toast is visible, the notification card invalidates the buffer
  each frame it paints -> full redraws until it clears (correctness-first;
  herdr composes toasts into the frame buffer instead).
- The zero-width-combining-mark fallback re-emits the whole segment (rare;
  cell grids cannot observe zero-width differences).
- `client-baseline`/`client-blit` binaries (1.3M each) are gitignored as
  reproducible: `cd client && ~/.blood/bin/blood build` at the parent commit
  (b563b09) / this commit.