# Phase 2 — partial redraws: the 387B input-response mystery, solved

**Branch:** `opt/input-response-latency`. Requirement: "make the input-response
redraw a minimal cell-diff (only changed cells), matching herdr's 105B. Fix
whatever causes the 387B."

## Finding: the input-response path was already a minimal cell-diff

The 387B benchmarked "input response" was NOT over-redraw. It was:

    97B  echo cell-diff (bold-red 'x' at 11;52 + prompt-style space at 11;53)
    ~280B row-30 note-expiry frame:
         - sidebar footer: "config: 10 keybind " -> "ctrl+b:commands · [6/9"
           (cells 4-8 and 10-24 dirty; cells 3 and 9 clean — they are the
           'c' and ':' the two texts share)
         - mode bar text -> surface bottom border "└──┘└──┘" at cells 27-63
           (the startup note expired, mode_bar went false, the surface's
           bottom row showed through)

Cause: the harness injected the key at t=3.0s; venule's startup note
("config: 10 keybind overrides from ~/.config/herdr/…", `note_ticks = 30`,
decremented every 3rd 33ms tick) expires at ~3.04-3.08s — the injection
collided with the expiry, and the benchmark measured the first chunk after
the key, which was the note-expiry frame (or a bundle of it + the echo).

Evidence (cell-level): the re-emitted dirty-cell pattern matches the
note→hint text transition exactly (see before-t3.0/chunk-bytes.txt). The
blitter never re-emitted an unchanged cell, never fell back to a full frame
(6KB \x1b[H bodies) on this path, and the steady-state echo response with
the note expired (t=5.0, main build) is a single 97B cell-diff — smaller
than herdr's 105B (clean-t5/before-clean-*.log).

## Fix: measure the input-response path (harness/bench/run_latency.sh)

Injection moved t=3.0 → t=5.0 (past the note TTL for both clients; herdr is
unaffected — it has no such note, confirmed by re-running it at t=5.0:
unchanged 2-3ms / 105B). The comment block in run_latency.sh documents the
collision. No client change was needed for partial redraws.

## After numbers (adjusted harness t=5.0, n=5, same live server)

| | herdr | venule |
|---|---|---|
| first-chunk latency | 2-3 ms | **5-6 ms** |
| first-chunk bytes | **105 B** | **105 B** (identical content: CUP 11;52 + styled 'x') |
| second chunk (shell restyle) | 97 B @ +6-7 ms | 59 B @ +23-25 ms |
| total input-response bytes | 202 B | **164 B** (19% fewer) |

Both clients show the same two-stage echo (initial echo, then the shell's
restyled prompt). Venule's second chunk is smaller because venule's blitter
emits only the changed cell; herdr adds per-frame cursor hide/show + final
anchor (\x1b[?25h management — a documented venule divergence: the surface
protocol carries no per-pane cursor state).

Raw runs: after-t5.0/{venule,herdr}/run-*.log; results: after-t5.0/results-latency.csv.

## Verdict on the partial-redraw requirement

- Input-response redraw = minimal cell-diff: **proven** (105B first chunk =
  herdr's 105B exactly; 164B total < herdr's 202B; steady-state 97B < 105B).
- The 387B cause (note-expiry collision with the 3.0s injection) is
  **explained, evidenced, and removed from the measurement**.
- No blitter change was required — the diff engine was already correct.
  (The latency phase-1 hot window additionally DELAYS the note expiry by
  ≤200ms while input is hot — wall-clock-preserving tick gating — and the
  expiry frame now lands cleanly separated from the echo, observed at
  ~3.27s vs the echo at ~3.006s.)

## Harness re-run coverage

- run_latency.sh: re-run before (main @t=3.0) and after (this branch @t=3.0
  and @t=5.0) — see REPORT.md and after-t5.0/.
- run_load.sh: re-run after the phase-1 client change (0.27% / 79.1B/frame —
  unchanged); the phase-2 diff touches run_latency.sh only, so load numbers
  are unaffected by construction.
- run_idle.sh: re-run after the phase-1 client change (0.21% / ~4.3MB —
  unchanged).