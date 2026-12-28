# Top divergences, ranked by visibility

1. **Sidebar shape and navigation** — venule presents a full-screen, fixed-width machine/workspace/pane list; herdr has a persistent sidebar with separate, configurable workspace and agent sections, scrolling, selectable rows, and sidebar interactions. Venule also keeps workspace grouping in its agent panel, while herdr’s agent panel is flat.
2. **Sidebar content and configuration** — venule’s workspace rows use a fixed layout and muted token styling; herdr resolves configurable token rows, agent-specific layouts, conditional token styles, and per-token colors. Venule’s agent rows also use a different label source/order than herdr’s configured token model.
3. **Remote sidebar state** — venule’s remote API data path is incomplete: its remote client uses local API transport for sidebar/selection data, while herdr’s sidebar is endpoint-aware and can show remote workspaces and agents.
4. **Workspace navigation** — venule’s Navigate view is a full-screen preview committed on Enter; herdr previews alongside the desktop and moves server focus during navigation.
5. **Overlays** — help lacks herdr’s searchable keybind editor; settings and other overlays use venule’s full-view frame contract rather than herdr’s floating popup behavior.
6. **Mouse interactions** — venule omits several herdr sidebar/workspace interactions, including row selection, sidebar sizing/section dragging, list scrollbars, and workspace reorder. Some additional gaps are documented in the mouse design.
7. **Rendering details** — venule always draws a mode/status row, truncates overflowing tabs rather than scrolling the tab strip, and redraws full frames instead of herdr’s cell-diff/synchronized-update path.
8. **Additional scoped gaps** — source notes identify further differences in search snapshot scope/Unicode handling, copy-mode refresh behavior, graphics emission, mobile switcher interaction, IME handling, and remote configuration/persistence. See the report for the evidence and proposed Blood-only fixes.

## Parity audit report

**Intended path:** `/Users/lucasfreytorreshanson/Desktop/code/venule/evidence/parity-audit-DIVERGENCES.md`

The available tools in this session were read-only and provided no file-writing capability, so I could not persist the report at that path. The report content follows.

---

# venule vs herdr v0.9.5 — source-grounded parity divergence audit

**Scope:** Read-only source audit of venule and pinned herdr source `.refs/herdr-src` at `2ecf19a9`. This is a source comparison, not a claim that every interaction was re-probed live. No code or live-server state was changed.

**Ranking:** Items are ordered approximately by frequency and visibility for daily TUI use. “Fix” suggestions are Blood-only; where a gap crosses the server/API boundary or requires unavailable platform behavior, that limitation is called out rather than hidden.

## 1. Sidebar — highest priority

### S1. Sidebar is a full-view toggle, not persistent alongside the tiled desktop

- **Expected (herdr):** The sidebar is rendered as a column beside the pane surface; its workspace and agent sections coexist with the desktop. `src/client/shell/composition.rs:344-352` composes the pane surface; `src/client/shell/sidebar.rs:149-153` and `src/client/shell/endpoint_sidebar.rs:183-191` render the sidebar in its allocated area.
- **Actual (venule):** The agent sidebar is a separate full-view frame. `client/sidebar.blood:427-455` builds a bordered rows-by-columns panel; `client/desktop.blood:284-324` builds the desktop frame separately. The P7 design explicitly records “No persistent sidebar column” (`DESIGN-p7-tiled-view.md`, §3).
- **Why:** Venule’s rendering contract treats sidebar and desktop as alternate full-screen views rather than regions of one composed layout.
- **Blood fix:** Add a desktop layout model with a sidebar-width allocation and render `sidebar_frame` into a clipped column beside the surface; reduce the declared surface width when the sidebar is open and re-declare the surface on width changes. Keep the existing full-view sidebar as an optional compact mode if desired.

### S2. Workspace section is pane-grouped, not herdr’s configurable workspace-token list

- **Expected:** Herdr builds workspace rows from configurable `ui.sidebar.spaces.rows`; token resolution and style rules are in `.refs/herdr-src/src/ui/sidebar.rs:390-427` and `.refs/herdr-src/src/ui/sidebar/tokens.rs:118-179`. The default composition can include state icon, workspace, branch, git status, and custom tokens.
- **Actual:** Venule hardcodes machine header, host-load/storage rows, workspace header, branch/git text, then pane rows in `client/sidebar.blood:427-507`. Token rendering is fixed and muted in `client/sidebar.blood:386-423`. `client/config.blood:13-45` says most `ui.*` entries are parsed for diagnostics but not acted on.
- **Why:** Venule ports a specific observed workspace-token arrangement rather than the configurable token resolver.
- **Blood fix:** Parse the supported `ui.sidebar.spaces.rows` matrix and resolve each token into typed row segments in Blood. Preserve configured order and implement available style attributes rather than unconditionally muting token rows.

### S3. Workspace row styling and state semantics differ

- **Expected:** Herdr highlights the focused workspace and styles workspace text/status/token segments according to palette and focus. `.refs/herdr-src/src/client/shell/sidebar.rs:347-405` renders token rows and applies focused/selected backgrounds; `src/ui/sidebar/tokens.rs` resolves token-specific styles.
- **Actual:** Venule’s workspace header is a separator-like line with status icon, while the actual pane row selection uses `>` and a custom row background (`client/sidebar.blood:262-325`, `427-507`). Group headers are not mouse-selectable in this model.
- **Why:** Herdr workspace rows are the navigation target; venule’s sidebar rows primarily map to pane selection.
- **Blood fix:** Represent workspace entries and pane/agent entries as separate typed selectable rows. Apply focused workspace styling and route selection to workspace focus without conflating it with pane selection.

### S4. Workspace list overflow truncates rather than scrolls

- **Expected:** Herdr calculates scroll metrics for variable-height workspace rows and renders a scrollbar (`.refs/herdr-src/src/client/shell/sidebar.rs:176-240`, `src/client/shell/endpoint_sidebar.rs:271-354`).
- **Actual:** Venule keeps the first visible lines and replaces the final available content row with `… +N more` (`client/sidebar.blood:471-481`).
- **Why:** Venule’s sidebar frame has no independent scroll offset or scroll hit region.
- **Blood fix:** Add a workspace scroll offset and row-height model in Blood; render a window of rows and a scrollbar indicator; wire wheel/drag/keyboard scrolling to that offset.

### S5. Agent panel grouping differs, and priority order is only within groups

- **Expected:** Herdr’s agent list is flat, ordered by snapshot order or global priority; `ordered_agent_pane_ids` is in `.refs/herdr-src/src/client/shell/agent_sidebar.rs:20-46`.
- **Actual:** Venule places agent rows under workspace headers; priority sorting is performed before grouping, then displayed within each group (`client/agentpanel.blood:31-39`, `150-245`).
- **Why:** Venule retained its earlier machine/workspace sidebar structure while changing the row source to agents-only.
- **Blood fix:** Make the agent panel a distinct flat list with its own header, scrolling, and ordering. Keep workspace grouping only in the workspace section.

### S6. Agent row content does not follow herdr’s configured token model

- **Expected:** Herdr builds rows from `ui.sidebar.agents` / per-agent overrides, with machine/workspace/tab/pane/agent/terminal-title/custom tokens. `.refs/herdr-src/src/client/shell/agent_sidebar.rs:176-258`, `262-296`; token resolution is in `src/ui/sidebar/tokens.rs:45-116`.
- **Actual:** Venule renders a single fixed icon/title/status row (`client/sidebar.blood:327-384`). `client/agentpanel.blood:232-267` supplies a label from `display_agent → name → agent → title`, then falls back to pane-title resolution.
- **Why:** The module ports status and ordering logic but not herdr’s configurable, multi-row agent-token layout.
- **Blood fix:** Parse agent sidebar row configuration and use token resolution for each `SnapshotAgent`; support per-agent row overrides and conditional display/style rules.

### S7. Agent fallback semantics differ for empty optional labels

- **Expected:** Herdr chains `Option` values with `.or(...)`; a present empty string stops the fallback chain (`.refs/herdr-src/src/client/shell/agent_sidebar.rs:176-196`).
- **Actual:** Venule decodes absent/null values to empty strings and intentionally chooses the first *non-empty* value (`client/agentpanel.blood:22-29`, `client/agentpanel.blood:98-107`).
- **Why:** The decoded representation does not preserve “missing” versus “present but empty.”
- **Blood fix:** Preserve option-presence bits in the Blood snapshot model and mirror herdr’s Option chain. Confirm whether empty labels are actually emitted by the server before changing visible behavior.

### S8. Workspace and agent list interaction is substantially narrower

- **Expected:** Herdr records workspace and agent hit regions and supports selection, scrollbars, workspace grouping toggles, and panel resizing (`.refs/herdr-src/src/client/shell/sidebar.rs:149-153`, `176-240`; `agent_sidebar.rs:90-168`).
- **Actual:** Venule’s P6h design explicitly defers sidebar/tab/agent-row clicks and scrollbar drag (`DESIGN-p6h-mouse.md`, §5.2-5.3); its sidebar rows are text rendered by `sidebar_frame`.
- **Why:** Mouse dispatch is built around the full-view frame and pane selection, not sidebar hit maps.
- **Blood fix:** Add hit testing over the composed sidebar, expose row geometry and section dividers, and route click/scroll/drag actions to existing workspace/pane APIs and local scroll state. Start with click-to-select and wheel scrolling.

### S9. Sidebar endpoint grouping and remote data can diverge

- **Expected:** Herdr’s endpoint sidebar renders a machine row per endpoint and endpoint-specific workspace/agent lists (`.refs/herdr-src/src/client/shell/endpoint_sidebar.rs:183-240`, `271-354`).
- **Actual:** Venule’s P10 design records that `api.blood` sidebar/selection reads still use the local `herdr.sock` while a remote surface can be active (`DESIGN-p10.md`, §5 deviations). Remote catalog parsing and machine-section helpers exist, but this data path is not fully endpoint-scoped.
- **Why:** The remote stdio bridge and local request/response API transport are separate paths.
- **Blood fix:** Route snapshot/workspace/pane/agent queries through the active endpoint abstraction; do not combine a remote surface with local selection inventory. If unavailable, show an explicit degraded-state indicator rather than local-looking data.

### S10. Status/icon text mapping has a deliberate mismatch in fallback sidebar mode

- **Expected:** Agent sidebar fallback maps unknown status to `"idle"` (`.refs/herdr-src/src/client/shell/agent_sidebar.rs:385-393`).
- **Actual:** The P3 fallback pane sidebar maps unknown/unrecognized status to `"unknown"` (`client/sidebar.blood:72-90`). The P10 agent model maps unknown to idle (`client/agentpanel.blood:46-54`).
- **Why:** The fallback and agent modes follow different baselines, one from the historical client.patch behavior and one from herdr’s agent panel.
- **Blood fix:** Ensure the actual mode used in normal startup is the agent-only model when snapshot agents exist; for the degraded fallback, choose and document whether herdr expects agent-like or pane-like unknown text. Don’t silently change the legacy pane label without a live comparison.

## 2. Tabs, workspaces, panes, and navigation

### T1. Tab strip truncates rather than scrolling

- **Expected:** Herdr scrolls the tab strip when it overflows (`.refs/herdr-src/src/client/shell/tabs.rs:7-20`, `max_tab_scroll` and tab rendering).
- **Actual:** Venule stops adding tab segments when the width budget is exceeded (`client/desktop.blood:53-70`).
- **Why:** Venule has no tab-strip scroll state.
- **Blood fix:** Add a horizontal tab-scroll offset, render the visible segment window, and ensure the focused tab is revealed after focus changes.

### T2. Venule always paints the mode/status bar

- **Expected:** Herdr’s mode bar is omitted in plain terminal mode when there is no endpoint error (`.refs/herdr-src/src/client/shell/render.rs:31-100`).
- **Actual:** Venule always renders a bottom mode/status row (`client/desktop.blood:24-35`, `284-324`).
- **Why:** Venule uses that row for notes and status feedback.
- **Blood fix:** Keep notes in a separate transient/status mechanism, and suppress the row in idle terminal mode when there is no message, matching herdr. Verify surface-height changes and lease behavior before changing geometry.

### T3. Navigate mode preview is full-view and does not move server focus live

- **Expected:** Herdr’s Navigate mode previews workspace/pane navigation and commits workspace focus on Enter; the mode is integrated with the tiled desktop (`.refs/herdr-src/src/client/shell/input.rs:751-925`, `workspace_navigation.rs:166-196`).
- **Actual:** Venule replaces the desktop with a full-view bordered preview and commits on Enter (`client/overlays.blood:25-33`, `63-107`; `DESIGN-p8.md`, §3.1).
- **Why:** Venule treats navigation as an overlay rather than a live layout mode.
- **Blood fix:** Render navigation preview in the composed sidebar/desktop layout and implement preview focus updates through the appropriate API if parity is desired. Preserve a clear cancel path and avoid stealing focus from another client without herdr-equivalent ownership checks.

### T4. New-tab focus behavior differs

- **Expected:** Herdr’s new-tab action creates/focuses the new tab (source behavior summarized in `DESIGN-p8.md`, §1 workspace/tab actions; verify exact action path before relying on details).
- **Actual:** Venule’s keymap notes `tab.create` with `focus:false` and keeps the existing selection (`client/keymaps.blood:62-63`; `client/main.blood:34`).
- **Why:** Venule deliberately avoids moving server focus during tab creation.
- **Blood fix:** If confirmed as a user-visible mismatch in the live herdr path, use the create-and-focus API behavior and then synchronize local selection to the returned pane. Preserve focus:false for probes and tests.

### T5. Workspace navigation and workspace picker are a scoped approximation

- **Expected:** Herdr uses a separate Navigate key registry; navigation keys preview workspace/pane focus, digits switch workspace, Enter accepts, and other keys are consumed (`.refs/herdr-src/src/client/shell/input.rs:751-925`; `.refs/herdr-src/src/input/keybindings.rs:99-160`).
- **Actual:** Venule has a scoped workspace preview and local rendering; its design explicitly notes that it does not move server focus until Enter (`DESIGN-p8.md`, §2-3).
- **Why:** Venule maintains a client-side preview to avoid server focus changes during navigation.
- **Blood fix:** Match herdr’s preview semantics in a composed UI and use the same configured navigation registry. Live-verify focus behavior before adopting it.

### T6. Pane utilities expose an approximation boundary

- **Expected:** Herdr’s pane actions include rename, clear, edit scrollback, and last-pane focus (`.refs/herdr-src/src/client/shell/actions.rs:1084-1108`; details documented in `DESIGN-p8.md`, §1).
- **Actual:** Venule has Blood action/API wiring for these, but some action visibility/bindings are config dependent; `client/keymaps.blood` and `client/main.blood` hold the mapping and dispatch.
- **Why:** Some herdr default bindings are absent or collision-disabled in the live config; “supported action” does not guarantee a reachable binding.
- **Blood fix:** Compare the effective live herdr and venule binding tables action-by-action and surface disabled/unimplemented fields in help/config diagnostics. Do not assign new defaults without confirming the live config.

## 3. Keybindings and copy mode

### K1. Venule’s configured `goto` command uses a different picker implementation

- **Expected:** Herdr’s `[[keys.command]]` can invoke a real server-side command/plugin through `command.invoke`; the omni popup is supplied by the plugin path.
- **Actual:** Early P3 documentation says the command maps to a built-in picker; later P6g evidence says the command now executes through `command.invoke` and renders the real omni popup (`DESIGN-p6g-command-bindings.md`, §1-4; `client/keymaps.blood:1243` documents command/plugin boundary).
- **Why:** Implementation evolved; `ACCEPTANCE.md` and earlier notes describe an older state. Current source and P6g evidence supersede the checklist’s picker claim.
- **Blood fix:** Treat this as no confirmed current divergence for the live command path. Keep a regression test that `prefix+g` invokes the command and does not also open the local picker.

### K2. Direct binding and key-event fidelity remain limited by API transport

- **Expected:** Herdr’s client-shell pane input carries semantic press/repeat/release and generated text fields (`DESIGN-p6j.md`, §1.1).
- **Actual:** Venule sends normalized key labels via NDJSON; release events are dropped, and generated text is not carried (`DESIGN-p6j.md`, §1.5; `client/keymaps.blood:372`, `511`).
- **Why:** The API token path has no event-kind/generated-text representation.
- **Blood fix:** Only if a Blood-only client-shell transport exists, send semantic event records; otherwise document as a transport boundary rather than synthesizing duplicate presses.

### K3. Copy mode’s search buffer and line model differ

- **Expected:** Herdr copy search operates on retained terminal history with logical rows and server-side revision checks (`DESIGN-p6d-search.md`, §1.3-1.5).
- **Actual:** Venule searches a client snapshot, capped to recent API rows, with physical snapshot lines and ASCII-only uppercase detection (`DESIGN-p6d-search.md`, §2.1-2.2; `client/search.blood:18`, `50`).
- **Why:** The client’s copy model lacks server absolute-row/revision coordinates; search is locally synchronous.
- **Blood fix:** Use the server copy-search API with pane ID, cursor, direction, and content revision if the endpoint wrapper can be added in Blood. Otherwise preserve local behavior but disclose the scope limit and add Unicode case tests for the known difference.

### K4. Copy-mode live updates and stale search results differ

- **Expected:** Herdr copy mode remains live as the pane surface updates and drops stale search results (`DESIGN-p6j.md`, §3.2).
- **Actual:** Venule polls content revision and refreshes the snapshot; pinned positions are index-preserving only until 1000-line eviction, and search results are not recomputed on refresh (`DESIGN-p6j.md`, §3.3, §3.6).
- **Why:** Venule tracks a bounded recent snapshot rather than server absolute scrollback state.
- **Blood fix:** Recompute/clear search state when the copy snapshot revision changes; preserve selected content by stable row IDs if available. The 1000-line eviction limit is shared by the documented herdr API cap, but position semantics still need live confirmation.

### K5. Copy highlight palette is approximate

- **Expected:** Herdr uses theme palette surface/accent highlights and draws current search after selection (`DESIGN-p6d-search.md`, §1.7).
- **Actual:** Venule uses basic yellow SGR for search highlights (`DESIGN-p6d-search.md`, §2.5; `client/render.blood:745`).
- **Why:** Venule’s documented search highlight implementation approximates the palette.
- **Blood fix:** Feed theme palette colors into the search renderer and preserve the established overlay priority.

## 4. Overlays, help, settings, and picker

### O1. Help overlay has no search editor

- **Expected:** Herdr help stores query/search focus/scroll and supports searchable keybindings (`.refs/herdr-src/src/client/shell/state.rs:339-343`; overlay input is routed through `src/client/shell/overlay_input.rs`).
- **Actual:** Venule documents a scrollable keybind list with no search (`client/overlays.blood:12-19`, `121-157`).
- **Why:** The initial overlay scope was intentionally minimal.
- **Blood fix:** Add a Blood text-editor query, filter effective bindings case-insensitively, and route search-focus/edit/navigation keys before the global overlay key handler.

### O2. Settings are reduced and do not match all herdr settings behavior

- **Expected:** Herdr’s settings overlay has Theme, Indicators, Sound, Toast, Integrations; changes persist through config writes and reload (`DESIGN-p9.md`, §1).
- **Actual:** Venule implements these sections and persistence, but its toast selector is only `system/tui/off`, mapping herdr’s `herdr` and `terminal` into `tui` (`DESIGN-p9.md`, §4). Palette auto-switch may remain unreachable because appearance querying is not ported.
- **Why:** Venule uses a smaller delivery vocabulary and lacks host appearance query plumbing.
- **Blood fix:** Add distinct toast choices only if the client can implement their actual delivery semantics. For auto light/dark, add a Blood-side appearance query/response path and test switching on focus/environment changes; do not label a collapsed choice as exact parity.

### O3. Overlay geometry replaces floating popup composition

- **Expected:** Herdr help/settings/confirm and product overlays are popup-style panels layered over the existing desktop (`DESIGN-p8.md`, §1; `.refs/herdr-src/src/client/shell/composition.rs` overlay composition).
- **Actual:** Venule’s help/settings/confirm frames replace the entire frame; global menu and announcement/release-notes use full-view frames (`client/overlays.blood:121-157`, `186-299`; `client/whatsnew.blood:112-218`).
- **Why:** Venule’s overlay contract is full-view rows-by-columns.
- **Blood fix:** Render overlays as clipped rectangles over the composed desktop/sidebar buffer, retaining the underlying frame. Reuse Blood frame geometry and palette helpers.

### O4. Workspace picker switcher behavior may differ from herdr’s Navigate mode

- **Expected:** Herdr’s workspace picker enters Navigate mode and is integrated with pane/workspace focus routing (`DESIGN-p8.md`, §1).
- **Actual:** Venule uses a dedicated preview overlay for workspace navigation; mobile switcher is a separate keyboard-driven list (`client/mobilelayout.blood:1-20`, `151-225`).
- **Why:** Venule maintains different UI paths for desktop Navigate and mobile switcher.
- **Blood fix:** Share one navigation state/model and route the mobile switcher into the same workspace/agent action handlers, then verify key bindings and commit/cancel behavior.

## 5. Mouse and pane layout

### M1. Sidebar and workspace mouse interactions are absent or incomplete

- **Expected:** Herdr hit-tests sidebar rows, workspace rows, section divider, scrollbar, launcher, and resize targets (`.refs/herdr-src/src/client/shell/mouse.rs` behavior described in `DESIGN-p6h-mouse.md`, §1.3; concrete sidebar hit regions in `endpoint_sidebar.rs`).
- **Actual:** Venule’s documented mouse scope defers sidebar/tab/agent row clicks, scrollbar drag, right/middle click, and context menus (`DESIGN-p6h-mouse.md`, §5; `client/main.blood:804-805`, `926-930`).
- **Why:** The earlier mouse implementation targeted a single-pane/full-view model; later desktop work added some tab/pane/split hits but did not add sidebar hit geometry.
- **Blood fix:** First compose the persistent sidebar, then export its row rectangles and route mouse events to workspace focus, pane focus, group toggle, and scroll state. Avoid adding hit targets to a full-view textual approximation.

### M2. Split resizing is not fully equivalent

- **Expected:** Herdr drags split dividers continuously and sends `layout.set_split_ratio`, clamped to 0.1–0.9 (`DESIGN-p7-tiled-view.md`, §1).
- **Actual:** P7 adds split hit testing and ratio calculation, but earlier P6h single-pane border drag used discrete `pane.resize` steps; later implementation may supersede some of that path (`client/desktop.blood:328-381`; `DESIGN-p6h-mouse.md`, §5.4; `DESIGN-p7-tiled-view.md`, §2.3).
- **Why:** Historical phase notes describe different stages. Current `main.blood` mouse dispatch must be checked before declaring which path is active.
- **Blood fix:** Confirm active router in `client/main.blood`; if split dragging is not wired to `layout.set_split_ratio`, route divider drag using `split_hit_at` and `split_ratio_permille`.

### M3. Terminal-mode selection and mouse-reporting pane forwarding are missing

- **Expected:** Herdr begins selection on terminal pane clicks, forwards mouse events to panes that request mouse reporting, handles right-click/context menus, and supports word selection on double click (`DESIGN-p6h-mouse.md`, §1.3).
- **Actual:** Venule documents terminal-mode selection, raw mouse forwarding, right/middle click, hover, and double-click word selection as deferred (`DESIGN-p6h-mouse.md`, §5.5-5.10).
- **Why:** Venule’s API input transport does not expose a general pane mouse event channel; selection rendering is implemented in copy mode.
- **Blood fix:** Add semantic mouse-event transport if herdr’s endpoint protocol supports it; otherwise implement client-side terminal selection and clearly distinguish unsupported mouse-reporting apps.

### M4. Mouse capture lifecycle is less dynamic

- **Expected:** Herdr host capture follows config and server/client pane mouse-reporting state; behavior is described in `DESIGN-p6h-mouse.md`, §1.1.
- **Actual:** Venule keeps config-gated capture on for the session; dynamic toggling is listed as deferred (`DESIGN-p6h-mouse.md`, §5.13).
- **Why:** Venule’s capture state is applied at initialization/config transitions rather than tracking active pane requirements.
- **Blood fix:** Track the active surface’s `mouse_reporting` flags and reconcile host DECSET state when capture policy or active endpoint changes.

## 6. Theming, status, toasts, and notifications

### V1. Automatic light/dark theme selection lacks host appearance data

- **Expected:** Herdr resolves the effective theme from host appearance and auto-switch settings (`DESIGN-p9.md`, §1).
- **Actual:** Venule’s appearance remains `AP_NONE`/Dark because host-color query plumbing is not ported (`DESIGN-p9.md`, §4).
- **Why:** Focus handling repaints, but does not query host appearance.
- **Blood fix:** Add a Blood-compatible OSC appearance query/reply state machine and feed the result into existing `client.theme.resolve_effective`.

### V2. Toast delivery choices are collapsed

- **Expected:** Herdr supports Off/Herdr/Terminal/System (`DESIGN-p9.md`, §1).
- **Actual:** Venule exposes system/tui/off; `tui` collapses herdr/terminal delivery (`DESIGN-p9.md`, §4).
- **Why:** Venule has one in-app toast route and no separate terminal-notification route.
- **Blood fix:** Add a distinct Terminal delivery path only if its visible semantics can be implemented; keep settings labels honest and test each route.

### V3. System notification implementation differs

- **Expected:** Herdr’s notification path uses its platform notification behavior and semantic notification cards (`DESIGN-p9.md`, §1).
- **Actual:** Venule uses `osascript display notification` for system delivery, and its in-app card approximates palette styling (`DESIGN-p9.md`, §4).
- **Why:** Venule uses a simpler platform bridge and does not port all platform-specific behavior.
- **Blood fix:** Improve the Blood notification adapter and render card using the same palette tokens already available. Verify platform-specific title/body behavior on macOS.

### V4. Full-frame redraw remains

- **Expected:** Herdr repaints on events and uses ratatui cell diffs/synchronized updates (`DESIGN-p9.md`, §1).
- **Actual:** Venule gates idle redraws, but each redraw is still a full-frame `ESC[H` overwrite, without synchronized updates (`DESIGN-p9.md`, §4).
- **Why:** Venule’s terminal renderer is a simple whole-frame emitter.
- **Blood fix:** Maintain a previous cell/style frame in Blood and emit changed runs only; wrap updates with synchronized-update sequences where supported, with safe fallback.

### V5. Status labels and icons are not wholly one model

- **Expected:** Herdr’s agent row uses status icon/color plus configurable state text (`.refs/herdr-src/src/client/shell/agent_sidebar.rs:262-296`, `385-393`).
- **Actual:** Venule’s fallback sidebar uses fixed status labels and product icons (`client/sidebar.blood:30-90`); agent mode uses a status glyph in the icon column and state text (`client/agentpanel.blood:1-20`).
- **Why:** These are two legacy/current sidebar models with distinct purposes.
- **Blood fix:** Keep workspace status separate from agent status and centralize the agent panel’s label/color/icon resolution around the herdr semantics and configured token rows.

## 7. Search, copy mode, remote, mobile, and remaining behavior

### R1. Remote endpoint selection and image paste remain incomplete

- **Expected:** Herdr persists per-client endpoint selection and bridges local clipboard images when the active endpoint supports it (`DESIGN-p10.md`, §1 UG12).
- **Actual:** Venule does not port endpoint-selection persistence and defers the clipboard image read hook; remote API reads can still use local transport (`DESIGN-p10.md`, §5 deviations; `client/remotes.blood:30-33`).
- **Why:** The remote bridge is integrated for stream transport, but API request multiplexing and native clipboard image access are separate work.
- **Blood fix:** Add active-endpoint persistence and route all API operations through the selected endpoint. Add clipboard-image reading only through an approved Blood/host bridge, not by guessing native clipboard APIs.

### R2. Mobile switch button is not a fully equivalent touch target

- **Expected:** Herdr’s mobile header switch button opens the switcher; the switcher is available through the workspace-picker binding (`DESIGN-p10.md`, §1 UG15).
- **Actual:** Venule’s mobile implementation is keyboard-driven; its design notes the switcher button is not yet a tap hit area (`DESIGN-p10.md`, §5 deviations).
- **Why:** The header is rendered as text and not integrated with a mobile hit map.
- **Blood fix:** Add a button rectangle to mobile header geometry and route its mouse/touch event to the shared switcher state.

### R3. Mobile header omits/folds agent summary and blocked badge

- **Expected:** Herdr renders the mobile header status area and blocked-agent attention indicator (`DESIGN-p10.md`, §1 UG15).
- **Actual:** Venule folds the agent summary into tab status and omits the blocked-agent badge (`client/mobilelayout.blood:24-30`).
- **Why:** The compact header prioritizes available width and delegates blocked state visibility to the agent section.
- **Blood fix:** Add a compact badge derived from blocked-agent count and preserve agent summary in a truncated/secondary line when space permits.

### R4. Kitty graphics pixels are not emitted

- **Expected:** Herdr retains graphics assets, tracks placements, and emits/deletes host kitty graphics (`DESIGN-p6j.md`, §2.1-2.4).
- **Actual:** Venule decodes graphics placement summary but skips image bytes; no host pixel emission/deletion path exists (`client/endpoint.blood:319-350`, `1273-1283`; `DESIGN-p6j.md`, §2.5).
- **Why:** Faithful emission requires asset caching, host cell-size discovery, placement diffing, clipping/occlusion, and capability handling.
- **Blood fix:** Treat as a separately scoped Blood implementation: retain asset bytes, implement per-connection asset and placement caches, query host cell size/capability, then emit upload/place/delete sequences. Until then, explicitly report graphics unsupported.

### R5. IME and cursor behavior are incomplete

- **Expected:** Herdr can switch ASCII input source in configured modes and can expose a server-computed CJK IME cursor (`DESIGN-p10.md`, §1 UG14).
- **Actual:** Venule retains/renders surface cursor approximately, but the TIS switch is deferred and cursor shapes are approximated; `DESIGN-p10.md` records the macOS TIS switch as deferred.
- **Why:** Platform input-source switching requires a native host integration; cursor shape fidelity is limited by the renderer.
- **Blood fix:** Complete the existing host bridge for TIS switching and preserve the desired/active state machine; map cursor shape using supported terminal sequences where possible.

### R6. Copy mode has residual snapshot and Unicode differences

- **Expected:** Herdr’s search is literal, case-sensitive when query has uppercase Unicode characters, and uses retained logical lines; stale server results are discarded (`DESIGN-p6d-search.md`, §1).
- **Actual:** Venule searches a snapshot with ASCII-only case folding and physical lines (`DESIGN-p6d-search.md`, §2; `client/search.blood:18`, `50`). On live refresh, existing search matches are not recomputed (`DESIGN-p6j.md`, §3.6).
- **Why:** Venule’s search state is local and codepoint-indexed.
- **Blood fix:** Implement Unicode-aware uppercase detection/folding and recompute or invalidate matches on refreshed content. Use server `pane.copy_search` if a Blood API wrapper is practical.

### R7. Popup command scope and presentation may differ

- **Expected:** Herdr’s omni command runs as a plugin popup using server-provided popup surface.
- **Actual:** Current P6g evidence shows venule invokes the real command and renders the popup, but full-view rather than floating; cursor/graphics fields are not rendered (`DESIGN-p6g-command-bindings.md`, §7).
- **Why:** The endpoint popup gate is implemented, while the frame contract still replaces the desktop.
- **Blood fix:** Composite the popup surface over the underlying desktop, and render cursor/graphics only after the necessary state/asset paths exist. Keep the command-invocation regression test.

## Verification notes and residual risks

- `ACCEPTANCE.md` is not a complete parity specification: its rows cover a limited feature set, and its picker description predates the P6g command-invocation behavior evidenced in `DESIGN-p6g-command-bindings.md`.
- Many design notes are historical phase documents. In particular, mouse and pane-layout documents describe implementation stages that may have been superseded. Before fixing M2 or claiming exact current behavior, inspect the active `client/main.blood` dispatch path.
- The repository contains additional evidence directories and phase notes that were not exhaustively re-read in this pass. This report therefore lists source-grounded divergences established by inspected source and design evidence; it does **not** claim that every possible user-visible difference has been enumerated.
- No live verification was performed in this audit. Preserve the running herdr server and current panes/focus; any follow-up live check must remain read-only or obey the scratch-resource preservation rules.