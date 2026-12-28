# Row 12 — scripted picker selection log (2026-12-27)

Scripted run (staged PTY, `harness/pty_harness.py` — the Python tool at
capture time; the Blood port `harness/pty_harness.blood` is parity-proven,
`evidence/harness-parity/` — 100x30, `./client`, exit 0). Raw session: `evidence/picker-session.raw` / `.log`; distinct
frames: `evidence/frames/picker-01..07`. The omni binding is the LIVE
config's `[[keys.command]]` (`prefix+g` → herdr-omni picker command),
which `client/keymaps.blood` maps to the internal Picker action
(documented divergence: venule runs no plugin host).

| # | at (s) | keys sent | decoded | client state after | frame |
|---|--------|-----------|---------|--------------------|-------|
| 1 | 1.5 | `0x02` | ctrl+b | PREFIX indicator | picker-03 |
| 2 | 2.3 | `g` | prefix+g | omni picker opens, empty filter, all 8 panes listed, cursor ▸ [1/8] w6:p1 | picker-04 |
| 3 | 3.1 | `p4` | p, 4 | filter "p4" → 3 matches (w9:p42, w9:p43, w9:p47), cursor reset [1/3] | picker-05 |
| 4 | 3.9 | `ESC [ B` | down | cursor ▸ [2/3] w9:p43 | picker-06 |
| 5 | 4.7 | `CR` | enter | picker closes; selection = w9:p43 (global [7/8]); note "selected w9:p43 (omni)" | picker-07 |
| 6 | 6.0 | `q` | q | exit 0 | — |

Selection verification: picker-07 status line reads
`selected w9:p43 (omni) · q:quit n/p · [7/8] w9:p43 · 100x30` and the
grid title shows `venule · w9:p43 · [7/8]` — the selection moved from
the initial pane (w6:p1, [1/8]) to the picker-chosen pane.

Preservation (picker is read-only; selection is client-side):
`evidence/pane-list-picker-before.json` / `-after.json` — 8 panes before
and after, identical pane_id sets, focus preserved (w9:p1Q), zero
server mutations (no tabs created or closed during this row's capture).

Boundary (documented in `client/main.blood` + `client/render.blood`):
herdr's omni is a server-side fuzzy overlay over its own index; venule's
picker is a dedicated client view with case-insensitive substring
matching over pane_id/tab_id/title/label/agent, opening with the full
pane list. Fuzzy matching and the server index are out of venule's
read-only parity scope.