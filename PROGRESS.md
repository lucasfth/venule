# venule — Phase 0 results

## Status: PASSED (both probes), 2026-12-27

Supersedes the earlier "Not implemented / not passed" sections, which described
an interrupted first worker run. This document records verified results only.

## Toolchain

- Blood 0.0.25 (store vintage #e480e909), installed by the upstream installer
  for `macos-arm64`: `~/.blood/toolchains/v0.0.25`, launcher `~/.blood/bin/blood`.
  PATH is not set for non-interactive shells — invoke by full path.
- Pinned herdr source: `.refs/herdr-src` @ `2ecf19a92fc3a7fff75b6ce3655ef04f4625ec01`
  (0.9.5). Live server: 0.9.5, protocol 22, compatible.
- Blood package workflow: `blood check` / `blood test` / `blood build`
  (build produces a `<package>` binary next to `package.blood`).

## Probe A — terminal primitives: PASSED

**Program:** `terminal-probe/` — `main.blood` + `pty_probe.c` C FFI shim.
Blood 0.0.25's stdlib has no PTY/raw-mode API; the shim is the documented
workaround (precedent: blood-core `link/`).

**What the shim does:** host raw mode (tcgetattr/cfmakeraw/tcsetattr, restored
on exit), PTY via posix_openpt/grantpt/unlockpt, shell child
(setsid + TIOCSCTTY + dup2 + exec $SHELL -i), SIGWINCH handler propagating
TIOCSWINSZ to the master, poll loop over host stdin + PTY master, `q` quits,
SIGHUP + waitpid cleanup.

**Evidence** (staged harness run, log `/tmp/venule-harness2.log`):

- t≈0.01s: greeting + two-pane bordered grid + status line rendered under the PTY.
- t=1.5s: window resized to 100×30 → probe logged `resize handled 100x30`
  (propagated to the inner PTY).
- t=2.0s: explicit SIGWINCH → handled again, no crash.
- t=2.6s: `q` → probe exited with **code 0**, reset sequence emitted.

**Known artifacts (documented, not probe failures):**

- The first harness run misreported TIMEOUT: its EIO-break path skipped
  reaping the child. The staged rerun is canonical.
- The original `printf q | script` hang: quit input raced program startup.
  Feed input after render starts, or use the staged harness.
- Two orphaned `zsh -i` children from hung runs were killed during cleanup.

## Probe B — herdr API client: PASSED

**Program:** `herdr-probe/` — full scratch-terminal lifecycle in pure Blood
against the live server. **Runtime 0.286s, exit 0.**
Log: `/tmp/venule-blood-lifecycle.log`.

**Lifecycle evidence:**

1. `pane.list` BEFORE → 8 panes (Lucas's real panes captured in raw).
2. `tab.create {label:"venule-blood-lifecycle", focus:false}` →
   `w9:tS` / root pane `w9:p4D` (ids parsed from the raw response).
3. `pane.send_text` `"echo venule-scratch-ok\r"` → `{"result":{"type":"ok"}}`.
4. `pane.read {source:"visible"}` poll → marker visible on screen at poll 0;
   payload carries the screen text.
5. `tab.close {tab_id}` → ok.
6. `pane.list` AFTER → 8 panes, `scratch_gone=true`, `counts_match=true`.
   Server re-verified independently: 8 panes, zero leaks.

**Protocol contract (verified live — the venule client must implement this):**

- Transport: newline-delimited JSON over `~/.config/herdr/herdr.sock`
  (0600, local-user trust boundary; no auth token on this path).
- **One request per connection**: the server closes after each response; a
  second request on the same socket gets EPIPE. Every API call reconnects.
  (This also explains the first worker run's BrokenPipe: cleanup on a reused
  socket.)
- **Requests must be `\n`-terminated.** Without it the server waits tens of
  seconds, then closes with an empty response (observed: three empty
  responses inside a 90s window; with `\n`, responses arrive in milliseconds).
- Envelopes: success `{"id":…,"result":{…}}`; failure
  `{"id":…,"error":{"code":"invalid_request","message":…}}` — error messages
  enumerate the valid enum variants (this is how ReadSource was discovered).
- `pane_id`/`tab_id` are strings (`"w9:p4D"`, `"w9:tS"`).
- `tab.create` params all optional: `{cwd?, env?, focus?, label?,
  workspace_id?}`; the response carries `result.tab.tab_id` and
  `result.root_pane.pane_id` — no second query needed.
- `pane.read`: `source ∈ {visible, recent, recent_unwrapped, detection}`,
  `format ∈ {text, ansi}`, `strip_ansi` default true, `lines?`, `pane_id` req.
- `pane.send_text {pane_id, text}`; `tab.close {tab_id}`; `pane.list
  {workspace_id?}`.
- The separate interactive endpoint (length-prefixed binary framing,
  `src/client/transport.rs`, `src/protocol/wire.rs`) is NOT needed for
  API-client use.
- Schema sources of truth: `herdr api schema --json` (272KB; `$defs` under
  `schemas/request`); Rust `Method` enum in `.refs/herdr-src/src/api/schema.rs`,
  params structs in `src/app/api/*.rs`.

**Leak lesson:** failed runs leaked five scratch tabs (`w9:tK/tM/tN/tP/tQ`)
because cleanup reused dead sockets; all were closed via `tab.close` on fresh
connections. The venule client must treat every call as
connect → send → recv → close.

**Blood implementation notes (0.0.25):**

- `api()` helper: `needs { std.sys.Unix, std.sys.Net }`; the layers
  `provide { std.sys.Unix.Live, std.sys.Net.Live }` live at `main` only —
  the compiler rejects layers inside helper functions.
- `Bytes.to_str()?` propagates `std.Malformed`; `recv_upto(fd, mut bytes, N)`
  returns available data once the server closes (single call suffices for
  responses under the buffer size).
- Ownership: indexing `Vec<str>` yields a borrowed view — `.clone()` to
  return it from a function.
- `let mut` is removed; locals are mutable until borrowed.
- No sleep/time API in the std card → bounded `for i in 0..300` poll loops
  (marker found at poll 0 here; the retry budget covers shell startup).

## Blood gaps and workarounds (updated)

- **PTY / raw mode**: not in stdlib → C FFI shim (`terminal-probe/pty_probe.c`).
  Works on macOS arm64.
- **Unix sockets + NDJSON**: `std.sys.Unix.connect` / `std.sys.Net.send` /
  `recv_upto` / `close_quiet` work against herdr. No gap.
- **JSON**: `std.json` (Cursor / `@derive`) is documented; the probe used
  `str.split` extraction instead — sufficient for fixed markers. Typed
  Cursor parsing remains available for P2.
- Untested (carried to P2): Unicode edge cases, TOML parsing (config.toml
  parity), async/concurrency, SIGWINCH under real terminal resize (the
  harness used ioctl + signal directly).

## Architecture recommendation (for P1/P2)

- Modules: `api/client` (one-request-per-connection NDJSON; reconnect per
  call; envelope + error handling), `terminal/renderer` (cell grid + VT
  decoding; the PTY itself is server-side — the client renders what
  `pane.read`/streaming returns), `ui` (navigation/state/input), `keymaps` +
  `config` (config.toml parity), plus `client.patch` feature parity
  (machine-grouped sidebar, agent icons, status labels).
- Keep the Rust server pinned at 0.9.5 + `client.patch` as the parity
  baseline; venule replaces the client only.

## Residual blockers

- **P0: none.** Both probes passed with evidence.
- Carried into P2 design: real-terminal SIGWINCH path, Unicode/TOML
  verification, concurrent polling strategy.
- Pre-alpha caveat: Blood 0.0.25 API drift is real (`let mut` removed
  mid-project); pin the toolchain and rerun the probes on upgrade.