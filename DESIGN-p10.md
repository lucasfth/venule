# DESIGN — P10: ECOSYSTEM + NICHE PARITY (final phase)

Status: IMPLEMENTED + PROVEN (all seven UG items committed and pushed;
see §5). Branch
`pi-subagents/venule-P10-ecosystem-parity-4f652478-0d237d5-8dcf-s0-t0`
(worktree off main @ c9bade8 — P9 steps 1-2 present). Grounding read from
the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only
— and the LIVE server (pid 1716, never restarted) + Lucas's live state
(`~/.config/herdr/config.toml`, `~/.local/state/herdr/client/endpoints.json`,
`herdr agent list`, `herdr machine list`). Mission (AUDIT §4 P10): close
UG10, UG11, UG12, UG14, UG15, UG16, UG17.

## 0. Live-state facts that shape the scope

- `herdr agent list`: 2 of 8 panes are agents (w9:p1Q huginn idle — this
  session; w9:p42 huginn working). herdr's agent panel lists AGENTS ONLY
  (server `agent_info` requires `terminal.is_agent_terminal()`,
  app/agents.rs:377-381); venule's P3a sidebar lists ALL panes (the UG17 gap).
- `herdr machine list` + `~/.local/state/herdr/client/endpoints.json`:
  **7 saved SSH machines** (neo, mini, vps1, freyr, mimer, gimle, vps2; all
  enabled; `selected_profile: null` → Local active). UG12 is live-relevant
  even though the audit assumed single-machine.
- `~/.config/herdr/release-notes.json`: v0.9.5 notes, `show_on_startup:
  true` — the UG10 what's-new data path is live.
- Lucas's config: `onboarding = false`; no `[experimental]`, no
  `ui.agent_panel_sort` (default `spaces`), no `ui.status_indicators`
  (default `dots`), no `ui.mobile_width_threshold` (default 64),
  `next_agent = prefix+ctrl+j`, `previous_agent = prefix+ctrl+k`,
  `focus_agent = prefix+ctrl+alt+1..9`; `remote_image_paste` unset → herdr
  default ctrl+v.
- Workspaces: w6 "[1] ecoray" (cwd a git repo), w9 "[2] personal" (focused;
  cwd Desktop/work/home — a git repo; Desktop/work/vera is NOT git). The
  UG11 worktree proof can therefore create a real linked worktree.

## 1. herdr grounding (what each target really does)

### UG10 — update / what's-new (wire.rs:916-952, global_menu.rs, release_notes.rs, product_announcements.rs, render.rs:214-218)
- The endpoint snapshot carries: `update_available: Option<String>`,
  `update_install_command: String`, `latest_release_notes_available: bool`,
  `integration_updates_available: bool`, `worktree_directory: String`,
  `release_notes: Option<{version, body, preview}>`,
  `product_announcement: Option<{version, id, title, body, preview}>`,
  `config_diagnostic: Option<String>` (wire.rs:925-938).
- Global menu (global_menu.rs:24-50): items = settings / keybinds / reload
  config / ["update ready" | "what's new"] / detach. The whats-new item
  exists only when `update_available.is_some() ||
  latest_release_notes_available`; activating it requires
  `release_notes.is_some()` (global_menu.rs:88-95). Attention badge:
  `update_available.is_some() || integration_updates_available`
  (global_menu_attention); the whats-new item badges on update_available,
  settings badges on integration_updates_available.
- The launcher is a sidebar-footer hit area (sidebar.rs:394-405: width 8
  with attention, else 6); LEFT click on it toggles the menu
  (mouse.rs:2043-2047), RIGHT click highlights/activates rows
  (mouse.rs:1395-1408). Menu navigation: j/k or arrows move the highlight,
  enter activates, esc closes (input.rs overlay arms).
- Release notes overlay: scrollable body (composition.rs:712+); dismiss
  pushes `release_notes.dismiss` (api/schema.rs:66-67); on dismiss failure
  the overlay re-opens (actions.rs:598-615). Product announcement:
  auto-opens on the first snapshot carrying an unseen announcement
  (state.rs:1534-1568: key = (version, id); skipped when onboarding or
  already dismissed; clears when the announcement disappears); dismiss
  pushes `product_announcement.dismiss {version, id}`.
- Mode bar: " update ready" badge (accent) while `update_available`
  (render.rs:214-218, Navigate-mode branch).
- The update CHECK itself is server-side (update.rs: herdr.dev/latest.json
  manifest; background checks only surface availability) — venule
  INHERITS the check; it must only DISPLAY.

### UG11 — worktree TUI (model.rs:348-356, shell/worktrees.rs, worktree_overlays.rs, api/schema/worktrees.rs)
- Bindings: `new_worktree` (prefix+shift+g — the only one Lucas's config
  leaves at default), `open_worktree` / `remove_worktree` (unset).
- API (api/schema/worktrees.rs): `worktree.list {workspace_id?, cwd?,
  trust_repository}`, `worktree.create {workspace_id?, cwd?, branch?,
  base?, path?, label?, focus, trust_repository}`, `worktree.open {…same
  shape…}`, `worktree.remove {workspace_id, force, trust_repository}`.
- Create overlay (worktree_overlays.rs:3-105): 68x12 popup "new worktree",
  branch text input, the resolved checkout path (server default directory
  `~/.herdr/worktrees` + slug — snapshot `worktree_directory` carries the
  endpoint-owned base), "creating…"/error line, buttons
  "↵ create and open" / "esc cancel".
- Open overlay: list of existing worktrees (entries x2 rows, selectable,
  search); Remove overlay: confirmation (wants_ascii_input set includes
  WorktreeRemove — input_source.rs:12).

### UG12 — remote / SSH (remote.rs, remote/saved.rs, client/endpoint/catalog.rs, shell/endpoints.rs, clipboard_images.rs)
- Saved machines: `~/.local/state/herdr/client/endpoints.json` —
  `{version: 1, selected_profile: Option<id>, ssh: [{id, label, target,
  session, enabled}]}` (catalog.rs:18-26, 74-83; state_dir =
  `~/.local/state/herdr`, io.rs:88-94). Selection is PER-CLIENT
  (`endpoint-selection.json`, load_profiles ignores it — catalog.rs:106-109).
- The client sidebar groups machines: Local endpoint first, then one
  endpoint per enabled saved profile, status Connecting/Disabled/Online
  (endpoints.rs:53-100 set_endpoint_catalog).
- `herdr --remote <target>`: the LOCAL client spawns ssh running the
  REMOTE `herdr remote-client-bridge` (remote/host.rs:6-31: ensure remote
  server running, connect the remote client socket, forward stdio); the
  client then speaks the SAME client protocol over the ssh stdio pipes
  (remote/saved.rs connect_saved_ssh: SshStdioBridge + local socket).
- Remote image paste (model.rs:388-390 default ctrl+v;
  clipboard_images.rs): `ClientMessage::ClipboardImage {target, extension,
  data}` bridges a local clipboard image; the bridge fires only when
  `endpoint_accepts_local_images` = active surface AND (remote client
  process OR non-local endpoint) (clipboard_images.rs:55-60) — a local
  client on a local endpoint does NOT bridge (no-op path).
- Machine diagnostics hover badges (machine_diagnostics.rs) — client-side
  status presentation per endpoint.

### UG14 — IME / CJK input (input_source.rs, model.rs:1088-1120, ui/tab_surface.rs:157-205, platform/macos.rs:250-360)
- `switch_ascii_input_source_in_prefix` (default FALSE): while an
  ASCII-only surface is active (Prefix/Navigate/Resize/Copy modes;
  ConfirmClose/Help/Navigator/WorktreeRemove/ContextMenu/GlobalMenu
  overlays — input_source.rs:4-27), reconcile switches the macOS keyboard
  input source to the current ASCII-capable layout (Carbon TIS:
  TISCopyCurrentKeyboardInputSource /
  TISCopyCurrentASCIICapableKeyboardLayoutInputSource / TISSelectInputSource,
  platform/macos.rs:250-360); leaving the surface restores it. Focus
  lost (`outer_focused == Some(false)`) pauses reconciliation.
- CJK IME cursor: `reveal_hidden_cursor_for_cjk_ime` (default false),
  `cjk_ime_agents` (default empty = all agents), `cjk_ime_cursor_shape`
  (default steady_block) are SERVER-side (ui/tab_surface.rs:157-205
  tab_surface_cursor: the focused pane's surface cursor is revealed with
  the IME shape when configured). The client consumes the surface cursor
  from FrameData (wire.rs:763-777 cursor Option<CursorState{x,y,visible,
  shape}>) — venule currently DECODES AND DISCARDS it (endpoint.blood
  decode_framedata).
- Composition text itself is server-side VT; venule inherits it.

### UG15 — mobile layout (shell/mobile.rs, config.rs:385-393, model.rs:948-950)
- `cols <= ui.mobile_width_threshold` (default 64) → mobile single-column
  layout (config.rs:393): no sidebar/tab-bar chrome; a mobile header
  (mobile.rs:50-74: workspace status icon + name + tab status left, a
  10-column switcher button right) and a mobile switcher overlay
  (render_mobile_switcher: workspace list, selectable).

### UG16 — attach / observe / control (client/attach.rs, client/terminal_sessions.rs, cli.rs:535-600)
- CLI: `herdr terminal attach <terminal_id> [--takeover]`,
  `herdr terminal session observe <target> [--cols --rows]`,
  `herdr terminal session control <target> [--takeover --cols --rows]`.
- Attach (attach.rs:20-100+): the connection switches via
  `ClientMessage::AttachTerminal {terminal_id, takeover}`; input goes
  through AttachEscapeState::filter_input — prefix (0x02 ctrl+b) pending
  state: prefix+q → Detach; prefix+b → literal prefix forwarded;
  bracketed paste passthrough; page/scroll keys → semantic
  `ClientMessage::AttachScroll {source, direction, lines, column, row,
  modifiers}`; everything else forwards raw. Output: raw ANSI bytes
  written directly (TerminalFrame.bytes, wire.rs:1326-1338).
- Observe (terminal_sessions.rs:21-40, 124-160): connect the client
  socket, `ClientMessage::ObserveTerminal {target}`, handshake negotiating
  RenderEncoding::TerminalAnsi, then print ONE JSON envelope per frame:
  `{"type":"terminal.frame","seq":…,"encoding":"ansi","width":…,"height":…,
  "full":…,"bytes":<base64>}`; `{"type":"terminal.closed","reason":…}` on
  ServerShutdown.
- Control (terminal_sessions.rs:42-78): `ClientMessage::ControlTerminal
  {target, takeover}`; stdin JSON lines
  (`terminal.input {text|bytes}`, `terminal.resize {cols,rows,cell_*}`,
  `terminal.scroll …`, detach) forwarded to the server; frames printed as
  in observe.

### UG17 — agent panel parity (shell/agent_sidebar.rs, app/actions.rs:893-925, config/model.rs:97-105,1000,1226-1228)
- Rows come from `snapshot.agents` (agents ONLY — server projection).
- Ordering (agent_sidebar.rs:20-46 ordered_agent_pane_ids):
  - `agent_view_label.is_some()` → the server-pushed `agent_order`
    filtered to agents present in `agents`.
  - sort `spaces` (default; alias `workspaces`) → snapshot order (label
    "grouped").
  - sort `priority` → sort by (status_priority DESC, state_change_seq
    DESC); status_priority: blocked 4, done 3, working 2, idle 1,
    unknown 0 (shell.rs:203-212).
- Row content (agent_sidebar.rs:238-296 agent_row): label chain
  display_agent → name → agent → title; status text =
  `state_labels[status_text(status)]` override else sidebar_status_text
  (blocked/done/working/idle; Unknown→idle, agent_sidebar.rs:385-393);
  tokens from agent.tokens; leading indicator = status_icon(status,
  ui.status_indicators) (shell.rs:178-199: dots ● working/blocked/done,
  ○ idle, · unknown; symbols × blocked, ◐ working, ✓ done, ○ idle,
  · unknown) colored status_color (shell.rs:225-236: working yellow,
  blocked red, done teal, idle green, unknown overlay0). Focused row
  highlighted (active_row_bg; name bold).
- Agent navigation (actions.rs:893-925): FocusAgent(index) → pane.focus
  agents[index]; Next/PreviousAgent → wrap the ordered list from the
  focused pane's position (current absent: next → 0, previous → len-1);
  off-screen targets scroll the panel.

## 2. venule design (merge discipline: NEW modules + additive wiring)

NEW modules (the P10 logic lives here; P9 owns render.blood/overlays.blood/
config theme — untouched except where noted):

- `client/agentpanel.blood` (UG17): SnapshotAgent model consumed from the
  endpoint snapshot; herdr-faithful status_icon/status_priority/
  status_text/sidebar_status_text/agent_label_chain/ordered ids;
  `build_agent_groups(panes, workspaces, machine, agents, agent_order,
  agent_view_label, sort, indicators)` → the existing SidebarGroup shape
  with AGENTS-ONLY rows (pane_index maps into the FULL flat pane list so
  selection stays 1:1), workspace group headers preserved (P3a structure),
  rows sorted per config within groups.
- `client/whatsnew.blood` (UG10): global-menu item model + attention/
  badge rules (global_menu.rs parity), menu frame (highlighted list),
  release-notes overlay frame (scrollable body + counter), announcement
  overlay frame, dismiss request builders
  (`release_notes.dismiss`, `product_announcement.dismiss {version,id}`),
  update-badge text (" update ready" + install command note).
- `client/worktreemgr.blood` (UG11): create/open/remove overlay state +
  frames (herdr popup geometry approximated in venule's full-view frame
  contract — documented divergence), checkout-path resolution
  (snapshot.worktree_directory + branch slug), API wrappers
  worktree.list/create/open/remove (api.blood `call` pattern).
- `client/remotes.blood` (UG12): endpoints.json catalog parse
  (SavedSshEndpoint {id,label,target,session,enabled}; version check;
  MAX_PROFILES), machine-section model for the sidebar (Local first, then
  enabled profiles with status), `endpoint_accepts_local_images` parity,
  remote bridge command construction (`ssh <target> herdr
  remote-client-bridge`), remote error hints (remote.rs:37-52 parity:
  host-key/auth hint strings).
- `client/ime.blood` (UG14): wants_ascii_input over venule's modes/
  overlays (herdr's set mapped), reconcile_input_source state machine
  (desired vs active + pending change), config accessors
  (experimental.switch_ascii_input_source_in_prefix default false;
  reveal_hidden_cursor_for_cjk_ime default false; cjk_ime_agents;
  cjk_ime_cursor_shape default steady_block); the macOS TIS switch lands
  in host_term.c (`venule_term_ime_switch_ascii`) + host.blood service
  method + package.blood `frameworks: ["Carbon"]`.
- `client/mobilelayout.blood` (UG15): mobile decision
  (cols <= ui.mobile_width_threshold default 64), mobile header frame
  (workspace status icon + label + tab status + switcher button), mobile
  switcher frame (workspace list).
- `client/attachmode.blood` (UG16): AttachEscapeState parity state
  machine (filter_input: prefix pending, prefix+q detach, prefix+b
  literal, bracketed-paste passthrough, scroll-key → AttachScroll
  semantic), observe/control JSON envelope builders + control command
  parsers (terminal_sessions.rs parity).

ADDITIVE wiring in shared files (kept minimal for a clean merge onto main):

- `client/endpoint.blood`: Snapshot struct += agents (Vec<SnapshotAgent>),
  agent_order, agent_view_label, update_available (+version),
  update_install_command, latest_release_notes_available,
  integration_updates_available, worktree_directory, release_notes
  (+version/body/preview/has), product_announcement (+version/id/title/
  body/preview/has), config_diagnostic; decode_framedata START KEEPING the
  FrameData cursor (x/y/visible/shape) so the surface cursor (UG14 CJK
  reveal) can render; callers adapted (additive).
- `client/config.blood`: accessors for agent_panel_sort (spaces|priority,
  alias workspaces), mobile_width_threshold, experimental.* IME keys,
  remote_image_paste key. (P9 step 2 already added ui.status_indicators —
  REUSED, not duplicated.)
- `client/keymaps.blood`: VenuleAction += NextAgent / PrevAgent /
  FocusAgent(u64) / WhatsNew / GlobalMenu / NewWorktree / OpenWorktree /
  RemoveWorktree / RemoteImagePaste; previous_agent/next_agent move off
  the CycleNext/CyclePrev approximation onto the agent-scoped actions;
  focus_agent digits off Select onto FocusAgent; new_worktree/
  open_worktree/remove_worktree move off Recognized; remote_image_paste
  (direct ctrl+v) mapped.
- `client/main.blood`: new overlay states + dispatch arms (global menu,
  whats-new/announcement, worktree create/open/remove); the sidebar data
  source switches to build_agent_groups when the endpoint snapshot carries
  agents (fallback: the P3a all-panes model — degraded endpoint);
  agent-scoped next/prev/focus dispatch; right-click/left-click launcher
  → global menu; the mobile layout branch; launch modes
  `--attach <terminal-id>` / `--observe <target>` / `--control <target>` /
  `--remote <target>` (ssh bridge fd → the existing endpoint loop);
  ctrl+v image-paste bridge path; the surface cursor render.
- `client/host_term.c` + `client/host.blood` + `client/package.blood`:
  the TIS input-source switch (additive symbols + Carbon framework link).

## 3. Divergences from herdr (documented, deliberate)

1. **Agent panel grouping**: herdr's agent panel is a FLAT list; venule's
   sidebar keeps its P3a machine/workspace group headers. `priority` sort
   orders rows WITHIN each group (herdr sorts globally). Spaces sort uses
   the snapshot/agent_order sequence within groups. The agents-only row
   filter, label chain, status text/indicator rules and agent-scoped
   navigation are exact herdr parity.
2. **Worktree overlays are full-view frames** (the P8 overlays.blood
   contract: rows x cols, CRLF), not herdr's floating popup chrome; the
   create overlay's checkout path uses the snapshot's worktree_directory.
3. **Global menu**: venule renders the launcher in the sidebar footer and
   toggles on click (herdr parity: sidebar.rs:394-405 hit area); menu
   items map onto the existing keybind actions (settings/keybinds/reload/
   detach) + whats-new, exactly herdr's item set.
4. **Remote**: P10 delivers the catalog parse, sidebar machine sections,
   the `--remote` ssh-stdio bridge into the existing endpoint loop, and
   the image-paste bridge decision. herdr's SshStdioBridge ssh-config
   management (manage_ssh_config keepalives/control-multiplex) and the
   per-client endpoint SELECTION persistence are not ported (Lucas runs
   selected_profile: null — Local). Live remote snapshots render through
   the same decode path once bridged.
5. **IME**: the CJK cursor reveal is server-computed (inherited); venule
   adds the client half — it now KEEPS and renders the surface cursor —
   plus the ASCII input-source state machine + TIS switch. da-DK default
   off means Lucas sees no behavior change unless configured.
6. **Attach/observe/control** are venule launch FLAGS (--attach/
   --observe/--control), matching venule's existing flag style, not
   herdr's CLI subcommands.
7. **Mobile layout**: venule renders the mobile header + switcher as
   full-view frames; the tiled surface goes full-width (no sidebar) —
   herdr's touch-target styling is text-capture approximated.

## 4. Proof plan (evidence/p10/)

`bash evidence/p10/proof.sh` — one canonical Blood-harness run at 100x30
against the LIVE server with `--config evidence/p10/proof-config.toml`
(Lucas's config shape PLUS the bindings his config leaves unset:
open_worktree, remove_worktree; the live config is never modified),
staging per item:
- UG17: sidebar agents-only rows + status indicators + next/prev/focus
  agent (prefix+ctrl+j/k, prefix+ctrl+alt+1) + focus restored.
- UG10: global menu (launcher click) → what's-new item → release-notes
  overlay → dismiss; update badge surfacing (fixture-level: the live
  server reports no update — the badge path is fixture-proven + the
  announcement auto-open is fixture-proven).
- UG11: new_worktree overlay (prefix+shift+g) → branch input → create →
  the worktree row appears → remove_worktree (force) → gone. Scratch
  worktree under the server's worktree directory; closed afterwards.
- UG15: a 60-column harness run → mobile header + switcher frames; the
  100-column run stays desktop (both captured).
- UG16: `--attach` on a scratch pane (prefix+q detach proof),
  `--observe` JSON envelope capture, `--control` input echo.
- UG12: catalog parse fixture (the live endpoints.json shape), machine
  sections in the sidebar frame, `--remote` bridge dry-run (ssh command
  construction + error-hint parity), image-paste decision fixture.
- UG14: fixture tests (wants_ascii_input/reconcile/TIS stub), config
  accessors.

Preservation (every run): pane.list 8=8, identical pane_id sets, focus
w9:p47 baseline restored, workspace set preserved, server pid 1716
unchanged, zero scratch leaks (every scratch tab/pane/worktree closed and
verified gone).

Test suite: `blood test` in client + harness after EVERY increment;
`blood check` in both packages. Conventional commits per increment,
pushed each time.
## 5. Implementation status (final)

All seven UG items are implemented, live-proven, committed and pushed on
`pi-subagents/venule-P10-ecosystem-parity-4f652478-0d237d5-8dcf-s0-t0`:

| UG | commit | modules | proof |
|----|--------|---------|-------|
| UG17 agent panel | 72b3dca | agentpanel.blood (NEW), endpoint/config/keymaps/main | agents-only sidebar, next/prev agent (PTY) |
| UG10 update/what's-new | ef10041 (+4a3fd82 follow-ups) | whatsnew.blood (NEW), endpoint/api/main | global menu, v0.9.5 notes, dismiss (PTY) |
| UG11 worktree TUI | 6bc9872 | worktreemgr.blood (NEW), api/keymaps/main | create + remove overlays (PTY) |
| UG12 remote/SSH | 7782eee | remotes.blood (NEW), host/host_term/main | machine sections + --remote freyr bridge (PTY, live) |
| UG15 mobile layout | 05ddac8 | mobilelayout.blood (NEW), desktop/main | mobile header + switcher at 50x30 (PTY) |
| UG16 attach/observe/control | 8b726b7 | attachmode.blood (NEW), endpoint/main | observe/control/attach + detach (PTY, live) |
| UG14 IME/CJK | 337254d | ime.blood (NEW), endpoint/desktop/config/main | cursor retain+render (unit), live regression |

Evidence: `evidence/p10/ug10 .. ug16` (+ proof-config.toml). Suite at the
final increment: client 198/198, harness 20/20, `blood check` ok.

Deviations from the §2 plan (all documented in the commit messages):
- UG12: the api.blood transports (pane.list/workspace.list) still target
  the local herdr.sock — in a --remote session the sidebar/selection data
  is local while the surface stream is remote (the request/response api
  transport does not fit the multiplexed bridge stream — deferred).
  manage_ssh_config keepalives + per-client endpoint selection not
  ported. The clipboard-image READ hook (NSPasteboard, Obj-C) deferred.
- UG14: the macOS TIS switch deferred (config default false; the pending
  flag is the contract surface for the Carbon FFI hook); bar cursor
  shapes approximate with reverse video.
- UG15: the switcher button is not yet a tap hit area (keyboard-driven);
  the mobile header is one line (the agent summary folds into the
  tab-status area).
- UG16: the terminal_size is fixed at the startup TerminalHello (resize
  re-declaration deferred); detach ends the session (reconnect deferred);
  the named-key raw-byte mapping is minimal.
- UG10/UG11 evidence frames were regenerated (the earlier commits shipped
  only proof-config.toml; 4a3fd82 + the UG12/UG15/UG16 commits carry the
  frames).

Shared-chrome files touched (merge report): endpoint.blood (additive
Snapshot/SurfaceState fields + decodes), config.blood (accessors),
keymaps.blood (actions), main.blood (state/dispatch/render), api.blood
(wrappers), sidebar.blood (test literals), desktop.blood (mobile_header +
cursor overlay), host.blood/host_term.c (ssh bridge FFI). render.blood /
overlays.blood / theme.blood UNTOUCHED (P9's territory).
