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
| 1 | Attach: render a live pane's screen in the host terminal | herdr app | captured attach log vs herdr render | ☐ |
| 2 | Pane grid + borders + status line | herdr app | terminal-probe heritage + attach run | ☐ |
| 3 | Raw mode + quit key + clean exit | herdr app | probe A evidence + attach run | ☐ |
| 4 | Resize handling (real SIGWINCH path) | herdr app | real-terminal resize capture | ☐ |
| 5 | Tab/pane navigation + selection | herdr app | scripted attach session log | ☐ |
| 6 | Machine-grouped Agents sidebar | client.patch | rendered capture | ☐ |
| 7 | Per-agent icons (Huginn/Pi/Claude/Codex/OMP) | client.patch | rendered capture | ☐ |
| 8 | Status labels (working/blocked/done/idle) | client.patch | rendered capture | ☐ |
| 9 | Ctrl+B key tables + shell submenu | herdr app + config | keypress capture | ☐ |
| 10 | config.toml parsing parity | herdr app | TOML fixture tests | ☐ |
| 11 | Custom tab naming / automatic rename | herdr app + plugin | tab.create/rename capture | ☐ |
| 12 | Omni-style picker binding | herdr app | scripted selection log | ☐ |

## Phase gates

- **P2 (runtime):** rows 1–5 proven.
- **P3 (parity):** rows 6–12 proven.
- **P4 (publication):** all rows + preservation rule + Lucas's visual
  acceptance → tag `v0.1.0`.

## Toolchain-upgrade rule

On any Blood upgrade: rerun both probes (`terminal-probe`, `herdr-probe`)
and update PROGRESS.md before continuing port work.