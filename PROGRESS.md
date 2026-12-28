# venule — Phase 0 results

## Status: PASSED (both probes), 2026-12-27

Supersedes the earlier "Not implemented / not passed" sections, which described
an interrupted first worker run. This document records verified results only.


## P2 status — client runtime implemented and proven, 2026-12-27

The Blood client runtime (`client/`) is implemented; ACCEPTANCE rows 1–5 are
proven against the live server (see ACCEPTANCE.md "P2 evidence" and
`evidence/`). The client is read-only (pane.list + pane.read), so the
preservation rule is verified by before/after inventory: 8 panes, identical
pane_id sets, focus preserved (w9:p1Q), zero leaks.

Modules delivered (per ARCHITECTURE.md):

- `client/api.blood` — api/client: connect→send→recv→close per call (the
  herdr-probe api() pattern verbatim), typed `std.json.Cursor` parsing with
  owned-value extraction, envelope + server-error handling.
- `client/host_term.c` + `client/host.blood` — host/terminal: raw mode
  (tcgetattr/cfmakeraw/tcsetattr + restore), SIGWINCH resize flag,
  non-blocking key poll, TIOCGWINSZ size query, unbuffered writes. Adapted
  from terminal-probe's pty_probe.c WITHOUT the inner PTY/shell (the server
  holds the real PTYs; venule renders server pane screens to the host tty).
- `client/render.blood` — renderer: bordered cell grid from pane.read
  (top border + title, side-bordered content rows, bottom border + status
  line). CRLF row separator; best-effort codepoint width (P3 adds
  display-width handling for CJK/emoji).
- `client/main.blood` — attach runtime + minimal ui: pane selection (CLI arg
  pane_id or 1-based index, else the first pane; n/p cycle), 10Hz redraw,
  q/Ctrl+C quit (exit 0), SIGWINCH clear+re-render, alternate screen +
  defer-based cleanup on every exit path. No sidebar/keymaps/config yet (P3).
- `client/term_check.blood` — dev harness main proving raw mode + quit key +
  resize flag under a PTY (step-b verification).

New Blood 0.0.25 gaps found and worked around:

- C-style octal escapes do not parse (`"\033"` is NUL + "33"); use `"\x1b"`.
- Package file names must match the namespace's last segment
  (`term_check.blood` <-> `client.term_check`), else "expected exactly one
  build entry".
- `std.json.Cursor` borrows its response buffer: parse-and-extract within one
  function scope; never return a Cursor across a function boundary.
- Full-width lines + bare LF hit the terminal's deferred-wrap (LF preserves
  the column), so each line started at the previous line's end column; join
  frame rows with CRLF (verified with a minimal xterm-model emulator).

Tooling (P5 — ported to Blood; the Python originals were deleted after a
byte-identical parity proof, `evidence/harness-parity/`):
`harness/pty_harness.blood` + `harness/ptyrun.blood` + `harness/pty_shim.c`
(staged PTY run: feed keys after render, alarm guard, TIOCSWINSZ+SIGWINCH
resize, `--raw` capture; the C shim covers the forkpty/poll/TIOCSWINSZ
stdlib gaps per the host_term.c pattern) and `harness/render_capture.blood`
+ `harness/vt.blood` (replay raw PTY bytes into cell grids, emit distinct
frames + manifest for readable evidence). Shared CPython-parity helpers
(repr escaping, timestamps, the argparse option model) live in
`harness/pyargs.blood`.

## P3a status — agent sidebar implemented and proven, 2026-12-27

ACCEPTANCE rows 6–8 are proven against the live server. Full details,
the verified workspace↔machine mapping, design choices and the
U+EDEA codepoint-vs-rendered-glyph boundary (P4 gate) live in
`evidence/sidebar-evidence.md`. The client stays read-only (pane.list +
workspace.list + pane.read); preservation verified by before/after
inventory: 8 panes, identical pane_id sets, focus preserved (w9:p1Q),
zero leaks.

Modules delivered (per ARCHITECTURE.md "agent sidebar"):

- `client/sidebar.blood` — the agent sidebar module: workspace grouping
  over the pane list under a machine header; product-icon map (Huginn
  U+EDEA / Pi π / Claude ✳ / Codex U+EFAE / OMP / unknown U+F120);
  README status-label table (working/blocked/input/done/idle/unknown +
  stale override); client.patch title chain (session title → pane label
  → terminal title with the "π - " Pi-only strip → workspace label);
  compact-row renderer with ANSI status colors and a ">" selection
  marker (text-capture stand-in for herdr's background highlight);
  5 fixture tests (label/icon/title/grouping/geometry).
- `client/api.blood` — PaneRef extended with workspace_id / agent /
  display_agent / title / label / agent_status and the
  agent_profile/needs_input tokens; new workspace_list().
- `client/host_term.c` + `client/host.blood` — venule_term_host
  (gethostname): the machine-label derivation.
- `client/main.blood` — `--sidebar` startup mode + `s` view toggle;
  sidebar/grid render dispatch sharing one selection (n/p cycling
  updates the sidebar marker — proven in the captures).

Verified mapping (herdr-src + live API): machine = client-side endpoint
concept (`local_endpoint()` labels it "Local"; WorkspaceInfo carries no
machine field). All panes on the single local server map to one machine;
the label is derived from gethostname (== `hostname` == the host in the
panes' terminal titles). workspace.list labels are the sub-group headers.
No workspace→machine table was hardcoded because the API exposes none.

New Blood 0.0.25 notes (worked around; no blocking gaps):

- lint `unwired_export` for pub test-only helpers → mark them `priv fn`;
  `needless_clone` advice when passing a field view to a read-borrow
  parameter → drop the clone.
- `str.chars()` elements do not push into `Vec<u32>` (type mismatch);
  compare against string literals + byte-length assertions instead.
- read parameters moved into owned results are rejected one per check
  pass; `.clone()` each parameter return until clean.

`blood check` / `blood test` (6/6) / `blood lint` (exit 0; two
advice-level items accepted as intentional parity mirrors — see
`evidence/sidebar-evidence.md`) / `blood build` all pass.

## P3b status — ALL rows proven (P3 complete), 2026-12-27

ACCEPTANCE row 10 (config.toml parsing parity) is proven: `client/config.blood`
is a minimal Blood TOML parser scoped to the client-relevant subset (the
inventory comes from herdr-src `src/config/model.rs` + `src/config/keybinds.rs`
and the canonical config) — Blood 0.0.25 has no TOML API, so this parser is
the documented workaround. Honored subset: comments, `[a.b]` / `[[a.b]]`
headers, bare/dotted keys, basic strings with `\" \\ \n \t \r` escapes,
literal strings, bools, i64 ints, single- AND multi-line string arrays and
string matrices. Refused (parse errors with line numbers): floats, multi-line
strings, inline tables, dates, mixed arrays, non-string elements, other
escapes, quoted segments. Boundary: duplicate keys tolerated (first wins);
generic multi-element `[[x]]` tables merge; only `[[keys.command]]` is
assembled into structure. `client/config_dump.blood` parses the LIVE
canonical config (22 entries, 1 command bind, 10 keybind overrides) —
`evidence/config-dump.txt`. `blood test` 11/11 (5 new fixture tests).

New Blood 0.0.25 notes (worked around):

- `s[a..b]` slices and `.trim()` results are `str`, not `view str` —
  `.to_owned()` is refused on them; `.clone()` duplicates.
- `try f() catch { arms }` requires the arms to produce the SUCCESS type T
  (not `Result<T,E>`), and `try` refuses a call whose `fails` row names
  two failure types in that shape — prefer propagating `?` from a `main`
  that declares the `fails` row.
- `std.sys.Stdio`'s output fn is `write_out_or_broken_pipe(bytes) -> bool`
  (the std cheat-sheet's `write_out([u8])` name does not resolve).
- Test blocks wire host layers with `provide { std.sys.SystemStdio }` /
  `std.sys.SystemFs` (the default-layer names), and read parameters moved
  into owned results need `.clone()` (one refusal per check pass).

Row 9 (Ctrl+B key tables) is proven: `client/keymaps.blood` implements the
herdr client prefix-key model — binding-string parsing (herdr
`parse_binding_string` parity incl. `1..9` ranges), a raw-mode key decoder
in the same normalized label space (ctrl/alt/shift folding, ESC-CSI arrows,
`ESC [ Z` → shift+tab per herdr-src `src/input/parse.rs`, UTF-8), the
herdr default table with config overrides under herdr's user-before-default
conflict rule, and the documented venule action mapping (flat pane-list
approximation; navigate mode out of scope). `client/main.blood` gained the
prefix state machine (configured prefix key → indicator → command key;
unbound/recognized-not-implemented reports; live config reload on
prefix+r) plus the new_tab/close_tab API bindings with snapshot refresh.
Capture: `evidence/keymap-session.log` + `evidence/frames/keymap-01..21`
(exit 0): config note, PREFIX indicator, prefix+n/p cycling, prefix+b
sidebar toggle both ways, "no venule action: zoom", "prefix cancelled",
"created tab w9:tY (unfocused)" [2/9], "selected [9/9] w9:p4J",
"closed w9:tY" [8/8]. Preservation: 8 panes before/after, identical sets,
focus preserved (w9:p1Q), zero leaks. `blood test` 18/18 (5 new keymap
fixtures + the row-11 live tab lifecycle test + json_escape fixture).

Row 11 (custom tab naming) is proven: the herdr default rename_tab binding
(prefix+shift+t) enters an inline rename prompt in client.main; printable
keys build the label (bs/ctrl+h delete a codepoint, esc cancels), enter
commits via `tab.rename {tab_id, label}` — params verified live via
`herdr api schema --json` (TabRenameParams requires both fields) — on the
selected pane's tab. Capture `evidence/rename-session.log` +
`evidence/frames/rename-01..06` (exit 0): prompt → "renamed w9:t12 ->
venule-tui-renamed"; the server label verified independently (`herdr tab
get`), scratch closed and verified gone, 8 panes before/after with
identical sets and focus preserved. The API-level lifecycle (scratch
focus:false → rename → verified → closed → gone) is also a `blood test`
(18/18). Automatic-rename plugin boundary (documented): Lucas's
automatic-rename.sh is the herdr plugin system's server-side bash policy
(NAME_TABS=1 et al.); venule runs no plugin host, its parity scope is the
manual rename binding + API, and the plugin was NOT reimplemented.

Row 12 (picker binding) is proven: the LIVE config's omni command binding
(`prefix+g` → herdr-omni picker shell command) resolves to the internal
Picker action; the picker opens listing every pane, printable keys filter
(case-insensitive substring over pane_id/tab_id/title/label/agent),
up/down move the cursor, enter selects, esc cancels. Rendering is a
dedicated picker view (`client/render.blood` picker_frame) — herdr's omni
is a server-side fuzzy overlay; venule's read-only parity scope is the
substring filter + selection (documented divergence). Scripted selection
log: `evidence/picker-selection-log.md` + `evidence/picker-session.log` +
`evidence/frames/picker-01..07` (exit 0): PREFIX → omni with all 8 panes
→ filter "p4" narrows to 3 → down → enter → grid `[7/8] w9:p43` with
"selected w9:p43 (omni)". Preservation: 8 panes before/after, identical
sets, focus preserved; the picker is read-only. `blood test` 21/21
(3 new picker fixtures), lint 0 warnings. P3b is complete: rows 9–12 all
proven, so P3 (parity, rows 6–12) is DONE.

## P4 status — integration proof + preservation audit complete, tag-ready, 2026-12-27

Integration receipt: ONE staged PTY harness session against the LIVE server
(0.9.5, never restarted) exercised the full feature surface in sequence,
exit 0. Evidence under `evidence/integration/` (session log + raw,
frames integration-01..26 + manifest, tab.list/pane.list before/after,
fresh config dump, preservation-audit.md). Feature-by-feature:

- Config load: `blood run client.config_dump` re-run vs the LIVE
  ~/.config/herdr/config.toml — exit 0, byte-identical to the committed
  row-10 evidence (`config-dump-fresh.txt` == `config-dump.txt`); the
  session's status frames carry the same startup note (10 keybind
  overrides from the live path).
- Attach (grid render): bordered live-pane grid + status line
  (integration-01..02).
- n/p cycling: [1/8]→[2/8]→[3/8]→[2/8] (integration-03..05).
- s sidebar toggle: machine header (lucas-macbook-pro), workspace
  sub-headers, icon column, status labels; selection moves with n in the
  sidebar and back to the grid (integration-06..10).
- Ctrl+B prefix operations: prefix+n navigation → [4/8]
  (integration-11..12); prefix+c creates tab w9:t1A unfocused → [4/9]
  (integration-13..14); prefix+shift+x closes it → [8/8]
  (integration-21..22). Two tab commands + one navigation, as required.
- Picker (prefix+g → the live config's omni command binding): opens
  listing all panes, filter "p4" narrows to 3, down moves the cursor,
  enter selects w9:p43 → grid [7/8] with "selected w9:p43 (omni)"
  (integration-23..26).
- Tab rename on the scratch tab: focus:false (prefix+c) → prefix+shift+t
  prompt → "venule-integration-rename" committed via tab.rename →
  closed (prefix+shift+x) → verified gone in the after inventory
  (w9:t1A absent; pane count back to 8). The status note renders
  truncated ("...venule-integration-ren") — render.blood caps the
  status-line note at 40 chars for display; the prompt frames show the
  full label and the commit uses the same in-memory label.
- Quit: q → exit 0, alternate-screen restore emitted.

Preservation audit (`evidence/integration/preservation-audit.md`): all
six historical pane-list pairs (P2 attach, P3a sidebar, P3b keymap/
rename/picker, P4 integration) verified against their before-states —
identical 8-pane sets, focus preserved (w9:p1Q), zero leaks; every
historical before-file matches the session-start set. The live server
matches the session-start state after the run: 8 panes, 2 tabs (EcoRay +
Personal), focus w9:p1Q, zero scratch leaks. The server was never
restarted; no pane killed/resized/refocused.

Test suite: `blood test` 23/23 (21 carried + 2 new P4 integration
smoke tests: live-config parse canary in config.blood, envelope-
parsing fixtures in api.blood). `blood check` clean; `blood lint` exit 0
with the two pre-existing advice-level sidebar items (intentional
parity mirrors, documented in `evidence/sidebar-evidence.md`).

Known divergences (documented, intentional — not parity failures):

- The picker is a case-insensitive SUBSTRING filter over pane fields,
  not herdr's server-side fuzzy omni (row-12 boundary: venule runs no
  plugin host).
- The automatic-rename plugin (NAME_TABS policy) is server-side herdr
  behavior and was NOT ported; it keeps applying to the herdr server
  regardless of the client (row-11 boundary).
- CJK/emoji display width is codepoint-best-effort (carried since P2;
  also affects sidebar title truncation).
- Status-line notes are display-truncated at 40 chars (render.blood);
  committed data is never truncated.

Tag readiness: clean rebuild from scratch (built binaries removed,
`blood build`), exit-0 smoke re-run, no secrets and no `.refs/`
leakage in tracked files (`.refs/` gitignored; verified via
`git ls-files`). Gate: Lucas's visual acceptance of the running TUI.
Tag (applied on the acceptance commit; renamed from `v0.1.0` to
`v2026.0.0-beta` on 2026-12-28):

```
git tag -a v2026.0.0-beta -m "venule v2026.0.0-beta — Blood herdr client parity (all 12 acceptance rows proven against the live server)"
```

## Toolchain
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
- **P2: none.** Runtime implemented and proven (see P2 status above). The
  real-terminal SIGWINCH path and the polling strategy (10Hz redraw) are
  verified; the client is read-only and the preservation rule is proven.
- Carried into P4: display-width handling for CJK/emoji (codepoint-width
  best-effort today; also affects sidebar title truncation) and Unicode
  edge cases. Delivered since this note: TOML parsing (row 10), keymaps +
  config (rows 9, 11, 12) in P3b; the agent sidebar (rows 6–8) in P3a.
- Pre-alpha caveat: Blood 0.0.25 API drift is real (`let mut` removed
  mid-project); pin the toolchain and rerun the probes on upgrade.
## P5 status — harness tools ported to Blood; Python removed from the repo, 2026-12-28

Mission: "there is way too much python in the codebase most should be
blood". The only Python was the two harness tools (368 lines); both are
now Blood with byte-identical parity proofs, and the .py files are
deleted. Tracked sources: 0 `.py`, 20 `.blood`.

Delivered (each verified before the next):

1. `harness/render_capture.blood` + `harness/vt.blood` — pure-Blood
   xterm-model emulator, same CLI contract (--raw required, --rows 40,
   --cols 120, --out, --prefix frame). No C needed (string/array logic
   only). Shared CPython-parity helpers (repr escaping, [%7.3f]
   timestamps, the argparse option model) in `harness/pyargs.blood`.
2. Renderer parity (`evidence/harness-parity/renderer-parity*`): the
   Python and Blood renderers on both committed evidence streams
   (attach-session.raw; integration/integration-session.raw) produce
   byte-identical frames — `diff -r` exit 0, sha256 lists match (6 and
   27 files per side); the Python side also matches the committed
   evidence/frames bit-for-bit.
3. `harness/pty_harness.blood` + `harness/ptyrun.blood` +
   `harness/pty_shim.c` — same CLI contract (--rows 24, --cols 80,
   --timeout 20, --log /dev/stderr, --raw, --at SECS:kind:args
   key/resize/sigwinch, REMAINDER cmd). The C shim covers
   forkpty/poll/TIOCSWINSZ per the client host_term.c / terminal-probe
   pty_probe.c pattern (the "Blood gaps" stdlib note); scheduling,
   logging and raw-writing logic is in Blood. The built binaries are
   tracked like client/client (harness/pty_harness,
   harness/render_capture).
4. Harness parity (`evidence/harness-parity/harness-parity*`): the same
   --at sequence against ./client under BOTH harnesses — exit codes
   0==0; structural log lines identical under timestamp normalization;
   raw captures byte-identical (162,977 B); replayed manifests and all
   7 frames byte-identical; the timeout path (ALARM → SIGKILL → 137 →
   exit 124) and the bad-resize-payload path (exit 1) identical; a
   SIGWINCH trap test identical.
5. Python tools deleted (d7e2828); every python3 reference in
   ACCEPTANCE.md / PROGRESS.md / README.md / evidence/*.md updated to
   the Blood equivalents (historical capture-time references annotated,
   not rewritten; the sidebar icon-count check ported to LC_ALL=C grep
   byte patterns, verified equal to the Python count(): 3 and 5).
   v0.1.0 references replaced with v2026.0.0-beta.
6. `.gitattributes` maps `*.blood linguist-language=Blood` (c96b074).
   Language-bar result at completion: GitHub's linguist cache still
   served the pre-deletion analysis ({"Python":11670,"C":5703}); the
   source is confirmed python-free (0 tracked .py, 20 .blood) and the
   bar flips to Blood-dominant within ~an hour of the push once GitHub
   re-parses. Recheck: `gh api repos/lucasfth/venule/languages`.

New Blood 0.0.25 / macOS findings from the port (worked around):

- macOS ptmx: TIOCSWINSZ on the master is ENOTTY until the slave has
  been opened once. The harness sets the size post-fork (the Python
  tool's ordering); the shim's pre-fork set is best-effort only.
- `sigfillset` + `sigprocmask(SIG_SETMASK)` BLOCKS every signal (mask
  bits are the blocked set); the unblock-all idiom is `sigfillset` +
  `SIG_UNBLOCK`. The shim's child normalization uses it — with
  SIG_SETMASK the client never saw SIGWINCH and resize events were
  silently lost.
- The "no sleep/time API in the std card" note above is stale for
  0.0.25: `std.time.Timer`/`std.sys.Clock` (monotonic ns), `Clock.sleep`,
  `std.sys.Fs.open` + `OpenHow.Append/Truncate`,
  `std.text.from_utf8_lossy`/`is_alphabetic`/`decode_char`,
  `std.os.into_raw` (Fd → i32), array literals and hex literals all
  exist and are used by the harness package.
- qv2 build entries: `blood run <pkg>.<module>` selects every decl in
  that module's namespace, so an entry module must hold exactly one
  top-level decl (the client config_dump/term_check pattern). The
  harness logic therefore lives in support modules (vt.blood,
  ptyrun.blood, pyargs.blood) with single-main entry modules.

Guardrails re-verified after every change: client `blood test` 23/23,
`blood check` ok, `blood lint` exit 0 (the two documented advice items);
harness `blood test` 16/16, check ok, lint 0 findings; bare + --sidebar
smokes exit 0 under the new Blood harness; the live server untouched —
8 panes before/after, identical pane_id sets, focus preserved (w9:p1Q),
zero leaks, never restarted.

Pushed SHAs (built on top of the rewritten main; no history rewrite):
4e2b337 (renderer + parity proof), 6f0e5cc (pty harness + parity
proof), d7e2828 (python removal + docs), c96b074 (.gitattributes).
Tag/release: v2026.0.0-beta — the supervisor cut the GitHub Release
(pre-release, arm64 asset) on c96b074.

## P6a status — interactive INPUT parity implemented and proven, 2026-12-29

Mission: venule P6a — interactive INPUT parity. venule VIEWed/navigated/
managed panes but could not TYPE into them; the real herdr client streams
pane input as ClientPaneInputEvent over a persistent connection. P6a closes
the gap over venule's existing per-request NDJSON model (no streaming
protocol reimplementation, per the task decision).

Design + grounding: `DESIGN-p6a-input-parity.md` (repo root). It records the
real client's dispatch (`route_key_press`, herdr-src src/client/shell/
input.rs:610), the wire shapes (ClientPaneInputEvent / ClientKeyCode /
ClientKeyKind, src/protocol/wire.rs:58-186), the exact NDJSON param shapes
(PaneSendTextParams {pane_id, text} / PaneSendKeysParams {pane_id, keys},
src/api/schema/panes.rs:326-345), the send_keys token vocabulary (verified
live against 0.9.5), and the deferred gaps.

Implementation (3 files, existing behavior preserved):

- `client/keymaps.blood` — `decode_keys` gains the legacy special sequences
  (home/end/pageup/pagedown/insert/delete, F1-F12, ctrl+misc bytes 28-31 ->
  concrete labels) mirroring herdr-src src/input/parse.rs; new
  `pane_input_for(label) -> PaneInput` maps every non-herdr key to
  `Text` (pane.send_text), `Keys` (pane.send_keys) or `None` (reported).
- `client/api.blood` — `pane_send_text` / `pane_send_keys` over the existing
  one-request-per-connection `call()` pattern; `json_escape` now escapes raw
  control bytes as \u00XX (needed for the raw-VT fallback payloads).
- `client/main.blood` — the key loop's terminal branch: every key that is not
  herdr-owned (prefix mode, prefix bindings, legacy q/Ctrl+C/n/p/s aliases)
  forwards to the SELECTED pane. Poll tick 100ms -> 33ms (~30Hz redraw) for
  instant echoes; note TTLs decrement every 3rd tick to preserve wall-clock
  durations. The server focus is never touched (explicit pane_id on every
  call), so the preservation rule holds structurally.

Dispatch semantics (DESIGN §4): printable single codepoints go via
pane.send_text; named/special keys in herdr's parse_key_combo vocabulary go
via pane.send_keys (identity tokens; nul -> ctrl+space); modifier chords
forward by construction; home/end/pageup/pagedown/insert/delete are NOT in
the 0.9.5 send_keys vocabulary (live invalid_key) and ride raw xterm VT
sequences through pane.send_text (DECSET 2004 caveat documented). Unmappable
labels report "no pane input: <label>" — never silently swallowed.

Proof (STEP 3, `evidence/parity/parity.md`): two Blood PTY harness runs
against the live server, scripted scratch only (focus:false tab w9:t2B /
pane w9:p5Z). Run 1 fed `echo hello-1798450017\r` then `abc` + left + left +
`X` + `\r`: the rendered frame shows the command's OUTPUT and the cursor-
moved `aXbc` + `zsh: command not found: aXbc` — proving key -> send_text /
send_keys -> pane PTY -> pane.read -> render for both text and special keys.
API-level pane.read double-check matches. Run 2 (alias regression): n/p
cycle and q quit unchanged. Zero client error notes during run 1.

Preservation audit: before/after pane+tab inventories byte-identical — 8
panes, focus w9:p1Q, 2 tabs, scratch closed and verified gone, zero leaks,
server never restarted.

Test suite: `blood test` 27/27 (23 carried + 2 new keymap tests: extended
legacy-special decode + pane_input_for mapping; + 2 new api tests: json_escape
control bytes + live pane-input lifecycle with the vocabulary-gap probe). The
two live tests now assert identity-based preservation (every pre-existing
tab/pane id survives) instead of exact counts — they can run concurrently
without racing. `blood check` ok; `blood lint` exit 0 (the two documented
advice items); `blood build` ok. Harness untouched: `blood test` 16/16,
lint 0 findings.

Deferred gaps (DESIGN §5, documented not implemented): mouse, paste
(bracketed), composition/IME, graphics, out-of-vocabulary keys over the wire
(they ride the send_text fallback), modified arrow/function chords (CSI
parameter decode), kitty-protocol fidelity (Repeat/Release, shifted_codepoint).

Known harness/client size quirk (pre-existing, not a P6a regression): the
client's startup size query races the harness's post-fork TIOCSWINSZ and the
macOS slave reports 0x0 until a resize lands (documented quirk #1 in
evidence/harness-parity/; verified directly). The client rendered at its
24x80 fallback; the input proof is size-independent. The Python original
behaved identically (P5 parity was byte-identical at 24x80 defaults).
behaved identically (P5 parity was byte-identical at 24x80 defaults).

## P6b status — COPY MODE parity implemented and proven, 2026-12-29

Mission: venule P6b — COPY MODE parity (scrollback navigation + selection +
copy). P6a made venule type into panes; P6b lets Lucas scroll back through
and copy pane/agent output — the next highest-value gap for the agent
workflow.

Design + grounding: `DESIGN-p6b-copy-mode.md` (repo root). It records herdr's
copy mode (entry binding `prefix+[` default, the navigation/selection keymap,
the visual anchor→cursor selection model, and the pbcopy-first / OSC-52-
fallback clipboard order from herdr-src src/selection.rs:355-373), the
ReadSource semantics (`recent` = the trailing N of scrollback + screen,
server-capped at 1000 — herdr-src src/app/api_helpers.rs:112-137), and the
venule dispatch design.

Implementation (5 files, existing behavior preserved):

- `client/keymaps.blood` — new `VenuleAction::CopyMode`; the `copy_mode`
  field (herdr default `prefix+[`) now maps to it (was Recognized).
- `client/api.blood` — `pane_read_recent(pane_id, lines)` over the existing
  one-request-per-connection `call()` pattern (source=recent, capped 1000).
- `client/clipboard.blood` (new) — `base64_encode`, `osc52_sequence` (herdr's
  BEL format), and `pbcopy` via `std.sys.Process` (`spawn_stdin`). herdr's
  local-macOS order: platform tool first, OSC 52 fallback.
- `client/render.blood` — `copy_frame` (bordered scrollback view with COPY
  chrome, cursor gutter, reverse-video selection, position/selection status)
  plus pure `order_selection` / `selection_text` / `selection_counts`.
- `client/main.blood` — a copy-mode key router (herdr parity: arrows + vi
  hjkl, PageUp/Down + ctrl-b/f/u/d, g/G, 0/$/^/home/end, v/space + V
  selection, y/enter copy, q/esc exit) over a source=recent snapshot taken
  at entry; a copy-mode render branch; `std.sys.SystemProcess` wired in.

Dispatch semantics: inside copy mode EVERY key is consumed by the copy
router before the picker/rename/prefix/legacy/passthrough branches (herdr's
route_copy_mode_key sees all keys). The selection is the ordered anchor→
cursor range (herdr sync_copy_selection); moving the cursor extends it. Copy
writes each selected row + \n to the clipboard via pbcopy, falling back to
OSC 52, then exits to the live view with a `yanked N lines` / `copied N chars`
note.

Proof (STEP 3, `evidence/copy-mode/copy-mode.md`): one Blood PTY harness run
against the live server, scripted scratch only (focus:false tab w9:t20 / pane
w9:p6M, seeded over the NDJSON socket with `seq 1 300 | sed s/^/VLINE-/`).
Fed ctrl+b [ (enter copy mode), G, pageup×3, V, j, j, y, q. Frames show the
scrollback view (VLINE-220..241, above the live screen's 278..299), the 3-row
selection (`r242-244 3L sel`), and the post-copy live view (`yanked 3 lines`);
`pbpaste` equals `VLINE-241\nVLINE-242\nVLINE-243\n`. The raw capture carries
198 `\x1b[7m`/`\x1b[27m` pairs (the reverse-video highlighting; the harness
vt model is codepoint-only). Seeding went through the socket, not by typing,
because venule's legacy aliases consume bare q/n/p/s before pass-through.

Preservation audit: before/after pane+tab inventories identical — 8 panes,
focus w9:p1Q, 2 tabs, scratch closed and verified gone, zero leaks, server
never restarted. Copy mode is read-only over the server (pane.read); the only
mutation is the clipboard write on y (the same side effect herdr's copy has).

Test suite: `blood test` 35/35 (27 carried + 8 new: 3 clipboard, 1 api
pane_read_recent, 4 render). `blood check` ok; `blood lint` exit 0 (three
advice items: the two pre-existing sidebar ones plus a new bool_param_flag on
order_selection); `blood build` ok. The two pre-existing live lifecycle tests
were made scratch-aware — their concurrent `before` snapshots could capture
the other test's venule-* scratch tab (a pre-existing race the third
concurrent live test widened); they now exclude venule-* scratch from the
identity preservation check. Harness untouched: `blood test` 16/16.

Deferred gaps (DESIGN, documented not implemented): search-in-copy-mode
(/ ? n N — herdr searches server-side over the full history), word/paragraph
motion (w b e W B E { } — herdr delegates to pane.copy_motion), block
selection (herdr has none), mouse, and live scrollback updates during copy
mode (venule snapshots at entry; herdr live-updates via content_revision).

## P6c status — KEY DISPATCH parity implemented and proven, 2026-12-30

Mission: venule P6c — KEY DISPATCH parity, the foundational fix the P6b worker
flagged. venule's P2 design hardcoded bare q/n/p/s as direct aliases (quit /
next-pane / prev-pane / sidebar), so they were intercepted BEFORE the P6a
pass-through. Real herdr with Lucas's config (ZERO `[[keys.command]]` direct
bindings) routes every non-binding, non-prefix key to the focused pane — so
bare q/n/p/s (and every other unbound key) type into the pane. P6c closes
that gap for the stated 1-to-1 parity goal.

Design + grounding: `DESIGN-p6c-dispatch.md` (repo root). It records herdr's
`route_key_press` dispatch order (src/client/shell/input.rs:610-739: direct
config bindings → prefix-key entry → pane pass-through; prefix mode consumes
the next key, drops unmatched, cancels on Esc, and a second prefix press
sends the literal prefix to the pane), herdr's default keybinding model
(src/config/model.rs:1122-1184 — every default is prefix-scoped; there are
NO default direct bindings, and herdr actively rejects an unmodified
printable direct binding as "unsafe" with a diagnostic,
keybinds.rs:1110-1119), and the grounded client-exit path (detach →
ClientMessage::Detach → clean exit, actions.rs:10 + client/mod.rs:951).

Implementation (4 client files + docs):

- `client/keymaps.blood` — new `find_direct_action` (terminal-mode direct-
  binding lookup with herdr's two exclusions: navigate_* fields stay inert —
  herdr's navigate registry only fires in Navigate mode, and the prefix
  combo is reserved). New `unsafe_direct` predicate applied at all three
  `build_table` sites (user overrides, `[[keys.command]]`, defaults): a
  direct binding on an unmodified printable label of a non-navigate field is
  dropped, matching herdr's "unsafe direct keybinding" rule. +1 unit test.
- `client/main.blood` — the key loop now routes in herdr's order: overlays
  (picker/rename) → prefix mode → copy mode → terminal-mode dispatch
  (direct config bindings → prefix-key entry → pane pass-through). The
  legacy P2 aliases (q/Ctrl+C/n/p/s) are REMOVED — those keys now type into
  the pane. Prefix-mode commands and direct-binding actions share one
  dispatch match. The pass-through is extracted into `forward_label`, shared
  with herdr's double-prefix send (a second prefix press exits prefix mode
  and forwards the literal prefix to the pane, input.rs:694-698). From copy
  mode the prefix enters prefix mode with copy state retained (input.rs:
  724-737).
- `client/render.blood` + `client/sidebar.blood` — the stale `q:quit n/p`
  status hint becomes `ctrl+b:commands`.
- `README.md` + `ACCEPTANCE.md` — the alias documentation updated.

Proof (STEP 3, `evidence/dispatch/dispatch.md`): one Blood PTY harness run
against the live server, scripted scratch only (focus:false tab w9:t3F / pane
w9:p73). Typed `echo qsnap queen print` + enter, then bare n/p/s/q, then
prefix commands. frames 04-10 show the command line AND its output `qsnap
queen print` — q, s, n and p ALL reached the pane (the old loop would have
died at the `q` in "qsnap"). frames 11-12 show `npsq` sitting on the zsh
prompt with the selection still `[9/9]` (the old n/p would have cycled it).
Prefix commands re-proven in the same run: prefix+b sidebar toggle and back
(frames 13-15), prefix+[ copy mode over the scrollback + bare q exit
(frames 17-18), prefix+x → "no venule action: close_pane" (frame 20),
prefix+q → "prefix+q: unbound" (Lucas's config binds detach to prefix+d,
frame 22), and the run exited 0 via prefix+d — the config-driven detach,
herdr's grounded client-exit path.

Preservation audit: before/mid/after pane inventories — 8 panes before and
after, identical pane_id sets, focus w9:p1Q throughout, both scratch tabs
(w9:t3C, w9:t3F) closed and verified gone, zero leaks, server never
restarted (herdr-core up 47 days). The pass-through carries an explicit
pane_id on every call, so the preservation rule holds structurally.

Test suite: `blood test` 37/37 (36 carried + 1 new P6c keymaps test).
`blood check` ok; `blood lint` exit 0 (the three pre-existing advice items
on render/sidebar); `blood build` ok. Harness untouched: `blood test` 16/16.

Deferred gaps (DESIGN §3.4 + evidence, documented not implemented): the
double-prefix send and the copy-mode prefix nesting are implemented but not
frame-provable in this run (a literal ctrl+b into an idle zsh prompt is a
backward-char on an empty line — no visible frame change); herdr's
modifier-only key drop and retained-selection copy have no venule analogue
(raw-mode decoder delivers neither); direct config bindings firing is
covered by the unit test, and Lucas's live config has zero direct bindings
so nothing fires by default — exactly herdr's behavior.

## P6d status — SEARCH parity implemented and proven, 2026-12-28

Mission: venule P6d — SEARCH parity. Closes the gap the P6b worker deferred
("/ ? n N search", DESIGN-p6b-copy-mode.md "Deferred" list): Lucas needs to
find text (errors, paths, tokens) in pane output/scrollback.

Grounding (`.refs/herdr-src` rev 2ecf19a9, v0.9.5, read-only; recorded in
`DESIGN-p6d-search.md`): herdr's search is COPY MODE ONLY — `/` and `?` are
hardcoded commands in `route_copy_mode_key` (src/client/shell/copy_mode.rs:
229-232), there is no search field in the config model, no search binding in
the Terminal-mode dispatch arm, and ZERO search content in
src/protocol/wire.rs (search is the `pane.copy_search` API-schema method,
src/api/schema.rs:178). There is no live/in-pane search in herdr's Terminal
mode, so venule's scope is copy mode only — matching herdr, not inventing.

Herdr's search semantics (all reproduced, DESIGN §1.3-§1.8): literal
substring (the query is regex-escaped); case-insensitive UNLESS the query
contains an uppercase char; strict point-wise origins (forward: first match
START after the origin; backward: last match END before it); wrap-around
(forward → match 0, backward → the last match); a centered ≤1024-match
window with the EXACT total; n repeats in the last direction, N flipped —
repeats origin at the current match's END/START iff the cursor sits on it;
the prompt is a fresh editor per open (enter submits, empty query is a
no-op, esc closes the prompt only); Esc in copy mode clears selection AND
search state together (staying in copy mode) or exits when neither exists;
the cursor jumps to the match and the view reveals it; two-tier highlight
(non-current: surface1 bg; current: accent bg + bold); the mode bar shows
the `i/N` match count (or `0/0`); `y`/Enter with no selection but a current
match copies THE MATCH (exit_copy_mode(true) fallback, copy_mode.rs:818-831).

Venule design (DESIGN §2): the search runs CLIENT-SIDE over the P6b
snapshot (≤1000 lines from pane.read source=recent) — herdr's server-side
coordinates (absolute rows + content_revision) have no venule analogue, and
P6b already established the snapshot model. New module `client/search.blood`
reproduces herdr's algorithm exactly (literal match, uppercase rule, strict
origins, wrap, centered window, exact total) with fixture tests;
`client/main.blood` gains the prompt state machine + `/ ? n N` routing +
the esc-clear chain + the y-match fallback inside the existing copy branch
(P6a/P6b/P6c dispatch untouched); `client/render.blood` renders the prompt
line, the `i/N` / `not found` status segment, herdr's dynamic exit hint,
and the two-tier highlight (basic SGR approximation: `\x1b[43m`/`\x1b[49m`
non-current, `\x1b[1;43m`/`\x1b[22;49m` current — documented divergence
from herdr's palette; per-cell priority mirrors herdr's compositing order:
current match > selection > non-current match). Documented divergences:
ASCII-only uppercase detection (herdr is Unicode-aware); physical snapshot
lines vs herdr's logical soft-wrapped lines; the ≤1000-line scope;
"not found" wording vs herdr's `0/0`; synchronous search (no deferral
queue — herdr's exists for the async server round-trip). One consistency
fix carried by the restructure: the characterwise selection highlight's
last column now matches the copied text (P6b rendered ac..cc-1 while
selection_text slices ac..=cc).

Proof (STEP 3, `evidence/search/search.md`): one Blood PTY harness run
against the live server, scripted scratch only (focus:false tab w9:t3Y /
pane w9:p7J), exit 0. The seeded snapshot carries 6 SNIPER-ALPHA matches
at known codepoint columns. Proven in-run: the `/` and `?` prompts with
herdr's footer text (frames 06-07, 25-26); the first hit jumps the cursor
to the match row with `SNIPER 1/6` + the dynamic `esc:clear` hint (frame
08); n/N cycle 1/6→2/6→3/6→2/6 (frames 09-11) and across rows 4/6→5/6→6/6
with the view jumping (frames 18-23); forward WRAP to 1/6 (frame 24);
backward WRAP to 6/6 (frame 27); `NOMATCHXYZ not found` with the cursor
unmoved (frame 30); Esc clears the search state and stays in copy mode
(frame 31); `y` copies the current match — pbpaste = `SNIPER-ALPHA\n`
(frame 12 note `yanked search match`); fresh search state on re-entry
(frame 14). Highlighting is byte-verified in the raw capture (246
`\x1b[43m…\x1b[49m` + 291 `\x1b[1;43m…\x1b[22;49m` segments, every one
wrapping the matched text — the harness vt model is codepoint-only, the
P6b evidence pattern).

Preservation audit: before/after pane inventories — 8 panes before and
after, identical pane_id sets, focus w9:p1Q throughout, scratch tab w9:t3Y
closed and verified gone, zero leaks, server never restarted (herdr-core
pid 1672 up 48 days). Every API call carries an explicit pane_id.

Test suite: `blood test` 50/50 (37 carried + 10 new client.search fixture
tests + 3 new copy-frame search tests). `blood check` ok; `blood lint`
exit 0 (the three pre-existing advice items + one new bool_param_flag
advice on client.search.search_window — its forward/has_prev bools mirror
herdr's own search_window parameters); `blood build` ok. Harness untouched:
`blood test` 16/16.

Deferred gaps (documented, not implemented): mouse; the search prompt's
arrow/ctrl-u/ctrl-k editor keys (herdr's TextEditor offers them; venule's
label space delivers printable/bs/enter/esc); word/paragraph motion
(w b e W B E { } — still deferred from P6b, server-delegated
pane.copy_motion); block selection (herdr has none); the full-history
search scope (venule searches the ≤1000-line snapshot — herdr searches the
full retained history server-side).

## P6e status — PANE LAYOUT parity implemented and proven, 2026-12-28

ACCEPTANCE row 13 (pane layout management) is proven against the live
server. Full details, herdr's binding/param grounding, the run-1 anomaly +
restoration record and the deferred gaps live in
`evidence/pane-layout/pane-layout.md` and `DESIGN-p6e-pane-layout.md`.

venule now drives herdr's pane management over the API with herdr's own
bindings and TUI params (DESIGN-p6e §3):

- `client/api.blood` — typed wrappers `pane_split` (workspace+target+
  direction right/down + focus:true — actions.rs:1049-1058), `pane_zoom`
  (mode toggle), `pane_resize` (amount omitted → server default 0.05),
  `pane_swap` (direction form), `pane_focus_direction`, `pane_move_new_tab`
  (NewTab destination, focus:true — herdr CLI parity), `pane_close`,
  `pane_layout_info` (zoomed + rect), priv `pane_focus` (test-only). Param/
  result shapes grounded in api/schema/panes.rs; the P2 envelope pattern and
  the `if ... is .Some(x)` / match-next_elem extraction style unchanged.
- `client/keymaps.blood` — `VenuleAction` gains SplitVertical/
  SplitHorizontal/Zoom/ResizeMode/SwapPane(dir)/FocusPane(dir)/ClosePane/
  MovePane. `focus_pane_*` UPGRADED from the P3b 1-D cycle approximation to
  directional `pane.focus_direction` (herdr parity); the cycle fields keep
  the documented flat-list approximation. `is_resize_exit_key` scans the
  effective table for the resize_mode binding's right-hand label (herdr
  input.rs:1048-1055 exit semantics). pane.move has NO herdr TUI binding
  (KeybindAction lacks MovePane; CLI-only) → venule binds `prefix+m` IFF the
  label is free (config-aware extension, DESIGN §3.2).
- `client/main.blood` — herdr's Resize MODE (input.rs:720-723,
  1042-1070): while active every key is consumed (the prefix key included;
  copy state retained across it), h/j/k/l+arrows `pane.resize`, the
  binding's own label + esc/enter exit. Handlers for split (right/down),
  zoom (state VERIFIED via a follow-up `pane.layout` call), swap,
  focus-direction (no fallback cycle — herdr parity), close, move. Every
  layout change refreshes the pane/workspace snapshots, adjusts the
  selection, notes the server state, and re-renders.

herdr's bindings (grounding, DESIGN §1): split_vertical `prefix+v` (Lucas
override `prefix+|`), split_horizontal `prefix+minus` (override `prefix+-`),
zoom `prefix+z`, resize_mode `prefix+r` (DISABLED in Lucas's config — his
`reload_config="prefix+r"` collides and herdr's own conflict rule
keybinds.rs:1099-1108 keeps the user binding), swap `prefix+shift+h/j/k/l`,
focus `prefix+h/j/k/l`, close `prefix+x`. No TUI move binding exists.

Proof (STEP 3, `evidence/pane-layout/`): one canonical harness run, exit 0,
against scripted scratch only — split (2 panes in the scratch tab), zoom
ON/OFF verified via pane.layout, resize 98x65→88x65→78x65, focus-direction
both ways, swap, move, close, restoration. 36 frames + manifest under
`evidence/pane-layout/frames/`; pane/tab inventories before/mid/after;
preservation: 8 panes before/after, identical pane_id sets, focus restored
to w9:p1Q (scripted pane.focus — the layout ops carry focus:true, herdr
parity), zero leaks, server never restarted (pid 1672, 48 days). A first
run had a digit-key scheduling bug (ops hit Lucas's real tab w9:t1); its
residual deltas (root split ratio 0.5→0.6, a stray typed `9`) were
restored by scripted `layout.set_split_ratio` + `ctrl+u`, and the run-1
artifacts are kept as the anomaly record. The proof config is Lucas's live
config minus the `reload_config` override (so herdr's default resize_mode
binding survives — the same conflict herdr itself resolves).

`blood test` 52/52 client (50 carried + 2 new: the P6e keymap binding test
+ the pane-layout live lifecycle test) + 16/16 harness. `blood check` ok;
`blood lint` exit 0 (the pre-existing advice items only); `blood build` ok.

Deferred gaps (DESIGN §5): mouse drag-resize/drag-split; pane.move --tab /
--new-workspace destinations; layout.set_split_ratio/export/apply and
pane.neighbor/edges as venule actions; herdr's navigate-mode direct h/j/k/l
pane focus; the resize-mode exit via a DIRECT resize_mode binding.

## P6i status — fidelity bundle (parity push): 5/5 items + UG18 implemented and proven, 2026-12-28

Mission: the AUDIT §4 P6i fidelity bundle — five herdr-parity items plus the
UG18 resize-reflow fix and the UG19 copy/search scope. Grounding read from
the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5, protocol
22) and LIVE-probed against the running server (pid 1672, never restarted;
scratch-only mutations). Blood-only tooling (no new Python); `blood
check`/`test`/`lint`/`build` after every step; conventional commits, each
increment pushed. Full grounding + design + divergences: `DESIGN-p6i.md`.

**IMPLEMENTED + PROVEN** (each committed, pushed, and proven under the
Blood PTY harness against the live server; preservation 8=8 panes, identical
pane_id sets, focus preserved, pid 1672 never restarted, zero scratch leaks):

- **Item 1 — CJK/emoji display width** (`e3b711b`): herdr's cell model
  (UAX #11 + UTS #51) — `render.blood` cell()/vis_width, `ansi.blood`
  grapheme-cluster fit_width, `desktop.blood` surface_line blit (skip
  cell_width-1) + cell_width() with the katakana voiced-mark special case,
  `sidebar.blood`/`overlays.blood` measure in cells. 12 new width tests.
- **UG18 — resize reflow** (`5810061`): the client-shell SURFACE LEASE
  (tag 15 `client_shell.surface.set`) — the server's geometry claim runs only
  from that request, never from the hello's surface_active flag. `endpoint.blood`
  boot_id + send_surface_set; `main.blood` lease_boot latch. Proof: server-side
  viewport_rows differential 23 -> 33 across a staged resize (`evidence/p6i/resize`).
- **Item 3 — host-summary tokens** (`4b550f9`): parse the snapshot's
  tokens/branch/git_ahead_behind into the sidebar space rows Lucas's config
  renders (`$host_load`/`$host_storage` above the workspace line, branch +
  git_status below). Proof: real client --sidebar renders the live tokens
  (`evidence/p6i/tokens`). 3 new tests.
- **Item 2 — bracketed paste** (`a15ee18`): DECSET 2004 enable/restore in
  `host_term.c`; `keymaps.blood` extract_pastes (marker parse + carry);
  `main.blood` forwards the payload via pane.send_text (herdr's server
  re-wraps for the pane app). Proof: a staged paste executes in the pane
  (`evidence/p6i/paste`). 1 new test (8 cases).
- **Item 4 — copy-mode word motion + prompt-editor keys** (`aa3604e` +
  `737012f`): client-side word/paragraph motion in copy mode
  (`render.copy_word_motion`/`copy_paragraph_motion` mirroring herdr's atom
  classes, COPY_MODE_WORD_SEPARATORS) bound to w/b/e/W/B/E/{/}, plus the
  prompt-editor key table (`render.prompt_edit_apply`/`pe_render_cursor`
  mirroring text_editor.rs handle_key — movement/kills/yank/insert-at-cursor)
  for the rename + copy-search prompts. Proof: `g` reaches the top and `w`×30
  crosses lines (`evidence/p6i/copy-motion`); ctrl+a homes the cursor and X
  inserts AT it while the append-only form is absent (`evidence/p6i/
  prompt-editor`). 10 new tests.
- **Item 5 — agent notifications** (`95148e4` + harness `061bcb1`): parse
  SemanticNotification (wire tag 14) in `endpoint.blood` (kind/title/body +
  position None->BottomRight; queue cap 8 with oldest eviction; per-kind
  durations), render the herdr-style card (`overlays.notification_card` +
  `notification_position`), deliver via `--toast <system|tui|off>` (osascript
  / composited card / drop). The harness VT now honors positioned cursor
  moves so the floating card is captured. Proof: `herdr notification show`
  fires one on demand (contrary to the original event-driven assumption) and
  the card composites over the live view (`evidence/p6i/notification`).
  7 new tests.

**AT PARITY** (no implementation gap; grounded in `DESIGN-p6i.md` §7):

- **UG19 — full-history copy/search**: AT PARITY — herdr itself caps API
  scrollback at 1000 lines (`api_helpers.rs:117`); venule's 1000 cap equals
  it. Full history is a server-side bound, not a venule gap.

`blood test` 129/129 client (112 carried -> 117 after item 4a -> 122 after
item 4b -> 129 after item 5) + 20/20 harness. `blood check` ok; `blood lint`
categories identical to baseline (needless_clone advice 15 -> 11, an
improvement); `blood build` ok. Item 4/5 code `aa3604e`/`737012f`/`95148e4`,
harness `061bcb1`, proof evidence `810cc39` — all pushed (origin/main == main).

Residual risk (DESIGN §8): UG7 (outer terminal focus integration) deferred
— venule never sends ClientShellFocus, so it does not proactively re-claim
tab geometry on focus gain the way herdr's client does (the UG18 lease claim
is server-gated, so ownership is never stolen, but full activation parity
awaits UG7).

## P6j status — fidelity remainder (parity push): 2/3 proven + wire path, 2026-12-28

Mission: the AUDIT §4 P6j remainder — (1) kitty graphics protocol, (2) live
scrollback during copy mode, (3) modified-chord / kitty-protocol input
fidelity. Design + grounding: `DESIGN-p6j.md` (§1 item 3, §2 item 1,
§3 item 2, §4 final state).

- **Item 3 — modified chords / kitty protocol input** (`d917286` + the
  surface-liveness fix `561e3b7`): PROVEN — `evidence/p6j/input`, RESULT:
  PASS. Venule pushes the kitty enhancement flags (`\x1b[>7u`), decodes
  kitty/modifyOtherKeys/xterm-modified sequences to explicit chords and
  forwards them (alt+a -> `^[a`, ctrl+shift+x -> `^X` render through the
  tiled view). The proving run exposed a bigger gap first: the server's
  RETAINED surface path (tag-19 `PaneSurfacePatch`, wire.rs:1299-1310) was
  skipped by venule, so live pane output never reached the tiled view —
  fixed with herdr-faithful client-side application (baseline/geometry/
  containment validation, all-or-nothing apply; herdr
  client/shell/surface_patch.rs:106-167 parity). 4 new tag-19 tests + a
  reusable diagnostic probe (`client/p6j_surface_probe.blood`).
- **Item 2 — live scrollback during copy mode** (`3bc2965`): PROVEN —
  `evidence/p6j/live-copy`, RESULT: PASS. Copy mode no longer freezes:
  entry remembers the target + its surface `content_revision`; a ~100ms
  poller re-reads the snapshot when the revision moves and applies
  herdr's two live-verified scroll positions (offset 0 -> follow the new
  bottom; offset > 0 -> re-pin, window stands by index). Key discovery:
  `pane.get revision` is the terminal TITLE revision (terminal/state.rs:
  280 — it stood at 2 through 60 lines of output); the content counter
  lives on the surface (tag 13/19). RUN A: the window slides LIVE 1..21 ->
  34..54 while in copy mode. RUN B: a `g`-pinned window holds (max PIN 21)
  while PIN-1..80 keeps emitting; `G` then shows the newer content (max
  PIN 73). 1 new live test (`pane_get_revision`).
- **Item 1 — kitty graphics protocol**: WIRE PATH IMPLEMENTED + PROVEN;
  pixel emission DEFERRED with rationale (DESIGN-p6j §2.4). Venule now
  decodes the tag-13 `SurfaceGraphicsScene` (placements + asset count;
  pixel data skipped) — `decode_graphics_key`/`decode_graphics_scene` in
  `endpoint.blood`. The asset key's `source` enum carries a target enum +
  pane_id string + image_id (wire.rs:1149-1182) — a bare-tag read
  misaligns (the probe's garbage fields were pane-id bytes). Probe
  (`client/p6j_graphics_probe.blood`) + `evidence/p6j/graphics/`:
  `assets=1 placements=1`, `PLACE x=0 y=1 cols=1 rows=1 img=1x1 fmt=1
  dlen=4 lpid=1 z=0`, assets=0 on later frames (DeliveryCache cache hit).
  Wire facts established empirically (each a real failure first, DESIGN
  §2.2): introducer is APC `ESC _ G` (graphics_command.zig:133); `a=t` is
  transmit-ONLY vs `a=T` transmit_and_display; raw `f=32` RGBA is herdr's
  emission idiom (native_graphics.rs:575) — a hand-built `f=100` PNG
  answered `EINVAL: invalid data`; the U+10EEEE placeholder is hidden
  from text reads (terminal.rs:2390) — the scene is the placement signal.

**Preservation** (all runs): pane.list 8=8, identical pane_id sets, focus
w9:p47, server pid 1716 never restarted, zero scratch leaks, every scratch
tab closed (the item-2/3 diagnoses + the graphics probe each restored the
baseline; leftover p6j-live2/p6j-dbg/p6j-gy tabs closed before the final
checks).

`blood test` 139/139 client (133 -> 137 after the tag-19 fix -> 138 after
the item-2 live test -> 139 after the scene decode test) + 20/20 harness.
`blood check` ok in both packages. Pushed (origin/main == main): `561e3b7`,
`57a0cb9`, `669a19a`, `3bc2965`, `aa4ec1d`, + the item-1 increment.

Residual risks (DESIGN-p6j §2.4/§3.6): pixel emission deferred (host
cell-size accuracy, capability detection, placement diffing/deletes,
occlusion — ~600+ lines of herdr client stack to port faithfully; the
harness text-frame model cannot prove pixels, only emitted bytes);
index-preserving pinning is exact only while the 1000-line window evicts
nothing (UG19 cap); search matches stay stale until the next n/N; the
omni-popup FrameData.graphics (raw bytes) path is still skipped.
