# P3a agent-sidebar evidence note (ACCEPTANCE rows 6-8)

Proven 2026-12-27 against the live herdr server (0.9.5, protocol 22) with the
staged PTY harness. Client is read-only (pane.list + workspace.list +
pane.read), so the preservation rule holds by inventory (below).

## What each row needed and where it is proven

- **Row 6 — machine-grouped Agents sidebar.**
  `evidence/frames/sidebar-01-100x30.txt` renders the machine header
  (`── lucas-macbook-pro ──…`, derived from `gethostname`, verified against
  `hostname` = `lucas-macbook-pro`) and workspace sub-group headers
  (`── [1] ecoray ──…`, `── [2] personal ──…`, from `workspace.list`) over
  all 8 live panes. `sidebar-02/03/04` show the selection marker moving
  with n/p cycling ([1/8]→[2/8]→[3/8]→[2/8]); `sidebar-05` is the grid view
  after the `s` toggle; `sidebar-06` is the sidebar again with the selection
  preserved. `evidence/sidebar-session.log` + `.raw` are the canonical
  staged run (`./client --sidebar`, keys n/n/p/s/s/q, exit 0).

- **Row 7 — per-agent icons.**
  Live capture `sidebar-01`: the three Huginn-Pi panes (w9:p1Q, w9:p42,
  w9:p47) carry U+EDEA; the five shell panes carry the U+F120 terminal
  glyph (herdr's unknown-agent mark). Codepoints verified in the frame
  bytes (check in the Reproduce section below); the sidebar frame index is
  `evidence/frames/sidebar-manifest.txt`.
  The full icon map (Huginn U+EDEA / Pi π U+03C0 / Claude ✳ U+2733 /
  Codex U+EFAE / OMP wordmark / unknown U+F120) is fixture-proven by
  `blood test` ("product icons map per the README icon set"), including
  the alias `claude-code` and the requirement that all three Huginn
  conditions (agent=pi, display_agent=huginn, agent_profile=huginn) hold
  before the raven is used.
  **Boundary (documented for P4):** U+EDEA / U+EFAE / U+F120 are Nerd Font
  private-use codepoints. The captures prove the mapping and placement
  (codepoint present at the icon column); rendered-glyph appearance in a
  Nerd Font terminal is Lucas's P4 visual acceptance gate, not provable
  from text captures.

- **Row 8 — status labels.**
  Live capture `sidebar-01`: `working` (w9:p42), `idle` (w9:p1Q, w9:p47),
  `unknown` (five shell panes) — right-aligned per the README compact-row
  contract. The live server currently reports no blocked/done panes, so
  the remaining labels are proven by the fixture test "status labels map
  per the README table": working/blocked/input (blocked + needs_input
  token)/done/idle/unknown/unrecognized→unknown/stale-overrides.
  Upstream `sidebar_status_text` maps Unknown→"idle"; the parity baseline
  (client.patch) and README table use "unknown" — venule follows the
  baseline. Stale is always false at runtime (single endpoint); the
  parameter keeps the mapping total and fixture-provable.

## Workspace↔machine mapping (verified, not hardcoded)

herdr-src evidence (`.refs/herdr-src`, pinned 2ecf19a9):

- `src/client/shell/endpoints.rs` `local_endpoint()`: the local endpoint's
  label is "Local"; remote endpoints carry SSH-alias labels. Machine
  grouping in client.patch headers rows by `endpoint.label`.
- `src/api/schema/workspaces.rs` `WorkspaceInfo`: workspace_id / number /
  label / focused / pane_count / tab_count / active_tab_id / agent_status /
  tokens / worktree — **no machine field**. A workspace belongs to exactly
  one server; machine identity is a client-side endpoint concept.
- Live: one socket → one server → all 8 panes on one machine;
  `workspace.list` returns the two workspace labels used as sub-headers.

venule derivation: every pane maps to the single connected endpoint; the
machine label is the host hostname via `gethostname` (client.host.host_name),
cross-checked against `hostname` (both `lucas-macbook-pro`). No workspace→
machine table was hardcoded because the API exposes none; the group
structure keeps per-group machine labels so a future multi-endpoint client
reuses `build_groups` unchanged.

## Design choices (documented per the task)

- **Startup mode + toggle:** `--sidebar` starts in the sidebar view; the
  `s` key toggles sidebar/grid within a session. Default (no flag) keeps
  the P2 grid behavior, so rows 1-5 reproduce unchanged.
- **Every pane listed, not just agent.list agents:** pane cycling and
  sidebar selection stay 1:1 (the task requires cycling to update the
  sidebar selection). Panes without agent identity get herdr's unknown
  treatment (U+F120 + muted "unknown"). `agent.list` was queried and
  confirms exactly the three Huginn-Pi agents venule highlights.
- **Selection marker:** ">" prefix — a text-capture stand-in for herdr's
  independent background highlight (SGR background is invisible in the
  cell-grid capture; the ANSI color spans ARE emitted for real terminals).
- **Overflow:** herdr scrolls the agent panel; venule P3a truncates and
  notes "… +k more" (smallest sensible approach; scrolling deferred).
- **Startup snapshot:** pane/workspace/machine data is fetched once at
  startup (same semantics as the P2 grid); no polling of pane.list.
- **Status colors:** README colors emitted as ANSI SGR (working blue,
  blocked/input amber+bold title, done green, idle/unknown/stale muted,
  unknown/stale dimmed). The render_capture tool (Python original and its
  Blood port alike) ignores SGR sequences, so evidence frames stay plain
  text; real terminals show the colors.

## Fixture tests (label/icon mapping evidence)

`blood test` in `client/`: 6/6 pass — 5 new sidebar tests (status labels,
product icons, title resolution incl. the "π - " duplicate-icon fix,
build_groups grouping, sidebar_frame geometry/headers/selection) plus the
existing render test. Title resolution mirrors client.patch: session title
→ pane label → terminal title (π-prefix stripped for Pi only) → workspace
label.

## Preservation rule

`evidence/pane-list-sidebar-before.json` / `after.json`: 8 panes before and
after, identical pane_id sets, focus preserved (w9:p1Q), zero leaks. The
client creates no scratch resources.

## Lint state

`blood lint` exits 0 with two advice-level items accepted as intentional
parity mirrors: `swappable_str_params` (resolve_title's 5 consecutive str
parameters mirror client.patch's title chain) and `bool_param_flag`
(status_label's needs_input/stale flags mirror the README table).

## Reproduce

```
cd client && ~/.blood/bin/blood check && ~/.blood/bin/blood test && ~/.blood/bin/blood build
../harness/pty_harness --rows 30 --cols 100 --timeout 15 \
  --log ../evidence/sidebar-session.log --raw ../evidence/sidebar-session.raw \
  --at 1.5:key:n --at 2.5:key:n --at 3.5:key:p --at 4.5:key:s --at 5.5:key:s --at 7.0:key:q \
  -- ./client --sidebar
../harness/render_capture --raw ../evidence/sidebar-session.raw \
  --rows 40 --cols 120 --out ../evidence/frames --prefix sidebar
```

Icon codepoint check on a frame (expects U+EDEA on agent rows, U+F120 on
shell rows):

```
# Byte-pattern counts (UTF-8): U+EDEA = ee b7 aa, U+F120 = ef 84 a0.
# Verified equal to the Python count() check at the port (3 and 5).
LC_ALL=C grep -o $'\xee\xb7\xaa' ../evidence/frames/sidebar-01-100x30.txt | wc -l   # raven U+EDEA
LC_ALL=C grep -o $'\xef\x84\xa0' ../evidence/frames/sidebar-01-100x30.txt | wc -l   # terminal U+F120
```