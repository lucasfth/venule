# venule drop-in parity — evidence (2026-12-28)

Goal: prove `venule` runs as a drop-in for Lucas's customized `herdr`
against the **live herdr server** (pid 1716, never restarted; scratch-only
probes; pane set preserved). Result: **PASS — all rows green**
(`bash proof.sh` is the consolidated, re-runnable proof).

## Parity table

| # | herdr customization | Status | Evidence (this directory) |
|---|---------------------|--------|---------------------------|
| 1 | config.toml keybindings — prefix ctrl+b; next/previous_agent prefix+ctrl+j/k; focus_agent prefix+ctrl+alt+1..9; copy_mode incl. prefix+alt+8; split_vertical/horizontal prefix+\| / prefix+-; reload prefix+r; detach prefix+d; goto=[] | works | `proof.sh` §1a/§1b/§2; `frames/nav-session.raw` (keybind-overrides note + focus notes), `frames/copymode-*.raw` (COPY views), `frames/split-run.raw` + `pane-list-after-split.json` (8→10→8) |
| 2 | catppuccin theme on venule chrome | works | `proof.sh` §6; text/overlay/base SGR in `frames/sidebar-session.raw`, mantle in `frames/nav-session.raw`; herdr carries the same palette (`frames/herdr-sidebar.raw`) |
| 3 | host-summary sidebar tokens ($host_load, $host_storage, state_icon, workspace, branch, git_status) | works (after 2 fixes) | `proof.sh` §3; commit `2ca8b4c` (token wire shape) + `1be989a` (workspace groups + state icon); rendered rows in `frames/sidebar-*.txt` |
| 4 | toast delivery=system | works | `proof.sh` §5; `notif-result.json` (server "shown") + `osascript-caught.txt` (process observed) |
| 5 | plugins: herdr-omni via prefix+g; huginn.host-summary tokens; herdr-automatic-rename (server-side) | works | `proof.sh` §4 (command.invoke → real Omni popup; picker fallback silent), §3 (tokens), §6 (plugins.json + title chain not duplicated client-side) |
| 6 | agent sidebar (client.patch feature) at parity | works | `proof.sh` §7; agent rows + status labels + machine header in `frames/sidebar-*.txt`; U+EDEA raven glyph rendered (9 frames) |
| — | transport chords from Ghostty config (kitty protocol) | works | `proof.sh` §1c: the same chords move server focus on real herdr (semantics parity) |
| — | preservation | works | post-run inventory: 8=8 panes, identical pane_id sets, focus preserved, pid 1716 unchanged, zero leaks |

## Fixes landed for parity (this proof covers them)

1. `2ca8b4c` fix(endpoint): parse herdr's object (HashMap) token wire shape —
   the live server sends `tokens` as a JSON object; the parser only handled
   a pair-array, so `$host_load`/`$host_storage` never rendered.
2. `1be989a` fix(sidebar): render every snapshot workspace group with state
   icon + tokens — the post-merge agents-only sidebar dropped agent-less
   workspaces (`[1] ecoray`); herdr shows one group per snapshot workspace.
3. `96dcfd3` fix(harness): PTY winsize child-side — unblocked real side-by-side
   herdr TUI captures (herdr refused to render at 0x0 before).

## Test counts

- client: **203/203 passed** (baseline 200 + workspace-group + token-shape tests)
- harness: **20/20 passed**
- lint: 146 advice/warning = baseline (no new lints)

## Documented divergences (not rebuilds)

- **Remote machines** (neo/mini/vps1/freyr/mimer/gimle/vps2): herdr auto-connects
  and shows their tokens/agents; venule (P10 no-auto-connect design) shows
  "connecting" until `--remote <target>` attaches.
- **Sidebar background fill**: venule's sidebar background is `C_RESET` (host
  terminal supplies it); herdr paints mantle. Chrome colors are identical.
- **U+EDEA raven** is font-dependent; the glyph bytes are emitted (9 frames).

## Server-state notes

- The live server was never restarted (pid 1716 across every run).
- Pane ids changed across recovery rounds (herdr assigns fresh ids on
  `tab create`/`pane split`; the original w9:p1Q/p42/p43/p47 could not be
  restored without a server restart). Sessions were resumed via
  `pi --session <jsonl>`; titles, focus, workspace layout and the 8-pane
  set were restored each time. The proof's preservation checks compare
  within-run sets, so id churn does not affect them.