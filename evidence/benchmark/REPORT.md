# herdr TUI client vs venule client — benchmark report

**Date:** 2026-12-29 · **Branch:** `bench/herdr-vs-venule` (worktree, based on main `1d0ea53`) · **Not pushed.**

## Question

Lucas's claim: venule is "a lot more performant" than Rust herdr. Method: both
clients attach to the SAME live herdr server (never restarted; `herdr status
server` → running, pid drifts, socket `~/.config/herdr/herdr.sock`), so ONLY
the client differs. Bash + standard tools only (ps/awk/grep/sed/jq + the
existing Blood `harness/pty_harness`); no Python in the harness.

## What was measured

- **herdr client:** `~/.local/libexec/herdr-patched` run with no args
  ("launch or attach"), 30x100 PTY, env-scrubbed (`env -u HERDR_ENV ...` —
  the nested-herdr guard otherwise denies the attach; verified in smoke).
- **venule client:** freshly built from main `1d0ea53` in this worktree
  (`cd client && ~/.blood/bin/blood build` → `client/client`; build ok).
  The possibly-stale `~/.nix-profile/bin/venule` was NOT used.
- **Preservation:** before/after EVERY run: `herdr pane list` + `herdr pane
  layout` snapshots; pane set (8: w6:p1 pB pE pG, w9:p120 p12Y p12Z p131) and
  focused pane (w9:p12Y) verified. 64/64 checks ok, zero drift
  (`evidence/benchmark/preservation.log`). A second attached client does not
  steal focus or alter the pane set (smoke-verified). Scratch resources for
  metrics 3–5: `herdr pane split w9:p12Y --direction down --no-focus`,
  focused for the run, restored + closed + verified gone after (retry-once
  logic present; never needed).

## Harness design

- `harness/pty_harness.blood` — patched to log the child pid on the start
  line (needed for per-client CPU/RSS sampling); rebuilt binary committed.
- `harness/bench/lib.sh` — shared helpers: env scrub, preservation
  snapshots/compare, scratch lifecycle, log parsers, `ps`-based sampling.
- `harness/bench/run_startup.sh` (metric 1), `run_idle.sh` (2),
  `run_latency.sh` (3), `run_load.sh` (4+5), `analyze.sh` (medians/min/max/
  stdev/ratios → `summary.md`).
- **Time-to-first-frame marker:** first log chunk containing the literal
  `\x1b[?2026h` (synchronized-output begin — emitted at the start of every
  full frame by BOTH clients, verified). Cross-checked with the first
  ≥400B chunk (setup chunks <150B): markers agreed within 1–5ms on all 28
  startup runs. t=0 = forkpty/execvp, identical semantics for both clients.
- **CPU sampling:** `ps -o rss=,time=` deltas over the window (ps `%cpu` is
  a lifetime average and would dilute the signal). Window CPU% = Δcpu-time /
  Δwall. 0.5s intervals; 10s idle windows, 8s churn windows.
- **Latency:** harness-log delta from the `key 'x'` line (byte written to
  the PTY master) to the next rendered chunk. Response chunks spot-verified
  as the scratch shell's echo of `x` (herdr: 105B cell-diff; venule: 387B
  frame incl. status bar).
- **Load workload:** one `herdr pane run` on the scratch: 32 × (echo +
  sleep 0.25) ≈ 8s of continuous pane output — identical for both clients.
  Frame accounting on the harness log within churn window [3.4, 11.4]
  (harness-relative s; alignment ±~0.3s): frames = `\x1b[?2026h` chunks,
  bytes = chunk-size sum.

Raw per-run evidence: `evidence/benchmark/runs/<client>/<metric>/run-N.{log,raw,samples}`;
results CSVs + `summary.md` alongside.

## Results (medians; n=7 startup, n=5 others; full variance in summary.md)

| # | Metric | herdr (Rust) | venule (Blood) | herdr/venule | Winner |
|---|---|---|---|---|---|
| 1 | Startup → first frame | **266 ms** (σ5.3, 261–277) | **6 ms** (σ1.8, 5–10) | 44.3x | **venule** |
| 2a | Idle CPU (10s attached) | **0.74 %** (σ0.07) | **0.21 %** (σ0.00) | 3.5x | **venule** |
| 2b | Idle peak RSS | **16.4 MB** (σ0.8) | **4.3 MB** (σ0.3) | 3.8x | **venule** |
| 3 | Input→response latency | **2 ms** (σ0.7, 1–3) | **68 ms** (σ15, 35–69) | 0.03x (herdr 34x faster) | **herdr** |
| 4a | Load CPU (8s churn) | **0.53 %** (σ0.00) | **0.27 %** (σ0.00) | 2.0x | **venule** |
| 4b | Load peak RSS | **16.1 MB** (σ0.2) | **4.3 MB** (σ0.3) | 3.75x | **venule** |
| 5a | Frames / 8s churn window | 38 (σ1.1) | 30 (σ0.7) | — | informational |
| 5b | Output bytes / window | 4093 B (σ92) | 2374 B (σ93) | 1.7x | **venule** (less) |
| 5c | Bytes per frame | 106.6 B (σ1.1) | 79.1 B (σ2.6) | 1.35x | **venule** (cheaper frames) |

### Honest interpretation

- **Startup (1):** venule's 6ms is real but PTY-inflated for herdr's side:
  herdr waits `HOST_CAPABILITY_QUERY_TIMEOUT = 250ms`
  (.refs/herdr-src/src/client/terminal_setup.rs:153) for terminal capability
  queries (OSC colors, DA) that a bare PTY never answers. In a real terminal
  emulator (answers in ~1–5ms) herdr's first frame would land ~15–30ms;
  venule does not block on those queries, so the honest real-world ratio is
  ~2–5x, not 44x. Venule still wins, but the 44x is the PTY artifact.
- **Idle/load CPU + memory (2, 4):** venule wins decisively and consistently
  (σ≈0 across runs): ~2–3.5x less CPU, ~3.8x less RSS. The smaller footprint
  matches the architecture (single 1.5MB Blood binary vs 24MB Rust binary +
  richer client state).
- **Latency (3):** herdr wins by ~34x — venule's honest loss. Venule's
  redraw is poll-tick-quantized (33ms tick → 35/68/69ms observed, i.e. 1–2
  ticks); herdr is push/event-driven (1–3ms). This is the architectural
  trade the task brief anticipated: venule's NDJSON-poll model buys
  simplicity/low CPU but costs interaction immediacy.
- **Redraw throughput (5):** under identical churn, herdr emits MORE frames
  (38 vs 30 — one micro-frame per push, cell-diffed to ~107B) while venule
  coalesces into fewer, cheaper frames (~79B) and emits 1.7x fewer total
  bytes. "Frames/sec" alone would misleadingly favor herdr; the resource
  view (CPU 4a, total bytes 5b) favors venule. Both clients already do
  cell-diff redraws on main — the difference is event-driven vs poll-batched
  emission, not diff-vs-full-frame.

### Verdict on Lucas's claim

**Supported, with one honest exception.** Venule is a lot more performant on
startup (2–5x real-world; 44x as measured in a bare PTY), idle CPU (3.5x),
memory (3.8x), load CPU (2x), and redraw byte-cost (1.35x/frame, 1.7x total).
Herdr is a lot more performant on input→response latency (34x: 2ms vs 68ms)
because its client is event-driven while venule's redraw poll quantizes
interaction latency to 33ms ticks. Closing that gap (event-driven or
push-triggered immediate redraw) is the obvious next perf lever for venule.

## Test/build state

- `blood build` ok for `client` (fresh from main 1d0ea53) and `harness`
  (after the pid-logging patch); the patched harness ran 60+ live runs green.
- All benchmark runs exited cleanly (exit=0; prefix+d detach works for both
  clients under Lucas's live config).
- Smoke proofs (attach → render → detach → preservation) committed under
  `evidence/benchmark/smoke-*`.
- The two known-flaky live-API scratch tests were not part of this harness;
  scratch create/focus carries retry-once logic (never triggered).

## Residual risks / noise

1. **PTY capability-query artifact** (metric 1, herdr side): up to 250ms of
   the 266ms is the unanswered-query timeout. Real-terminal numbers would
   narrow the ratio; the direction (venule wins) is robust.
2. **Live-server interference:** the benchmark ran while the live server
   hosted Lucas's session (w9:p12Y = the pi pane executing these very
   benchmark steps). Both clients see identical server state; the pane is
   mostly silent during synchronous tool calls. Any residual push noise hit
   both clients.
3. **Churn-window alignment** (metrics 4/5): ±~0.3s boundary approximation
   on an 8s window; both clients counted identically.
4. **Sampling granularity:** 0.5s ps intervals; sub-interval CPU spikes
   (e.g. startup bursts) are not resolved — window averages only.
5. **Latency includes the server path** (shell echo → push) which is
   identical for both clients by construction; only client-side deltas are
   the comparison.
6. **One machine, one moment:** results are medians on this MacBook Pro
   against this server load; no cross-machine generalization claimed.
7. herdr binary vintage: `herdr-patched` (Nov 3 build, server reports 0.9.5);
   venule: main 1d0ea53. Version skew is inherent to "your installed client
   vs our main" and matches how Lucas uses both.