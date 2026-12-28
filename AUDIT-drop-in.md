# AUDIT-drop-in.md — venule DROP-IN READINESS AUDIT (READ-ONLY)

Mission: definitive map of everything between venule and a complete drop-in
replacement for herdr's TUI. Baseline: venule committed state + herdr
pinned source + Lucas's live config. P6h (mouse, running), P6i (fidelity
bundle) and P6j (remainder) treated as PLANNED, not gaps, per task.

## 0. Method, baseline and caveats

- venule committed state: `main` = `122badb04884d23eb51e198ec8ad42dc4928d3c9`
  (`.git/refs/heads/main`, `.git/FETCH_HEAD`, reflog tail = "docs(license)").
  Committed work = P2–P6g inclusive (reflog: P6a 8efb45c … P6g 483a483,
  license 122badb). PROGRESS.md (working tree) documents P2–P6e; P6f/P6g
  status lives in `DESIGN-p6f-color.md`, `DESIGN-p6g-command-bindings.md`,
  `evidence/color/color.md`, `evidence/command-bindings/command-bindings.md`
  (those commits did not update PROGRESS.md).
- The mouse worker is concurrently editing `client/` (P6h). As of this audit
  no mouse code had landed in `client/*.blood` (case-insensitive grep for
  "mouse" over `client/` matches only `client/endpoint.blood` protocol
  comments: lines 44, 283, 525, 849-850). This audit's baseline is the
  committed state; every `client/` citation was cross-checked against the
  committed DESIGN/evidence docs, which describe exactly this state.
- No shell tool is available in this audit session, so `git show` was not
  run; the baseline was verified from git refs + reflog + committed docs.
  Working-tree drift beyond the P6h mouse work was not diffable and is
  assumed nil (no new files in `client/` vs the git index).
- herdr reference: `.refs/herdr-src` @ `2ecf19a9` (0.9.5, protocol 22) —
  per `ARCHITECTURE.md` "Pinned references". All `.refs/herdr-src/...`
  citations below are that rev.
- Lucas's live config: `~/.config/herdr/config.toml`; plugins:
  `~/.config/herdr/plugins.json` + `~/.config/herdr/plugins/`
  (herdr-omni 0.17.2, herdr-automatic-rename 0.15.0, huginn.host-summary
  1.0.0 — all enabled, all server-side).
- Live server state (from committed evidence, `evidence/integration/
  preservation-audit.md` §2): 8 panes, 2 workspaces (w6 "EcoRay" 4 panes,
  w9 "Personal" 4 panes), 1 tab per workspace, focus w9:p1Q.

## 1. The architectural fact that frames everything

herdr's TUI is the **client shell**: a streaming client on
`herdr-client.sock` (endpoint generation 1). The server does all VT
emulation (libghostty-vt), computes the workspace layout, and pushes a
**tiled, styled surface of the whole active tab** plus sidebar/tab-bar/
overlay chrome data (`ClientShellSnapshot`,
`.refs/herdr-src/src/protocol/wire.rs:916-951`; layout
`src/client/shell/state.rs:57-62`; composition
`src/client/shell/composition.rs:34-37,311-335`). The client blits frames,
owns mouse, and renders chrome (`src/client/mod.rs:1-13`).

venule is a **polling API client** on `herdr.sock` (one-request-per-
connection NDJSON, `ARCHITECTURE.md` "Protocol contract", `PROGRESS.md`
"Probe B") plus, since P6g, an endpoint connection used only for the
command manifest and popup surface (`client/endpoint.blood:1-60`). venule
renders **one selected pane at a time** from `pane.read`
(`client/render.blood:4-84`; `client/main.blood:1300-1317` — `render_once`
picks `panes[sel]` and emits a single bordered frame), or the sidebar list,
or the copy view. The endpoint's PaneSurface main frame — the server's
tiled, styled active-tab surface — is **walked and discarded**
(`client/endpoint.blood:411-412`: "Main frame: walk (and discard) — venule
renders panes from pane.read, not from the surface").

This is a documented P2-era design choice (`DESIGN-p6e-pane-layout.md:215`:
"venule's grid view is a single-pane screen render (P2/P3a)";
`ARCHITECTURE.md` non-goals: no interactive-endpoint reimplementation
"unless a concrete client feature requires it" — P6g partially crossed that
line). It is NOT covered by P6h/i/j. Every gap below that concerns the
"desktop" inherits from it.

## 2. Feature table (deliverable a)

Statuses: IMPL = implemented (committed) · PARTIAL = approximated ·
P6h/P6i/P6j = planned (not gaps) · GAP = unplanned gap (UG#) ·
INHERITED = server-side, venule gets it free · N/A = not active in Lucas's
config. "C/S" = client-side (venule must replicate) vs server-side.

### 2.1 Rendering, VT/ANSI, geometry

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Server-side VT emulation, screen/scrollback (libghostty-vt; `pane.read` format=ansi SGR serialization) | server | INHERITED | venule consumes it: `client/ansi.blood:1-35`; `client/api.blood:129-196` |
| Streaming frame blit + diff + incremental patches (`ServerMessage::PaneSurface`, `PaneSurfacePatch`, `frame_output.rs`; `wire.rs:1384-1490`) | client | PARTIAL (architectural divergence) | venule polls `pane.read` at ~30Hz (`client/main.blood:44-49`); latency/animation differs; documented P2 decision |
| Tiled multi-pane desktop: sidebar + tab bar + all panes of focused tab simultaneously, borders/gaps/scrollbars/zoom indicator (`composition.rs:34-37`; `state.rs:57-62`; `ui/scrollbar.rs`; `shell/tabs.rs`; `shell/render.rs:31-100` mode bar) | client | **GAP UG1** | venule = single-pane frame (`render.blood:4-84`; `main.blood:1300-1317`). Server already pushes the tiled surface; venule discards it (`endpoint.blood:411-412`) |
| Tab bar visuals: labels, focused highlight, zoom " Z" suffix (`tabs.rs:374-380`), scroll buttons, new-tab button, drag reorder, right-side segments (`ClientShellTabStatusSegment`, `wire.rs:1015-1018`), hide-when-single-tab (`model.rs:982-983`) | client | **GAP UG1** (visual) / UG2 (semantics) | Lucas: 1 tab per workspace, bar shown (default), no right segments |
| Truecolor / 256-color / SGR runs of pane content (`wire.rs:1516-1540` color packing; ratatui modifier bits) | client | IMPL (P6f) | `client/ansi.blood:37-75`; proof `evidence/color/color.md` (67/67 tests) |
| Kitty graphics protocol (native image rendering; `terminal.kitty_graphics` default true, `model.rs:262-264`; `kitty_graphics.rs`; `client/direct_graphics.rs`; `image_files.rs`) | client | P6j PLANNED | also needs host cell-size query (`terminal_geometry.rs`) |
| CJK/emoji display width (`ui/text.rs` display_width; `render.blood:13-16` "one codepoint = one column — best-effort") | client | P6i PLANNED | also affects title truncation (`evidence/sidebar-evidence.md`) |
| Host theme queries OSC 10/11 + ?996n/?997n appearance reports (`terminal_theme.rs:52-60`; `raw_input.rs:53-54`) | client | GAP UG6/UG7 | feeds theme auto-switch + graphics cell size; venule: none |
| Host cursor policy (`host_cursor` auto/native/drawn, `model.rs:955-956`; `should_draw_host_cursor` in `client/terminal_setup.rs`) | client | GAP UG7 (small) | venule: cfmakeraw only, no cursor policy |
| Redraw on focus gained (`redraw_on_focus_gained` default true, `model.rs:963-964`; `ClientShellFocus`, `wire.rs:595-597`) | client | GAP UG7 (small) | |
| Synchronized-output tear-free frames (changelog 0.9.2 #2968) | server | INHERITED | |
| Mid-session terminal resize → pane PTY reflow: client sends `ClientShellResize` (`wire.rs:570-583`; `server/client_transport.rs:1154-1174`; pane runtimes resize — `server/headless.rs:2229+`, test `server/headless/tests/mod.rs:5163-5175`) | client | **GAP UG18** | venule declares surface_size once in the endpoint hello (`endpoint.blood:282-306`; `main.blood:222`) and on SIGWINCH only re-renders locally (`main.blood:283-289`) — pane PTYs keep stale dimensions after a resize. VERIFY pane sizing at hello; likely real |
| Client-side resize re-render (SIGWINCH) | client | IMPL (P2) | `main.blood:283-289`; proven rows 4 (`ACCEPTANCE.md`) |
| Pane split-ratio resize (resize mode h/j/k/l) | client→server API | IMPL (P6e) | `main.blood:421-450`; `api.blood:439-487` |

### 2.2 Navigation, tabs, workspaces, agents

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Prefix-key model + dispatch order (direct bindings → prefix → pass-through; `shell/input.rs:610-739`; unsafe-direct rule `config/keybinds.rs:1110-1119`) | client | IMPL (P3b/P6c) | `client/keymaps.blood:62-75`; `main.blood:48-66`; proof `evidence/dispatch/dispatch.md` |
| Pane focus directional (prefix+h/j/k/l) + swap (prefix+shift+h/j/k/l) + close + zoom + split + move | client→API | IMPL (P6e) | `keymaps.blood:524-540`; `api.blood:400-649`; proof `evidence/pane-layout/` |
| Cycle panes (prefix+tab / prefix+shift+tab) — herdr cycles **within the focused tab** (`actions.rs:1058-1082`) | client→API | PARTIAL | venule cycles the FLAT pane list across tabs/workspaces (`keymaps.blood:514-521`) |
| last_pane (focus previous pane across workspaces/tabs; unset by default, `model.rs:429-430`) | client→API | GAP UG4 (small; unbound) | `PaneFocus` to `previous_pane_id` (`actions.rs:1084-1097`) |
| Tab navigation: next/prev tab (prefix+n/p — herdr = TabFocus within workspace, `actions.rs:975-991`), switch tab digits (prefix+1..9), rename (prefix+shift+t), new (prefix+c), close (prefix+shift+x), move (unset by default) | client→API | PARTIAL | venule: rename/new/close IMPL (`keymaps.blood:538-547`); next/prev/digits ≈ flat pane cycle (**UG2** — Lucas flips 2 tabs daily); move GAP (unbound) |
| Tab move (move_tab_previous/next → `TabMove`, `actions.rs:993-1017`; unset by default) | client→API | GAP UG2 (unbound in Lucas config) | |
| prompt_new_tab_name (default true; **Lucas: false**, config.toml `[ui]`) | client | IMPL (matches Lucas) | venule prefix+c creates without prompting — matches his config |
| Workspace management: new (prefix+shift+n), rename (prefix+shift+w), close (prefix+shift+d), workspace_picker (prefix+w), switch/prev/next workspace, switch_workspace digits (unset) (`model.rs:346-395`; `actions.rs:930-966`) | client→API | **GAP UG3** | all report "no venule action: <field>" (`main.blood:1148-1151`); Lucas has 2 workspaces |
| Navigate mode (prefix+w → Navigate mode: sidebar navigation surface, direct h/j/k/l pane focus, workspace preview, esc/ctrl+[ exit; `input.rs:716-719,751+`; `actions.rs:151-159`; `state.rs:274`) | client | **GAP UG3** | venule has no navigate mode (`keymaps.blood:68-71`) |
| Go To / session navigator overlay (grouped agents+terminals rows, filters blocked/working/idle/done, left/right jump workspaces; changelog 0.9.2 #4384; `state.rs:325-343`; `aggregate_navigation.rs`) | client | N/A for Lucas | Lucas disabled `goto = []` and replaced prefix+g with omni; venule maps goto→picker fallback (`keymaps.blood:539`) which his config disables |
| Agent panel: agent.list-based rows, sort (spaces/priority, `model.rs:1005-1006`), status indicators dots/symbols (`model.rs:1008-1009`), collapsed groups, scroll, stale handling; next/prev/focus agent (`actions.rs`; `agent_sidebar.rs`) | client | PARTIAL (P3a client.patch baseline) | venule lists ALL panes with icon/title/status (`sidebar.blood:1-65`); next/prev_agent → pane cycle, focus_agent → pane select (`keymaps.blood:506-521`); sort/indicator/collapsed-group config not honored (**UG13** fidelity items) |
| Sidebar toggle (prefix+b) + collapsed mode (`sidebar_start_collapsed`/`collapsed_mode`, `model.rs:940-945`) | client | IMPL (P3a) | `main.blood:810-813`; collapsed-mode config not honored (small) |
| Agent sidebar content: machine grouping, product icons (Huginn U+EDEA/Pi π/Claude ✳/Codex/OMP), status labels (working/blocked/input/done/idle/unknown/stale), title chain | client | IMPL (P3a) | `sidebar.blood:37-65`; rows 6-8 proven (`ACCEPTANCE.md`) |
| Sidebar workspace rows: configured token rows — `$host_load`, `$host_storage` (host-summary plugin tokens), `state_icon`, `workspace`, `branch`, `git_status` (↑/↓ ahead/behind) (`shell/sidebar.rs:674-690`; `ui/sidebar.rs:106-233`; `ClientShellWorkspace.tokens/branch/git_ahead_behind`, `wire.rs:1021-1035`; Lucas config `[ui.sidebar.spaces] rows`) | client | P6i PLANNED (host-summary tokens) | **scope-check:** Lucas's rows also include `state_icon`/`branch`/`git_status` — confirm P6i covers all four token kinds, not just $host_* |
| Agent notifications delivery plumbing (`SemanticNotification` lane, `wire.rs:1455-1458`) | client | P6i PLANNED | venule's endpoint skips the tag (`endpoint.blood:506-533` handles only tags 20/13) |

### 2.3 Copy mode, search, selection

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Copy mode: entry (prefix+[ …), arrows/hjkl, PageUp/Down, ctrl+b/f/u/d, g/G, 0/$/^/home/end, v/space+V selection, y/enter copy, q/esc exit (`shell/copy_mode.rs:104-262`) | client | IMPL (P6b) | `DESIGN-p6b-copy-mode.md`; proof `evidence/copy-mode/` |
| Copy path: pbcopy first, OSC 52 BEL fallback (`selection.rs:355-373,425-427`) | client | IMPL (P6b) | `client/clipboard.blood:1-45,50-115` |
| Copy-mode search `/ ? n N` (literal, case rule, strict origins, wrap, centered 1024-window, exact total, two-tier highlight, y-match fallback) (`copy_mode.rs:229-232`; `DESIGN-p6d-search.md`) | client (herdr: server-side `pane.copy_search`) | IMPL (P6d, client-side over snapshot) | `client/search.blood`; proof `evidence/search/` |
| Word/paragraph motion w/b/e/W/B/E/{/} (delegates to `pane.copy_motion`, `copy_mode.rs:229-256`) | client→API | P6i PLANNED | |
| Search-prompt editor keys (TextEditor: arrows/ctrl-u/ctrl-k etc., `route_copy_search_prompt_key`, `copy_mode.rs:265+`) | client | P6i PLANNED | |
| Live scrollback updates during copy mode (content_revision; changelog 0.9.2 #3812) | client | P6j PLANNED | venule snapshots at entry (`PROGRESS.md` P6b deferred) |
| Full-history scope: herdr searches/scrolls the FULL retained history (server `advanced.scrollback_limit_bytes` default 10MB, `model.rs:1053-1059`); venule caps at 1000-line `pane.read recent` snapshot (`api.blood:141-196`; P6b/P6d documented divergence) | client | **GAP UG19 (scope-check vs P6j)** | agent-log workflows can exceed 1000 lines |
| Mouse selection + copy-on-select (default true, `model.rs:952-953`) + selection autoscroll (`mouse.rs:4-6`; `scroll.rs`) + word selection double/triple-click (`word_selection.rs:1-40`) | client | P6h PLANNED — **scope-check** | P6h task text says "mouse"; confirm selection/autoscroll/word-selection are in scope |
| edit_scrollback (prefix+e → open scrollback in $EDITOR; `actions.rs:1106-1108` → `pane.edit_scrollback`) | client→API | **GAP UG4** | daily-useful for long agent output |
| clear_pane (unbound by default; `actions.rs:1103-1105` → `pane.clear`; changelog 0.9.2 #4383) | client→API | GAP UG4 (unbound) | |

### 2.4 Input

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Raw-key decode → normalized label space (`src/input/parse.rs`; `raw_input.rs` framer) | client | IMPL (P3b/P6a) | `keymaps.blood:22-38,131+` |
| Keystroke pass-through: printable → `pane.send_text`, named → `pane.send_keys` (`wire.rs:58-186`; `api/schema/panes.rs:326-345`) | client→API | IMPL (P6a) | proof `evidence/parity/parity.md` |
| Double-prefix send (second prefix → literal prefix to pane; `input.rs:694-698`) | client | IMPL (P6c) | `main.blood:58-64` |
| Bracketed paste (DECSET 2004; `raw_input.rs:58-60`) | client | P6i PLANNED | |
| Kitty keyboard protocol fidelity (Press/Repeat/Release, shifted codepoint, modifyOtherKeys; `wire.rs` ClientKeyKind; `shell/tests/input_conformance.rs:1-11`) | client | P6j PLANNED | ctrl+alt chords best-effort today (`keymaps.blood:33-38`) |
| Modal paste into prompts: ctrl+V / cmd+V (macOS) inserts host clipboard into active text prompts (`input.rs:26-38,549-608`) | client | P6i scope-check (prompt editor keys) | venule prompts have no paste |
| IME composition + forced IME anchor cursor + `reveal_hidden_cursor_for_cjk_ime`/`cjk_ime_agents`/`cjk_ime_cursor_shape` (defaults false/empty, `model.rs:1088-1112`) + `switch_ascii_input_source_in_prefix` (`model.rs:1113-1120`; `shell/composition.rs`; `input_source.rs:15-22`) | client | GAP UG14 (niche) | Lucas: da-DK keyboard, no CJK IME configured |
| Windows VT input (`input/windows_vti.rs`) | client | N/A | macOS-only scope (`ARCHITECTURE.md` non-goals) |

### 2.5 Mouse (P6h — planned; full surface for scope-check)

herdr's mouse surface (`shell/mouse.rs`, 2402 lines): click-to-focus panes/
tabs/workspaces/sidebar; wheel scroll (`mouse_scroll_lines` default 3,
`model.rs:960-961`) incl. selection autoscroll; drag-resize panes + drag-
split (`ClientChromeDrag::PaneSplit`, `DESIGN-p6e` §5); sidebar width drag
(`mouse.rs:10-24`) + sidebar section split drag (`mouse.rs:26-38`);
scrollbar grab/drag (`mouse.rs:40-51`); right-click context menus on
workspace/tab/pane chrome (`mouse.rs:1842-1864`; `overlays.rs:165+`);
global menu (`mouse.rs:1404,2045`; `global_menu.rs:24-50`: settings/keybinds/
reload/what's-new/detach); link hover + click (OSC 8; `link_hover.rs:1-40`;
`pane.link.resolve/activate`, `api/schema.rs:170-173`; plugin links get
first pick, changelog 0.9.4 #4874); word selection; copy-on-select; SGR
pixel mouse (`wire.rs` pixel_mouse flags; changelog 0.9.4 #4750); right-
click passthrough modifier (`model.rs:146-186`); mouse-capture negotiation
(`ServerMessage::MouseCapture`, `wire.rs:1438-1445`; `effective_mouse_capture`
`terminal_setup.rs`); machine-diagnostic hover badges
(`machine_diagnostics.rs:1-40`).
**Status: P6h PLANNED (running). Scope-check:** chrome items (context/
global menus, link hover, word selection, copy-on-select, scrollbar drag,
sidebar drags, pixel mouse) must be confirmed in P6h scope; if P6h covers
only click/wheel/drag-resize, the rest becomes unplanned.

### 2.6 Colors, themes, graphics

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Pane content colors | client | IMPL (P6f) | see 2.1 |
| TUI chrome themes: 18 built-ins (catppuccin default; `config/theme.rs:4-47`), `[theme.custom]` token overrides (`theme.rs:55-67`), `auto_switch` light/dark (`theme.rs:64-67`), `ui.accent` (`model.rs:1013-1015`), settings-overlay theme picker with live preview (`state.rs:365-390`) | client | **GAP UG6** | Lucas: `theme.name = "catppuccin"` (default). venule chrome colors hardcoded (`sidebar.blood:27-30`); `[theme]` parsed but not acted on (`config.blood:41-45`) |
| Kitty graphics | client | P6j PLANNED | see 2.1 |

### 2.7 Notifications, sound, toasts

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Semantic notifications: NeedsAttention 8s / Finished 5s / UpdateInstalled 3s / Custom 5s, queue ≤8, validation, visible+queued (`shell/notification_policy.rs:1-80`) | client | P6i PLANNED ("agent notifications") | |
| Sounds: done.mp3/request.mp3 embedded, afplay on macOS, per-agent overrides, `HERDR_DISABLE_SOUND` (`sound.rs:1-60`; `config/sound.rs:11-58`; **enabled by default** `config/sound.rs:154-164`; Lucas has no `[ui.sound]` override → enabled) | client | P6i PLANNED (scope-check sound) | Lucas currently hears herdr sounds on agent done/blocked — venule is silent today |
| System (desktop) toasts: `ui.toast.delivery = "system"` (**Lucas's setting**, `model.rs:64-69`; `platform/macos.rs:746-765` terminal-notifier→osascript) | client | P6i PLANNED (scope-check) | |
| herdr in-TUI toasts (position config, `model.rs:71-79`) | client | N/A | Lucas: delivery=system |
| Clipboard toast / copy feedback (default enabled, bottom-center; `model.rs:214-218`; `ui/status.rs:14-60`) | client | P6i scope-check | venule: status-line note "yanked N lines" (approximation) |
| terminal notifications OSC 9 / OSC 99 backends (ghostty/iterm2/kitty/wezterm; `terminal_notify.rs:1-50`) | client | P6i scope-check (delivery backend) | Lucas: system |
| open_notification_target (prefix+o → focus the visible notification's target; `model.rs:377-379`; `actions.rs:65-68`) | client | P6i scope-check | companion binding to notifications |
| Terminal bell: pane-originated BEL → outer terminal bell (`ServerMessage::TerminalBell`, `wire.rs:1430-1436`) | client | **GAP UG7 (small)** | venule drops BEL |
| Window title: outer terminal title `{hostname}: {workspace}` (`config/window_title.rs:4-6`; `ui.window_title` `model.rs:995-997`; `ServerMessage::WindowTitle` `wire.rs:1425-1430`; agent-driven `client.window_title.set/clear` `api/schema.rs:66-69`) | client | **GAP UG7 (small)** | venule never writes OSC 0 (grep: no `]0;` in `client/`) |

### 2.8 Session, persistence, lifecycle

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Session persistence: `session.json`, `sessions/`, `session-snapshots/` (48 snapshots, changelog 0.9.2 #4320), `HERDR_SESSION`, `session attach` CLI (`session.rs:1-60`; live dirs confirmed in `~/.config/herdr/`) | server | INHERITED | venule connects to the same running server |
| Agent resume on restore (`resume_agents_on_restore` default true, `model.rs:267-275`; `agent_resume.rs:1-50`; per-agent startup delay) | server | INHERITED | |
| Auto-start server when `herdr` runs (client+server binary) | client/cli | workflow divergence (UG7 note) | venule requires a running server; "no panes to attach to (pane.list failed or the server has none)" (`main.blood:170`), exit 3 |
| Graceful ServerShutdown + server-unreachable error screen (`client/mod.rs:10-11,384-389,1780-1783`) | client | **GAP UG7 (small)** | venule: swallowed IoError on drain (`main.blood:295-299`), "no panes — q to quit" (`main.blood:1301`) |
| Chrome-preferences persistence: sidebar width/section split/collapsed/sort/collapsed groups per endpoint (`shell/preferences.rs:20-51`, state-dir JSON) | client | **GAP UG13** | venule: nothing persists across runs |
| Layout save/restore (server persist.rs; live handoff `server.live_handoff`, `update.rs` handoff flow) | server | INHERITED | |

### 2.9 Plugin host

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Plugin system: startup/actions/events, `plugins.json` + manifest validation (Lucas: automatic-rename 0.15.0, omni 0.17.2, host-summary 1.0.0) | server | INHERITED | plugins keep running regardless of client (documented boundary, `PROGRESS.md` P3b row 11) |
| herdr-automatic-rename (tab/pane naming policy, NAME_TABS, agent-on-border) | server | INHERITED | not reimplemented (documented, `PROGRESS.md` P3b) |
| huginn.host-summary (sidebar `$host_load`/`$host_storage` tokens) | server (data) + client (render) | P6i PLANNED (token render) | data is server-pushed (`ClientShellWorkspace.tokens`, `wire.rs:1030`) |
| Plugin panes/popups: omni picker popup renders + takes input + close detection (P6g) | client | IMPL (P6g) | `endpoint.blood:1-60,407-505,659-763`; real omni v0.17.2 UI rendered from `PaneSurface`, keystrokes via `ClientShellPopupInput`, proof `evidence/command-bindings/command-bindings.md` |
| Plugin management UI (settings→integrations section; `herdr plugin install/update/link/...` CLI; `plugin.list/action.*/pane.*` API `api/schema.rs:210-240`) | client/settings + server | GAP UG5 (settings section) / INHERITED (CLI) | |

### 2.10 Shell command bindings

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| `[[keys.command]]` prefix bindings (types Shell/Pane/Popup/PluginAction, `wire.rs:991-1003`) executed via herdr's own client-shell path (`command.invoke`; `DESIGN-p6g` §1.2) | client→endpoint | IMPL (P6g) | Lucas: 1 binding (prefix+g → omni picker). Fallback to built-in picker when endpoint degraded (`main.blood:874-902`; `DESIGN-p6g` §3.5) |

### 2.11 Release notes, announcements, updates

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Update checks: hosted manifest (`update.rs:1-50`; `[update]` `model.rs:33-48`), `update_available` pushed via endpoint snapshot (`wire.rs:925-928`) | server (check) + client (display) | GAP UG10 (display) | Lucas updates via nix; data available, never shown |
| Release-notes overlay on startup ("what's new"; `release_notes.rs:1-45`; `release-notes.json` present in `~/.config/herdr/`; `ui/release_notes.rs`; dismiss API `api/schema.rs:63-65`) | client | GAP UG10 | |
| Product announcements (`product_announcements.rs:1-45`; dismiss API) | client | GAP UG10 | |
| Global menu (settings/keybinds/reload/what's-new/detach; mouse-triggered; `global_menu.rs:24-50`; update badge `render.rs:214-218`) | client | GAP UG10 / P6h scope-check | |
| `herdr update` flow (server stop + live handoff + install; `update.rs`) | cli/server | INHERITED | |

### 2.12 Worktrees

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Worktree TUI: new_worktree (prefix+shift+g default), open_worktree, remove_worktree (unset) + create/open/remove overlays (`model.rs:348-356`; `shell/worktrees.rs:46+`; `worktree_overlays.rs`; `state.rs:395-439`) | client→API (`worktree.*`, `api/schema.rs:93-101`) | **GAP UG11** (niche) | Lucas: only new_worktree bound by default; worktree plugin events are server-side (inherited) |
| Worktree info in sidebar (`ClientShellWorkspace.worktree`, `wire.rs:1031,1037-1042`) | client | GAP UG13 (small; part of sidebar fidelity) | |
| Worktree server management (checkout creation, slugs, prune; `worktree.rs:1-50`; `[worktrees] directory` default `~/.herdr/worktrees` `model.rs:870-874`) | server | INHERITED | |

### 2.13 Clipboard text + images

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Clipboard text copy (pbcopy/OSC 52; `selection.rs:355-373`) | client | IMPL (P6b) | `clipboard.blood` |
| OSC 52 forwarding from server panes to host (`ServerMessage::Clipboard`, `wire.rs:1420-1424`; `clipboard_forwarding.rs:1-17`) | client | GAP (small; part of UG7) | pane-originated OSC 52 writes (e.g. from apps) don't reach the host clipboard in venule — venule renders text only |
| Clipboard images: local clipboard image → remote server bridge (`ClientMessage::ClipboardImage`, `wire.rs:478-487`; `clipboard_images.rs:1-60`; `remote_image_paste` default ctrl+v `model.rs:389-390`) | client | GAP UG12 (niche) | remote/SSH feature; Lucas local-only |
| `platform::read_clipboard_text` for modal paste | client | P6i scope-check | see 2.4 |

### 2.14 Remote / SSH endpoints

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Saved machines / remote endpoints in sidebar (machine grouping beyond local; `remote.rs:1-60`; `shell/endpoints.rs`; `machine_diagnostics.rs`; `ClientEndpointId`) | client+server | **GAP UG12** (niche for Lucas) | Lucas: single local machine (`evidence/sidebar-evidence.md`: machine = gethostname) |
| `herdr --remote`, remote-api-bridge, ssh agent forwarding, machine add/status/reconnect (changelog 0.9.2/0.9.4) | cli/server | INHERITED | |
| Remote chrome-preferences persistence (`preferences.rs:53+`) | client | GAP UG13 (with UG12) | |

### 2.15 Overlays and chrome miscellany

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| Help overlay (prefix+?; keybind list + search; `state.rs:339-343`; `actions.rs:50-58`) | client | **GAP UG5** | |
| Settings overlay (prefix+s; sections theme/indicators/sound/toast/integrations; `state.rs:365-390`; `shell/settings.rs:350+`) | client | **GAP UG5** | |
| Onboarding overlay (first run; `ui/onboarding.rs`) | client | N/A | Lucas: `onboarding = false` |
| Confirm-close dialog (workspace close; last-tab close, changelog 0.9.2 #4379 / 0.9.4 #5143; `confirm_close` default true `model.rs:965-966`) | client | **GAP UG9** | venule closes tabs without asking |
| Rename prompts: tab IMPL; workspace/pane GAP (`state.rs:293-315` ClientRenameTarget) | client | PARTIAL | tab rename P3b (`evidence/rename-session.log`) |
| Mode bar (PREFIX/COPY/NAVIGATE/RESIZE indicators, hints, endpoint error, update badge; `shell/render.rs:31-100,214-218`) | client | PARTIAL | venule status line approximates (`render.blood:54-60`; `main.blood:1171-1180`) |
| Endpoint error display (`ClientShellError`, `wire.rs:1462-1464`; `endpoint_error` in mode bar) | client | GAP UG7/UG10 (small) | |
| Mobile layout ≤64 cols (`mobile.rs`; `mobile_width_threshold` default 64 `model.rs:948-949`) | client | GAP UG15 (niche) | |
| Attach mode (direct ANSI terminal attach; `attach.rs`; `run_terminal_attach` `client/mod.rs`) + terminal session control/observe (`terminal_sessions.rs`; changelog 0.9.2 #4685) | client | GAP UG16 (niche) | venule replaces the main TUI only |
| Indexed keybind config (tabs/workspaces/agents modifier combos; `model.rs:859-868`; Lucas uses focus_agent override) | client | N/A | venule handles digits directly |
| Multiple prefix keys / `extra_prefixes` (changelog 0.9.2 #4653; `model.rs:478-486`) | client | N/A | parser handles arrays (`config.blood:29-33`); Lucas single prefix |
| Config diagnostics at startup (`config_diagnostic` in snapshot, `wire.rs:921-922`; reload report `model.rs:293-311`) | client | PARTIAL | venule reports its own parse errors in the status note |

### 2.16 Config parity

| herdr feature (evidence) | C/S | venule status | Notes |
|---|---|---|---|
| config.toml parsing (client-relevant subset) | client | IMPL (P3b row 10) | `config.blood:1-45`; live canonical parse `evidence/config-dump.txt` (22 entries, 1 command bind, 10 keybind overrides) |
| [keys] overrides + conflict rules (user-before-default; `keybinds.rs:1099-1119`) | client | IMPL (P3b/P6c) | `keymaps.blood:62-75`; resize_mode/reload_config collision mirrored (`DESIGN-p6e` §1.1) |
| Non-keys sections acted on (theme/ui/terminal/session/toast/sound/worktrees/remote/update/experimental/advanced/onboarding) | client | GAP (various UGs) | parsed into `entries`, not acted on (`config.blood:41-45`) |
| reload_config: herdr = server.reload_config (endpoint) + client reload + surface invalidation + reload report (`actions.rs:69-79,821-831`) | client→endpoint | PARTIAL | venule reloads only its own key table (`main.blood:814-819`) — **GAP UG8** |

## 3. Unplanned gaps (deliverable b) — with size (c)

Excludes everything P6h/i/j cover (mouse, host-summary tokens, bracketed
paste, CJK/emoji width, copy-mode word motion + prompt editor keys, agent
notifications, kitty graphics, live scrollback, modified-chord/kitty-protocol
input fidelity).

| UG# | Gap | herdr evidence | venule evidence | Size | Criticality |
|-----|-----|----------------|-----------------|------|-------------|
| UG1 | Tiled desktop view: simultaneous multi-pane rendering + tab bar + pane chrome (borders/gaps/scrollbars/zoom indicator) + full mode bar | `composition.rs:34-37`; `state.rs:57-62`; `tabs.rs`; `ui/scrollbar.rs`; `render.rs:31-100` | `render.blood:4-84`; `main.blood:1300-1317`; `endpoint.blood:411-412` (surface discarded) | **L** | **Daily/critical** — the defining herdr surface; Lucas runs 8 panes/2 workspaces |
| UG2 | Tab-level navigation semantics: prefix+n/p = tabs-in-workspace (herdr `actions.rs:975-991`), digits = tabs, tab move; venule conflates tabs with flat pane cycling | `actions.rs:975-1017`; `keymaps` next_tab field | `keymaps.blood:514-521` (all four nav fields → Cycle) | M | **Daily/high** — Lucas flips 2 tabs daily |
| UG3 | Workspace surface: new/rename/close workspace, workspace_picker, Navigate mode, workspace-scoped nav | `model.rs:346-395`; `actions.rs:151-159`; `input.rs:716-719` | `keymaps.blood:551` (Recognized); `main.blood:1148-1151` | M | Daily/medium — 2 workspaces; ops missing, nav works via flat cycle |
| UG4 | Pane utility bindings: rename_pane (prefix+shift+p), edit_scrollback (prefix+e), clear_pane, last_pane | `actions.rs:1103-1108`; `keybindings.rs:38-40,58` | `keymaps.blood:551` Recognized | S | Medium (edit_scrollback daily-useful for agent logs) / low others |
| UG5 | Help overlay (prefix+?) + Settings overlay (prefix+s: theme/indicators/sound/toast/integrations) | `state.rs:339-343,365-390`; `actions.rs:50-63` | Recognized; `evidence/keymap-session.log` ("no venule action" pattern) | M | Low-medium |
| UG6 | Theme system: 18 built-ins + custom tokens + auto light/dark + accent + host theme query | `config/theme.rs:4-67`; `model.rs:1013-1015`; `terminal_theme.rs:52-60` | `config.blood:41-45` (parsed, not acted on); hardcoded chrome `sidebar.blood:27-30` | S | Cosmetic (Lucas = default catppuccin) |
| UG7 | Outer-terminal integration + lifecycle: window title OSC 0 (`window_title.rs:4-6`), terminal bell (`wire.rs:1430-1436`), host cursor (`model.rs:955-956`), redraw-on-focus (`model.rs:963-964`), OSC 52 forwarding (`clipboard_forwarding.rs`), graceful ServerShutdown/unreachable (`client/mod.rs:10-11`), server auto-start workflow | cited left | no `]0;`/bell in `client/`; `main.blood:170,295-299,1301` | S | Low (cosmetic/visible) |
| UG8 | reload_config must also call server.reload_config + show the reload report | `actions.rs:69-79,821-831` | `main.blood:814-819` (client-only) | S | Small-medium (config edits via nix, then reload) |
| UG9 | Confirm-close dialog (workspace close; last-tab close) | `model.rs:965-966`; changelog 0.9.2 #4379, 0.9.4 #5143 | `main.blood` CloseTab → immediate `tab.close` | S | Small (mispress safety; Lucas confirm_close=true) |
| UG10 | Update/what's-new/release notes/product announcements/global menu | `update.rs:1-50`; `release_notes.rs`; `product_announcements.rs`; `global_menu.rs:24-50`; `wire.rs:925-938` | `endpoint.blood:187-193` (snapshot: only focused ids + commands) | S | Niche |
| UG11 | Worktree TUI (bindings + create/open/remove overlays) | `model.rs:348-356`; `shell/worktrees.rs`; `worktree_overlays.rs` | Recognized | S | Niche (unbound in Lucas config) |
| UG12 | Remote/SSH machines: sidebar machine grouping beyond local, remote panes, remote image paste (ctrl+v), clipboard-image bridge, machine diagnostics | `remote.rs`; `shell/endpoints.rs`; `clipboard_images.rs:1-60`; `machine_diagnostics.rs` | local-only machine (`sidebar.blood:11-19`) | M | Low for Lucas today (single machine); headline herdr feature |
| UG13 | Chrome-preferences persistence + agent-panel fidelity (sort/indicators/collapsed groups/agent-only rows) | `preferences.rs:20-51`; `model.rs:1005-1009`; `agent_sidebar.rs` | nothing persists; `sidebar.blood` all-panes model | S | Small |
| UG14 | IME/composition + CJK-IME cursor reveal + ASCII input-source switching | `shell/composition.rs`; `model.rs:1088-1120`; `input_source.rs:15-22` | none | S | Niche (da-DK; defaults off) |
| UG15 | Mobile layout ≤64 cols | `shell/mobile.rs`; `model.rs:948-949` | none | S | Niche |
| UG16 | Attach / observe / control client modes | `attach.rs`; `terminal_sessions.rs` | n/a | S | Niche |
| UG17 | (folded into UG13) — kept separate for traceability: agent panel shows agents only, with sort/indicator config; venule lists all panes | `agent_sidebar.rs`; changelog 0.9.2 #4535 | `sidebar.blood:19-24` (documented all-panes choice) | S | Small (intentional scope) |
| UG18 | Mid-session resize → re-declare surface size (ClientShellResize) so pane PTYs reflow | `client_transport.rs:1154-1174`; `headless.rs:2229+`; `headless/tests/mod.rs:5163-5175` | one-shot hello (`endpoint.blood:282-306`; `main.blood:222`); SIGWINCH local-only (`main.blood:283-289`) | M | **Daily/medium-high** — VERIFY pane sizing at hello; if confirmed, panes keep stale dimensions after every terminal resize |
| UG19 | Full-history copy/search scope (1000-line snapshot cap vs server full history) | `model.rs:1053-1059` (scrollback 10MB); `copy_mode.rs` (server-side history) | `api.blood:141-196` (recent ≤1000); P6b/P6d documented | S | Small-medium; **scope-check vs P6j "live scrollback"** |

P6-scope-check items (not counted as gaps): mouse chrome (context/global
menus, link hover, word selection, copy-on-select, scrollbar/sidebar drags,
pixel mouse — confirm in P6h); open_notification_target + clipboard toast +
sound + system-toast delivery (confirm in P6i "agent notifications");
sidebar token kinds state_icon/branch/git_status (confirm in P6i "host-
summary tokens"); full-history scope (confirm vs P6j).

## 4. Proposed phase plan (deliverable d)

Ordered by drop-in importance. Dependencies: P7's tiled rendering consumes
what P6g already connected (endpoint surface decode exists —
`endpoint.blood:407-505`); UG18 is a prerequisite for correct P7 geometry
and is listed as a P8 quick-win but should land WITH or before P7a.

- **P7 (L) — Desktop view model.** Closes UG1 + UG2.
  - P7a: render the active tab's tiled surface from the endpoint PaneSurface
    main frame (stop discarding it — `endpoint.blood:411-412`), with
    per-pane rects, borders, focus highlight, zoom indicator; alternatively
    (fallback) compose per-pane `pane.read` at server-reported rects
    (`pane.layout`/`pane.neighbor`/`pane.edges` APIs, `api/schema.rs:150-168`).
    Include tab bar rendering (labels, focused tab, " Z" zoom suffix —
    `tabs.rs:374-380`) and the mode bar. Land UG18 (ClientShellResize on
    SIGWINCH) with it — geometry correctness depends on it.
  - P7b: tab-level navigation semantics — next/prev_tab → TabFocus within
    the focused workspace; switch_tab digits → tabs; cycle_pane_* scoped to
    the focused tab; move_tab_previous/next → TabMove; workspace-aware
    selection/cycling.
- **P8 (M) — Workspace + chrome + quick-wins.** Closes UG3, UG4, UG5, UG8,
  UG9 (+UG18 if not landed in P7a).
  - Workspace actions (create/rename/close + confirm-close dialog),
    workspace_picker, Navigate mode (or a scoped lighter version),
    workspace-scoped prev/next.
  - Pane utility bindings: rename_pane, edit_scrollback, clear_pane,
    last_pane (all one-API-call wrappers; `actions.rs:1084-1108`).
  - server.reload_config wiring + reload-report display.
  - Help overlay + Settings overlay (settings can start minimal: theme
    picker + indicator/sound/toast toggles + integrations list).
- **P9 (S) — Terminal integration + persistence.** Closes UG6, UG7, UG13.
  - Theme system (catppuccin default palette for chrome; custom tokens;
    auto light/dark via host theme query; accent).
  - Window title (OSC 0 "{hostname}: {workspace}" + updates), terminal
    bell, host cursor policy, redraw-on-focus, OSC 52 forwarding,
    graceful ServerShutdown/unreachable UX, chrome-preferences persistence,
    agent-panel fidelity items (sort/indicators/collapsed groups).
- **P10 (S, optional/defer) — Ecosystem + niche.** Closes UG10, UG11,
  UG12, UG14, UG15, UG16.
  - Update/what's-new/release notes/product announcements + global menu
    (coordinate with P6h if the menu is mouse-delivered).
  - Worktree overlays + bindings.
  - Remote machines (only if Lucas plans multi-machine; otherwise defer
    indefinitely — it is the largest remaining "headline feature" loss).
  - IME/composition, mobile layout, attach/observe modes.

## 5. VERDICT (deliverable e)

**After P6h/i/j land, venule is NOT a complete drop-in replacement.**

What P6h/i/j will deliver: mouse (scope-check caveat), agent notifications
+ sound + system toasts, host-summary sidebar tokens, bracketed paste,
CJK/emoji width, copy-mode word motion + prompt editor keys, kitty
graphics, live scrollback in copy mode, modified-chord/kitty-protocol input
fidelity. With those, venule's input fidelity, notification behavior,
sidebar data and copy/search experience will match herdr closely.

What remains (exactly):

1. **The desktop view model (blocking).** herdr shows the tab bar plus all
   panes of the focused workspace tiled simultaneously, with borders,
   scrollbars, gaps and a mode bar; venule shows one pane at a time. Lucas
   runs 8 panes across 2 workspaces — in herdr he sees 4 panes at a glance
   per workspace; in venule he sees 1. This is daily-visible and is not
   covered by any P6 phase. (UG1 — L.)
2. **Tab semantics (blocking for "lose nothing").** prefix+n/p switch tabs
   in herdr; in venule they cycle the flat pane list across tabs. Tab
   move/digits semantics differ. (UG2 — M.)
3. **Workspace operations.** No new/rename/close workspace, no
   workspace_picker, no Navigate mode. Navigation across workspaces works
   only via flat pane cycling. (UG3 — M.)
4. **A tail of smaller items:** edit_scrollback/rename_pane/clear_pane
   (UG4), help/settings overlays (UG5), themes (UG6), window title/bell/
   cursor/lifecycle UX (UG7), server-side config reload (UG8),
   confirm-close (UG9), update/what's-new/menu (UG10), worktrees (UG11),
   remote machines (UG12), chrome persistence + agent-panel fidelity
   (UG13/UG17), IME/mobile/attach modes (UG14-16), resize reflow (UG18 —
   verify; if real, panes keep stale PTY dimensions after every terminal
   resize), full-history copy/search scope (UG19 — scope-check vs P6j).

**Bottom line:** after P6h/i/j, venule is a highly capable single-pane
herdr client — not a drop-in for herdr's TUI. After P7+P8 it becomes a
functional drop-in for Lucas's daily workflow (tiled workspace view, tab +
workspace semantics, pane utilities, config reload, safety dialogs); P9/
P10 close the cosmetic and niche remainder. The single largest remaining
item is the tiled desktop view (UG1), and the cheapest high-value fix
along the way is UG18 (resize reflow).

## Appendix A — herdr keybind field coverage matrix

All `KeysConfig` fields (`config/model.rs:336-475`; defaults
`model.rs:1120-1188`) → venule action (`client/keymaps.blood:504-551`) →
status. Lucas's live overrides from `~/.config/herdr/config.toml`.

| field | herdr default | Lucas override | venule action | status |
|---|---|---|---|---|
| prefix | ctrl+b | ctrl+b | prefixes | IMPL |
| help | prefix+? | — | Recognized | GAP UG5 |
| settings | prefix+s | — | Recognized | GAP UG5 |
| new_workspace | prefix+shift+n | — | Recognized | GAP UG3 |
| new_worktree | prefix+shift+g | — | Recognized | GAP UG11 |
| open_worktree | unset | — | Recognized | GAP UG11 (N/A unbound) |
| remove_worktree | unset | — | Recognized | GAP UG11 (N/A unbound) |
| rename_workspace | prefix+shift+w | — | Recognized | GAP UG3 |
| close_workspace | prefix+shift+d | — | Recognized | GAP UG3 |
| workspace_picker | prefix+w | — | Recognized | GAP UG3 |
| goto | prefix+g | `[]` (disabled) | Picker (fallback) | N/A (omni command takes prefix+g — P6g) |
| navigate_workspace_up/down | up/down | — | inert (no navigate mode) | GAP UG3 |
| navigate_pane_left/down/up/right | h/j/k/l | — | inert | GAP UG3 |
| detach | prefix+q | prefix+d | Quit | IMPL |
| reload_config | prefix+shift+r | prefix+r | ReloadConfig (client-only) | PARTIAL UG8 |
| open_notification_target | prefix+o | — | Recognized | P6i scope-check |
| previous_workspace | unset | — | CyclePrev (approx) | PARTIAL UG3 |
| next_workspace | unset | — | CycleNext (approx) | PARTIAL UG3 |
| previous_agent | unset | prefix+ctrl+k | CyclePrev (approx — panes, not agents) | PARTIAL |
| next_agent | unset | prefix+ctrl+j | CycleNext (approx) | PARTIAL |
| focus_agent | unset | prefix+ctrl+alt+1..9 | Select(digit) (approx) | PARTIAL |
| remote_image_paste | ctrl+v | — | none | GAP UG12 |
| new_tab | prefix+c | — | NewTab (focus:false — documented divergence) | IMPL |
| rename_tab | prefix+shift+t | — | RenameTab | IMPL |
| previous_tab | prefix+p | — | CyclePrev (flat panes) | PARTIAL UG2 |
| next_tab | prefix+n | — | CycleNext (flat panes) | PARTIAL UG2 |
| move_tab_previous | unset | — | Recognized | GAP UG2 (N/A unbound) |
| move_tab_next | unset | — | Recognized | GAP UG2 (N/A unbound) |
| switch_tab | prefix+1..9 | — | Select(digit) (flat panes) | PARTIAL UG2 |
| switch_workspace | unset | — | Select(digit) (approx) | PARTIAL UG3 (N/A unbound) |
| close_tab | prefix+shift+x | — | CloseTab (no confirm) | IMPL / UG9 |
| rename_pane | prefix+shift+p | — | Recognized | GAP UG4 |
| edit_scrollback | prefix+e | — | Recognized | GAP UG4 |
| clear_pane | unset | — | Recognized | GAP UG4 (N/A unbound) |
| copy_mode | prefix+[ | ["prefix+[","prefix+alt+[","prefix+alt+8"] | CopyMode | IMPL (P6b) |
| focus_pane_left/down/up/right | prefix+h/j/k/l | — | FocusPane{dir} | IMPL (P6e) |
| swap_pane_left/down/up/right | prefix+shift+h/j/k/l | — | SwapPane{dir} | IMPL (P6e) |
| cycle_pane_next/previous | prefix+tab / prefix+shift+tab | — | Cycle (flat panes; herdr stays in tab) | PARTIAL UG2 |
| last_pane | unset | — | Recognized | GAP UG4 (N/A unbound) |
| split_vertical | prefix+v | prefix+\| | SplitVertical | IMPL (P6e) |
| split_horizontal | prefix+minus | prefix+- | SplitHorizontal | IMPL (P6e) |
| close_pane | prefix+x | — | ClosePane | IMPL (P6e) |
| zoom | prefix+z | — | Zoom | IMPL (P6e) |
| resize_mode | prefix+r | (collides with reload_config — herdr disables resize mode; venule mirrors) | ResizeMode | IMPL (P6e) |
| resize_pane_left/down/up/right | unset | — | resize-mode keys h/j/k/l | IMPL (P6e) |
| toggle_sidebar | prefix+b | — | ToggleSidebar | IMPL (P3a) |
| indexed (tabs/workspaces/agents) | unset | — | digits handled directly | N/A |
| command | [] | prefix+g omni | Command{command,key} | IMPL (P6g) |
| (venule extension) | — | — | MovePane prefix+m (IFF free) | IMPL (P6e; herdr has no TUI move binding) |

## Appendix B — herdr user-visible features inherited server-side (venule gets free)

VT emulation + screen/scrollback buffers; session persistence + snapshots
(`session.json`, `sessions/`, `session-snapshots/`); agent resume on
restore; agent detection + status; plugin host (automatic-rename, omni,
host-summary data); worktree server management; update checks (data);
release-notes/announcement storage; terminal/shell policy (default_shell,
shell_mode, new_cwd); scrollback limit; events.subscribe/wait (API);
herdr CLI (pane/tab/workspace/agent/plugin/machine/session/api); remote
SSH server bridge; integration installs (codex/claude hooks); live handoff
during updates; synchronized output; headless sizing.

## Appendix C — evidence index

- venule committed proofs: `evidence/frames/` (P2), `evidence/sidebar-evidence.md` (P3a), and per-phase proof under `evidence/` (integration/P4, harness-parity/P5, copy-mode/P6b, command-bindings/P6g). *(Appendix C was truncated at the scout's output limit; this line completed by the orchestrator from the repo's actual evidence layout.)*