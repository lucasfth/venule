# S6 agent-row token parity — evidence notes

Date: 2026-12-29. Branch: `pi-subagents/task-2-8e991e2-e4aa-s0-t0` (worktree, not pushed).
Parity target: herdr 0.9.5 (`.refs/herdr-src`, gitignored) + Lucas's
`~/Desktop/code/config/configs/herdr/client.patch` — client.patch WINS.
Live server: NEVER restarted; `herdr pane list` / `herdr pane layout` /
`herdr tab list` / `herdr workspace list` are read-only.

## What S6 implemented (citations)

Lucas's live config has NO `[ui.sidebar.agents]` section, so herdr renders
its **default** agent-row layout for every agent:

- Default layout (herdr-src `src/config/sidebar.rs:440-455`):
  `rows = [[state_icon, machine, workspace, tab], [agent]]`, `row_gap = 0`.
- **client.patch wins**: when the effective layout is exactly that default
  pattern, the live herdr renders the COMPACT PRODUCT ROW
  (`src/client/shell/agent_sidebar.rs` render_product_row + the compact
  detection in the `@@ -310,11 +332` hunk): ` <product icon> <title>
  <pad> <status>` — product icon per `product_icon` (raven U+EDEA for
  pi+huginn+agent_profile token, ✳ claude,  codex, OMP, π pi,  default),
  title chain `[agent.title, agent.name, pane.label, terminal_title_stripped
  ("π - " prefix stripped for Pi), tab_label, workspace.label]`, status
  label `"input"` for blocked + needs_input token `"true"` else
  `status_text` (state_labels do NOT apply on the compact path;
  client.patch also maps Unknown → "unknown").
- Non-default layouts render herdr's token rows: resolution
  `src/ui/sidebar/tokens.rs:67-116` (missing values elide, empty rows
  drop), geometry `agent_sidebar.rs render_agent_row` (indent 1 on the
  first RENDERED row, 3 after; all-empty → single state-icon row),
  separators `tokens.rs:180-187` (single space after state_icon,
  " · " otherwise). The `machine` token ELIDES in the agent-panel
  context: herdr builds rows with machine=None (`agent_sidebar.rs:70`
  via `sidebar.rs:433` render_agent_panel); the machine identity rides
  the group header (client.patch render_machine_header).
- Tab token rule (`agent_sidebar.rs:274-280`): the tab label shows when
  `tab_count > 1 || tab.custom_label`, else elides.
- Pane token (`agent_sidebar.rs:302-306`): agent title when present,
  else pane label.
- Per-agent overrides (`config/sidebar.rs:404-438`): `rows_by_agent`
  keyed by CANONICAL agent labels (the 24 `agent_label` values,
  `detect/mod.rs:124-149`; keys validated by `parse_canonical_agent_label`
  semantics, `detect/mod.rs:193-196`); lookup `rows_for_agent` falls
  back to the shared rows for unknown/unmapped agents.
- Config validation limits (`config/sidebar.rs:24-39,236-252`): ≤16
  rows, ≤16 tokens/row, custom tokens `$$` + 1-32 chars
  [A-Za-z0-9_-]; invalid content → herdr rejects the config → defaults
  (venule flips the whole section to defaults, all-or-nothing).
- `row_gap` parsed (`config/sidebar.rs:429`, default 0, clamped ≥0);
  consumption between agent rows belongs to the list-assembly/scroll
  region (S4 owner) — accessor `client.config.ui_sidebar_agent_row_gap`
  is exposed and tested; nothing consumes it yet (default 0 = no visual
  difference for Lucas's config).

## Files changed (client code)

- `client/config.blood` — `ui_sidebar_agent_rows_default`,
  `canonical_agent_labels`, token/layout validation,
  `sidebar_agents_invalid`, rewritten `ui_sidebar_agent_rows`
  (defaults + explicit `rows = []` preserved), new
  `ui_sidebar_agent_rows_by_agent`, `ui_sidebar_agent_row_gap`.
- `client/agentpanel.blood` — new `canonical_agent_label` (raw agent
  string → canonical label: path basename + alias table +
  muse-bin-<digit>); `agent_row_for` rewritten (effective-layout
  parameter, compact product-row path, fixed tab/pane token rules,
  machine elision, herdr separators/indents, state-icon fallback row);
  `build_sidebar_groups` resolves rows_by_agent per agent.
- `client/sidebar.blood` (agent-row region only) — `resolve_title`
  extended to the full client.patch chain (+session_name, +tab_label,
  Pi-prefix-blank skips to the next link); its build_groups call site
  updated. The overflow/scroll region was NOT touched.

Tests: baseline 206/206 (one flaky live-API scratch test rerun green per
the shared rules). +11 new regression tests (config: defaults,
parses, invalid-content fallback, explicit-empty; agentpanel: canonical
labels, compact product row + input override, rows_by_agent overrides,
token separators/indents/elision, tab rule, pane fallback, icon-row
fallback). Final: **217/217 green** (`blood check` ok, `blood build` ok).

## PTY proof (`proof.sh`, rerunnable)

Three client-only captures against the live server (`--config` scenario
files under `configs/`; the live `~/config/configs/herdr/config.toml`
untouched). `--sidebar` is NOT used: the tiled layout shows the sidebar
column by default (main.blood render_once ep_tiled branch).

- `frames-default/` — live config (no agents section): compact product
  rows. frame-06 shows `── lucas-macbook-pr ──` machine header, then
  `│      <U+EDEA raven> Herdr Blood idle` and
  `│      <raven> From Loki:… idle` (status dots are GONE; product
  icons + title chain + status_text). Raven bytes EE B7 AA (U+EDEA)
  verified in the frame. state_labels ("⏳ N subagents…") do NOT appear
  (compact path ignores them — client.patch).
- `frames-custom/` — configured shared layout
  `[["state_text","agent"],["workspace","tab","pane","terminal_title_stripped","$summary","$nope"]]`:
  frame-16 shows ` ⏳ 4 subagents (task) · task-2 · huginn` (state_text
  WITH the state_labels override + " · " separator, indent 1),
  `   [2] personal · Personal · Herdr Blood · π - Herdr Blood - config · ⏳ 4 subagents (t…`
  (indent 3; workspace; TAB label "Personal" via the tab_count>1 rule —
  w9 has 2 tabs; pane token = agent title; terminal_title_stripped
  verbatim; $summary resolved; $nope elided), and for the second agent
  ` idle · huginn` (no state_labels → sidebar_status_text) +
  `   [2] personal · Personal · From Loki: …` ($summary elided).
- `frames-override/` — `rows_by_agent.pi = [[terminal_title_stripped],
  [agent, $title-suffix]]`: frame-10 shows ` π - Herdr Blood - config` /
  `   huginn · ⏳4` for w9:p12Y ($title-suffix resolved) and
  ` π - From Loki: …` / `   huginn` for w9:p12Z ($title-suffix ABSENT →
  elided) — per-agent override applied to both live pi agents; the
  shared `rows = [["workspace"]]` never rendered.

Live herdr state (proof.sh records before/after): run of 2026-12-29 ~10:05
— before `focused_pane_id w6:p1, zoomed false`; after `w9:p1DT, zoomed
false`. The focus moved DURING the run (live drift — the client follows
the server focus; frames capture `[1/9]`, `[5/9]`, `[7/9]` selection at
different moments). No server writes, no restart; the earlier 09:58
recorded state was `w9:p12Y, zoomed true` (also unchanged across that
run).

## Residuals (honest)

1. `row_gap` is parsed + accessor-tested but NOT consumed in the list
   assembly (scroll region, S4 owner). Default 0 → no visual difference
   for Lucas's config.
2. Styled inline tokens (`{token = "workspace", fg = "#…"}`) and
   conditional display/style RULES (equals/contains/starts_with/gt/lt,
   `hide`, per-rule fg/bold/dim — herdr `config/sidebar/rules.rs`) are
   NOT expressible: venule's TOML subset rejects inline tables
   (pre-existing documented boundary, config.blood header comment).
   Lucas's live config uses none. The rule-evaluation semantics are
   therefore unimplemented, not just unparsed.
3. Token-row rendering is plain text (no per-token SGR): herdr colors
   state_text by status, workspace/name bold, machine/tab/pane/agent
   overlay0, custom/terminal-title overlay0, separators overlay0.
   Pre-existing simplification of the S5 token-row path; values and
   layout are parity, colors are not.
4. Present-but-empty token values elide in venule (empty = absent);
   herdr keeps Some("") tokens (with their separators). Rare wire edge.
5. Compact-row title chain compares `agent == "pi"` raw (herdr compares
   the canonical Agent::Pi); equivalent for all real-world agent strings
   that resolve to Pi ("pi" is the only alias mapping to Pi).
6. The `── agents` space-row line (Lucas's `[ui.sidebar.spaces]`
   `["state_icon","workspace"]` resolving workspace → the flat group's
   label) is the S5 grouping divergence, untouched by S6.
7. Frames mix live drift (agent status/state_labels/title-suffix change
   between captures — the proof ran against Lucas's active session);
   unit tests pin the semantics deterministically.