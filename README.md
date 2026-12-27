# venule

A Blood rewrite of the Herdr terminal client — same wire contract, same TUI, server unchanged.

![Blood 0.0.25](https://img.shields.io/badge/blood-0.0.25-cba6f7)
![herdr 0.9.5](https://img.shields.io/badge/herdr-0.9.5-89b4fa)

**Status:** Phase 0 passed (2026-12-27) — both feasibility probes green against the live herdr server. **P2 client runtime complete (2026-12-27)** — attach + pane grid + navigation proven against the live server (ACCEPTANCE rows 1–5, see `evidence/`). **P3a agent sidebar complete (2026-12-27)** — machine-grouped sidebar, per-agent icons, status labels proven (ACCEPTANCE rows 6–8, see `evidence/sidebar-evidence.md`). P3 rows 9–12 (keymaps / config) remain.

venule replaces only the herdr **client (TUI)**. The herdr server stays Rust, pinned at 0.9.5 plus the local agent-sidebar patch. The client is written in Blood (pre-alpha language, toolchain pinned at 0.0.25) and runs on macOS arm64 today.

| Doc | What's in it |
| --- | --- |
| [PROGRESS.md](PROGRESS.md) | Phase findings: verified protocol contract, probe evidence, Blood gaps and workarounds |
| [ARCHITECTURE.md](ARCHITECTURE.md) | Scope, pinned references, module plan, non-goals |
| [ACCEPTANCE.md](ACCEPTANCE.md) | Parity checklist, preservation rule, phase gates |

## Commands

```bash
# Phase 0 probes (Blood pinned at ~/.blood/bin/blood; PATH not set for scripts)
cd herdr-probe    && ~/.blood/bin/blood build && ./herdr_probe   # full lifecycle vs the live server
cd terminal-probe && ~/.blood/bin/blood build                    # PTY probe; needs a PTY to run:
#   perl -e 'alarm 20; exec @ARGV' -- script -q /tmp/probe.log ./terminal_probe

# P2 client runtime — attach + pane grid + navigation (needs a real tty)
cd client && ~/.blood/bin/blood build
./client              # attach to the first pane; n/p cycle panes, q or Ctrl+C quits
./client w9:p43       # or attach directly by pane_id or 1-based index
./client --sidebar    # P3a: machine-grouped agent sidebar; s toggles sidebar/grid,
                      # n/p move the sidebar selection; q or Ctrl+C quits
```

## References

- herdr parity reference: `.refs/herdr-src` @ `2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01` (gitignored clone of herdrdev/herdr 0.9.5)
- Original client patch baseline: `~/config/configs/herdr/client.patch` (agent-sidebar features venule must parity)