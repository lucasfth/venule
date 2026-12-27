# venule acceptance criteria

Every parity row must be proven against the **live herdr server** before the
repo is tagged. Proof = captured evidence (log/output committed under
`evidence/`) plus the preservation rule below. Lucas's visual acceptance of
the running TUI is the final gate.

## Preservation rule

No probe or acceptance run may kill, resize, or refocus Lucas's existing
panes/tabs. Scratch resources are created unfocused (`focus:false`), used,
closed, and verified gone (`pane.list` counts match before/after).

## Parity checklist

| # | Feature | Origin | Proof | Status |
| --- | --- | --- | --- | --- |
| 1 | Attach: render a live pane's screen in the host terminal | herdr app | captured attach log vs herdr render | ✅ `evidence/frames/attach-01-80x24.txt` |
| 2 | Pane grid + borders + status line | herdr app | terminal-probe heritage + attach run | ✅ `evidence/frames/attach-01..05` (borders+status) |
| 3 | Raw mode + quit key + clean exit | herdr app | probe A evidence + attach run | ✅ `evidence/attach-session.log` (`q` w/o Enter, exit 0) |
| 4 | Resize handling (real SIGWINCH path) | herdr app | real-terminal resize capture | ✅ `evidence/frames/attach-05-110x34.txt` |
| 5 | Tab/pane navigation + selection | herdr app | scripted attach session log | ✅ `evidence/attach-session.log` ([1/8]→[2/8]→[3/8]→[2/8]) |
| 6 | Machine-grouped Agents sidebar | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01..04,06` (machine+workspace headers; selection moves with n/p) |
| 7 | Per-agent icons (Huginn/Pi/Claude/Codex/OMP) | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01` (U+EDEA/U+F120 live) + fixture test (all 5 products); glyph rendering = P4 gate |
| 8 | Status labels (working/blocked/done/idle) | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01` (working/idle/unknown live) + fixture test (all 7 labels) |
| 9 | Ctrl+B key tables + shell submenu | herdr app + config | keypress capture | ☐ |
| 10 | config.toml parsing parity | herdr app | TOML fixture tests | ☐ |
| 11 | Custom tab naming / automatic rename | herdr app + plugin | tab.create/rename capture | ☐ |
| 12 | Omni-style picker binding | herdr app | scripted selection log | ☐ |


## P2 evidence (rows 1–5) — proven 2026-12-27

Staged PTY harness run against the LIVE herdr server (0.9.5), python
`pty.fork` pattern: keys fed after render starts, alarm-guarded, resize via
TIOCSWINSZ + SIGWINCH. The client is read-only (pane.list + pane.read), so
the preservation rule is verified by before/after inventory.

- `evidence/attach-session.log` — timestamped harness log: grid render,
  navigation keys (n/n/p), resize 80x24→110x34, quit `q`, child exit 0.
- `evidence/attach-session.raw` — raw PTY byte stream (frames' input).
- `evidence/frames/attach-01-80x24.txt` — initial attach: live pane w6:p1
  screen as a bordered cell grid + status line (rows 1, 2).
- `evidence/frames/attach-02..04` — navigation: selection [1/8]→[2/8]→
  [3/8]→[2/8] across w6:p1/w6:pG/w6:pB (row 5).
- `evidence/frames/attach-05-110x34.txt` — re-render at the new size after
  SIGWINCH (row 4).
- `evidence/frames/manifest.txt` — frame index (selection + size per frame).
- `evidence/pane-list-before.json` / `after.json` — preservation rule: 8
  panes before and after, identical pane_id sets, focus preserved (w9:p1Q),
  zero leaks.

Reproduce:

```
cd client && ~/.blood/bin/blood build
python3 ../harness/pty_harness.py --timeout 12 \
  --log ../evidence/attach-session.log --raw ../evidence/attach-session.raw \
  --at 1.8:key:n --at 2.6:key:n --at 3.4:key:p --at 4.4:resize:110x34 --at 5.4:key:q \
  -- ./client
python3 ../harness/render_capture.py --raw ../evidence/attach-session.raw \
  --rows 40 --cols 120 --out ../evidence/frames --prefix attach
```
## P3a evidence (rows 6–8) — proven 2026-12-27

Staged PTY harness run against the LIVE server: `./client --sidebar` at
100x30; keys n/n/p cycle inside the sidebar (the selection marker
follows), s toggles to the grid view and back, q exits 0. Full details,
the verified workspace↔machine mapping, design choices and the
U+EDEA codepoint-vs-rendered-glyph boundary (P4 gate) are in
`evidence/sidebar-evidence.md`.

- `evidence/sidebar-session.log` / `.raw` — canonical staged run (exit 0).
- `evidence/frames/sidebar-01..06` — sidebar frames: machine + workspace
  grouped headers, icon column (U+EDEA on the live Huginn-Pi panes,
  U+F120 unknown-agent marks), status labels, moving selection, grid
  toggle (frame index: `evidence/frames/sidebar-manifest.txt`).
- `evidence/pane-list-sidebar-before.json` / `after.json` — preservation
  rule: 8 panes before and after, identical pane_id sets, focus
  preserved (w9:p1Q), zero leaks. The client is read-only.
- Fixture tests (`blood test` in `client/`, 6/6 pass): status-label
  mapping (all 7 labels incl. blocked/input/done/stale, which the live
  server does not currently report), icon mapping (all 5 products +
  unknown), title-resolution chain (client.patch parity incl. the
  "π - " Pi-only strip), grouping, frame geometry.

Reproduce: see `evidence/sidebar-evidence.md`.

## Phase gates
## Phase gates

- **P2 (runtime):** rows 1–5 proven. ✅ DONE 2026-12-27 (see P2 evidence above).
- **P3 (parity):** rows 6–12 proven. P3a (rows 6–8, agent sidebar) ✅ DONE 2026-12-27 (see P3a evidence above); rows 9–12 remain.
- **P4 (publication):** all rows + preservation rule + Lucas's visual
  acceptance → tag `v0.1.0`.

## Toolchain-upgrade rule

On any Blood upgrade: rerun both probes (`terminal-probe`, `herdr-probe`)
and update PROGRESS.md before continuing port work.