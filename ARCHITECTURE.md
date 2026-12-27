# venule architecture

## Scope

venule is a from-scratch Blood rewrite of the **herdr client (TUI)** — the
interactive layer driven daily. The herdr **server** stays Rust, pinned at
0.9.5 (`2ecf19a9`) plus the local `client.patch`; this repo does not modify
it. A server rewrite in Blood is deferred until blood-core ships a macOS
target (Linux-only today).

## Pinned references

| Component | Pin | Location |
| --- | --- | --- |
| herdr source (read-only parity reference) | `2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01` — 0.9.5, protocol 22 | `.refs/herdr-src` (gitignored clone) |
| Blood toolchain | 0.0.25, store vintage `#e480e909` | `~/.blood` (launcher `~/.blood/bin/blood`) |
| client.patch parity baseline | AgentRow: icon / title / status_label / compact / stale / machine_header | `~/config/configs/herdr/client.patch` |

## Protocol contract

Canonical verified contract lives in [PROGRESS.md](PROGRESS.md) ("Probe B").
Summary: newline-delimited JSON over `~/.config/herdr/herdr.sock`, **one
request per connection** (the server closes after each response), string
`pane_id`/`tab_id` values, success/error envelopes as documented, requests
must be `\n`-terminated.

## Modules (planned)

| Module | Responsibility | Probe heritage |
| --- | --- | --- |
| `api/client` | connect → send → recv → close per call; envelope + error handling; typed ids | `herdr-probe` |
| `host/terminal` | raw mode, resize, grid output on the user's terminal | `terminal-probe` C shim |
| `renderer` | cell grid + pane screen rendering from `pane.read` | `terminal-probe` grid |
| `ui` | navigation, selection state, input handling | — |
| `keymaps` / `config` | Ctrl+B key tables, config.toml parity | — |
| `agent sidebar` | machine-grouped agents, icons, status labels (client.patch parity) | — |

## Non-goals

- Server-side changes; herdr-core protocol changes; Windows support.
- Reimplementing the interactive binary endpoint (length-prefixed framing,
  `src/client/transport.rs`) unless a concrete client feature requires it.