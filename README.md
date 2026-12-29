<p align="center">
  <img src="assets/venule-logo.jpg" alt="venule" width="180">
</p>

<h1 align="center">venule</h1>

<p align="center">
A Blood rewrite of the Herdr terminal client — same wire contract, same TUI, server unchanged.
</p>

<p align="center">
<img src="https://img.shields.io/badge/blood-0.0.25-cba6f7" alt="Blood 0.0.25" height="20">
<img src="https://img.shields.io/badge/herdr-0.9.5-89b4fa" alt="herdr 0.9.5" height="20">
<a href="https://blood.so/project/lucasfth--venule/?utm_source=github&utm_medium=badge"><img src="https://blood.so/badges/lucasfth--venule.svg" alt="Listed on blood.so" height="20"></a>
</p>

**Status: all 12 parity rows proven against the live herdr server (2026-12-27).** Phase 0 probes green; P2 client runtime proven (rows 1–5: attach, pane grid, raw mode + quit, resize, navigation — `evidence/`); P3a agent sidebar proven (rows 6–8 — `evidence/sidebar-evidence.md`); P3b proven (rows 9–12: Ctrl+B key tables + config.toml parity, tab rename, omni-style picker). P4 integration proof: ONE end-to-end harness session exercised the full feature surface against the live server and the preservation audit re-verified every evidence pair — `evidence/integration/`. Test suite 23/23 green, `blood lint` clean. **Tag: `v2026.0.0-beta` (applied on the acceptance commit; the visual-acceptance gate closed via delegation — ACCEPTANCE.md; Lucas's own on-screen confirmation remains available as follow-up).**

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

# Client runtime — attach + pane grid + navigation + Ctrl+B key table (needs a real tty)
cd client && ~/.blood/bin/blood build && ~/.blood/bin/blood test   # 37/37
./client              # attach to the first pane; bare keys type into the pane
                      # (herdr parity — P6c); the detach binding quits (prefix+d
                      # in the live config; prefix+q on herdr defaults)
./client w9:p43       # or attach directly by pane_id or 1-based index
./client --sidebar    # machine-grouped agent sidebar; prefix+b toggles sidebar/grid
# Ctrl+B prefix (live config): n/p next/prev pane, c/X create/close tab,
# Shift+T rename tab, g omni picker (type-to-filter, enter selects),
# b sidebar toggle, [ copy mode, r reload config, d detach (quit).
# Integration proof: evidence/integration/

# Harness tools (Blood ports of the retired Python tools — parity-proven,
# evidence/harness-parity/). Binaries are tracked; rebuild after changes:
cd harness && ~/.blood/bin/blood build && ~/.blood/bin/blood build harness.render_capture -o render_capture
./pty_harness --rows 30 --cols 100 --timeout 12 --at 1.5:key:n --at 2.5:key:q -- ../client/client   # staged PTY run
./render_capture --raw ../evidence/attach-session.raw --rows 40 --cols 120 --out /tmp/frames --prefix attach   # replay raw -> frames

## References

- herdr parity reference: `.refs/herdr-src` @ `2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01` (gitignored clone of herdrdev/herdr 0.9.5)
- Original client patch baseline: `~/config/configs/herdr/client.patch` (agent-sidebar features venule must parity)

## License

Apache-2.0 — see [LICENSE](LICENSE).

Venule is a client-side port of the [herdr](https://github.com/herdrdev/herdr) terminal client (Apache-2.0), rewritten in the [Blood](https://blood-lang.org) language (MIT). It replaces only the herdr TUI; the herdr server is unchanged. Not affiliated with or endorsed by the herdr project.