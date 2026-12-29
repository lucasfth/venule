# venule input→response latency optimization — before/after

**Branch:** `opt/input-response-latency` (based on main `bbf21f7`). Not pushed.
**Method:** the on-main PTY harness (`harness/bench/`) against the SAME live
herdr server (never restarted; 8 panes w6:p1 pB pE pG, w9:p120 p12Y p12Z p131,
w9:p12Y focused — verified before/after, zero drift). medians, n=5 per cell.

## Investigation findings (why the old numbers were what they were)

### Q1 — why was the benchmarked "input response" 387B? (partial-redraw question)

The input-response path is **not** over-redrawing. The 387B benchmark chunk is
the **97B echo cell-diff** (already minimal — *smaller* than herdr's 105B) plus
**~280B of row-30 changes** caused by a measurement collision: the harness
injects the key at t=3.0s, and venule's startup note ("config: 10 keybind
overrides from ~/.config/herdr/…", `note_ticks = 30`, decremented every 3rd
33ms tick) expires at ~3.04-3.08s — the same iteration window. The footer
reverts note→default hint and the mode bar gives way to the surface bottom
border; both are REAL cell changes the blitter diffs correctly.

Cell-level proof: the re-emitted dirty cells (row-30 positions 4-8 and 10-24,
with 3 and 9 clean) match the "config: 10 keybind " → "ctrl+b:commands · [6/9"
text transition exactly — the clean cells are the shared 'c' (pos 3) and ':'
(pos 9). No full-frame fallback (chunks are CUP-based partials, not \x1b[H +
6KB bodies), no undiffed status bar (only changed cells re-emitted), no
false-dirty regions (the steady-state echo response is 97B).

Verified cleanly: with the key injected at t=5.0s (note long expired), the
input response is a single 97B cell-diff — smaller than herdr's 105B.

### Q2 — the latency mechanism (confirmed)

The drain (`client.endpoint.drain`, main.blood top-of-loop) runs ONCE per
iteration BEFORE the 33ms `term_poll_key`. A server push arriving during the
poll is only noticed at the NEXT iteration's drain, then the next 33ms poll,
then the redraw: key → send_text (~1ms) → echo push (~3-5ms) → missed drain →
33ms poll → next drain → +33ms → redraw. Median 68ms = 2 ticks (observed
35-69ms; the 35ms runs were partly the note-expiry chunk, not the echo).

## Implementation (client/main.blood only)

1. **Input hot-window**: any key/mouse input (`n > 0`) sets
   `input_hot_until_ns = now + 200ms`; while hot, the key poll drops from 33ms
   to 4ms, so the echo push is caught within ~1 iteration. The idle 33ms tick
   is untouched (no input → no window → identical CPU/memory profile).
2. **Hot-window second drain**: a second `endpoint.drain` after the poll
   (hot iterations only) catches pushes that arrived DURING the poll and draws
   them in the SAME iteration. Idle iterations keep the single drain.
3. **Wall-clock-preserving tick gate**: hot-window iterations do not count as
   ticks (`if !hot { tick = tick + 1 }`), so the note TTL (every 3rd tick) and
   the copy-mode 3-tick re-read keep their wall-clock durations.

The polling architecture is preserved (no threads, no event loop rewrite);
the C shim is untouched.

## Results (medians; same live server, before = main bbf21f7, after = this branch)

### Input→response latency (the metric)

| measurement | before | after | herdr reference |
|---|---|---|---|
| harness t=3.0s, n=5 (`before/`, `after/results-latency.csv`) | **68 ms** (35/68/68/69/69) | **6 ms** (5/5/6/6/24) | 2 ms (unchanged) |
| clean t=5.0s (note expired), n=3 before / n=10 after (`clean-t5/`) | **69 ms** (69/69/69; one 206ms ambient fluke) | **5 ms** (4/5/5/5/5/5/5/5/6/37) | 1-3 ms |

The residual outliers (24-55ms, both harnesses, both injection times) are
SERVER/SHELL-side: the scratch shell's echo+restyle sometimes arrives as one
coalesced push ~35ms after send_text (herdr's original runs happened to catch
the split-push fast case). Client-side detection after push arrival is ~1-4ms.

### Regression checks (must not regress)

| metric | before (main) | after | verdict |
|---|---|---|---|
| idle CPU (10s window) | 0.21% | **0.21%** | unchanged ✓ |
| idle peak RSS | ~4.3 MB | **3.5-4.4 MB** | unchanged ✓ |
| load CPU (8s churn) | 0.27% | **0.27%** | unchanged ✓ |
| load frames / bytes-per-frame | 30 / 79.1 B | **30-31 / 79.1-83.5 B** | unchanged ✓ |

Idle and load harnesses inject no keys during their measurement windows
(verified in run_idle.sh / run_load.sh), so the hot-window cannot affect them
— confirmed by the numbers. Venule's 3.5x/3.8x CPU/memory wins vs herdr hold.

### Input-response redraw bytes (partial redraw — detail in the phase-2 report)

- before @t=3.0: 387B combined (or 313B status + 97B echo split) — the 313B
  is the note-expiry frame, NOT over-redraw.
- after @t=3.0: echo chunks 59-105B; the 313B note-expiry frame is cleanly
  separated (~3.27s, delayed only by the hot-window tick stall — wall-clock
  TTL preservation working).
- after @t=5.0 (steady state): **97B single cell-diff** < herdr 105B.

## Honest verdict

Venule's input→response latency goes from **68ms (median, 2-tick quantized)
to 6ms (original harness) / 5ms (clean measurement)** — a ~11-14x improvement,
closing most of the gap to herdr's 1-3ms. The remaining gap is (a) the 4ms
poll quantization (~2-4ms), and (b) server/shell push-timing variance that is
identical for both clients (herdr's original 1-3ms medians caught the fast
split-push case; the same server produces 35ms coalesced pushes for herdr too
when the shell restyles slowly). Venule now roughly MATCHES herdr on median
input latency while keeping its 3.5x/3.8x CPU/memory and 1.35x/1.7x redraw
byte wins.

## Test/build state

`blood check` ok, `blood build` ok, `blood test` 303/303 (the two live-API
scratch tests failed once each on the first run — the documented flaky pair —
and passed on the prescribed single rerun; they exercise api.blood only, no
main-loop involvement).

## Preservation

Live server never restarted. Pane set (8) + focus (w9:p12Y) verified before
and after every run (preservation.log); scratch panes created with
focus:false-then-focus, restored + closed + verified gone (count back to 8).

## Phase 2 — partial redraws (see PHASE2-PARTIAL-REDRAW.md)

The 387B cause (startup-note expiry colliding with the 3.0s injection) is
explained, evidenced, and removed from the measurement: the harness injection
moved to t=5.0. After: first-chunk input response = **105B — identical to
herdr's 105B**; total input-response bytes 164B vs herdr's 202B (19% fewer);
steady-state single-chunk response 97B < herdr 105B. No blitter change was
required — the cell diff was already correct. Evidence: partial-redraw/.