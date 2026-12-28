# DESIGN — P8: WORKSPACE + NAVIGATION SEMANTICS + OVERLAYS

Status: designed + implemented + PROVEN on top of main (P7 @ c4f2782 + the
P8 client commits). Grounding read from the pinned herdr source
`.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only — and LIVE-probed
against the running server (pid 1672, never restarted). Mission (AUDIT
§4/§5, UG3/UG4/UG5/UG8/UG9): close the workspace surface, pane utilities,
config-reload wiring and the help/settings chrome so venule reaches the
"functional drop-in" bar for Lucas's daily workflow.

## 1. herdr grounding (what each target really does)

- **Workspace actions** (`client/shell/actions.rs:83-112`):
  - `NewWorkspace` — `prompt_new_workspace_name` defaults FALSE
    (`config/model.rs:968,1215`; Lucas's config sets only
    `prompt_new_tab_name`), so it pushes `workspace.create` directly with
    `focus:true`, `label:None`, `source_workspace_id = workspace_action_id()`
    (the focused workspace supplies the follow-cwd policy,
    `api/schema/workspaces.rs:8-20`). The response is
    `WorkspaceCreated {workspace, tab, root_pane}` (`response.rs:57-61`).
  - `RenameWorkspace` — opens the rename overlay
    (`overlay_input.rs:359-380`), commits `workspace.rename
    {workspace_id, label}` → `WorkspaceInfo`.
  - `CloseWorkspace` — `request_workspace_close`
    (`overlay_input.rs:997-1020`): under `confirm_close` (default TRUE,
    `model.rs:964-966`) it opens the **ConfirmClose overlay**; accept pushes
    `workspace.close {workspace_id, close_group}` → `Ok`
    (`app/api/workspaces.rs:311-360`; `close_group:false` closes the single
    workspace — Lucas has no linked-worktree groups).
- **Confirm-close dialog** (UG9): `ClientShellOverlayKind::ConfirmClose`
  (`state.rs:283`); `open_close_confirmation` builds the target
  (`overlay_input.rs:1125-1160+`); `accept_close_confirmation`
  (`overlay_input.rs:1075-1123`) re-validates the target against the current
  snapshot and pushes the close method. The same dialog gates
  `CloseTab` when it is the LAST tab of its workspace
  (`request_tab_close`, `overlay_input.rs:1058-1080`) and `ClosePane` when it
  is the last pane of the last tab (`request_pane_close`,
  `overlay_input.rs:1022-1056`).
- **workspace_picker / Navigate mode** (UG3): `WorkspacePicker`
  (`actions.rs:151-159`) sets `mode = Navigate` with the preview starting at
  the FOCUSED workspace. `route_navigate_key` (`input.rs:751-925`):
  esc/prefix/ctrl+[ cancel; `navigate_workspace_up/down` move the preview;
  enter ACCEPTS (`accept_navigate_workspace`,
  `workspace_navigation.rs:166-196` — pushes the workspace focus, mode →
  Terminal); digits 1-9 switch workspace directly; tab/shift+tab and
  `navigate_pane_*` + arrows move the pane focus; every other key is
  consumed. The navigate registry is herdr's SEPARATE keybind registry
  (`input/keybindings.rs:99-160`) — it only fires inside Navigate mode.
- **Workspace-scoped prev/next** (UG3): `PreviousWorkspace`/`NextWorkspace`
  (`actions.rs:944-966`) are **WorkspaceFocus** actions over the workspace
  list (wrapping), NOT pane cycles — venule's P3-era approximation (flat
  cycle) is replaced.
- **Pane utilities** (UG4, `actions.rs:1084-1108`):
  - `RenamePane` — rename overlay pre-filled with the pane's label
    (`overlay_input.rs:425-448`) → `pane.rename {pane_id, label?}`; an EMPTY
    label CLEARS the manual label (`app/api/panes.rs:1486-1512`).
  - `EditScrollback` — `pane.edit_scrollback {pane_id}`; the server writes
    the scrollback to a temp file and opens $EDITOR **as a new pane in the
    active workspace** (`open_focused_scrollback_in_editor` →
    `spawn_overlay_argv_command`, `app/custom_commands.rs:307-345`); a
    non-focused pane answers `stale_pane_target`
    (`app/api/panes.rs:212-229`).
  - `ClearPane` — `pane.clear {pane_id}` (clear_screen,
    `app/api/panes.rs:177-192`).
  - `LastPane` — `PaneFocus` to the client-tracked `previous_pane_id`
    (unset by default, `model.rs:429-430`; `actions.rs:1084-1097` —
    unset/identical/absent → no-op).
- **reload_config** (UG8, `actions.rs:69-79`): pushes `server.reload_config`
  AND reloads the client config; the server answers
  `ConfigReload {status, diagnostics}` (`response.rs:270-273`; status
  applied|partial|failed, `config/model.rs:285-296`); diagnostics surface via
  the client config diagnostic (`client/shell/config.rs:71-105`).
- **Help / Settings overlays** (UG5, `actions.rs:50-63`): Help opens
  `ClientHelpOverlay {query, search_focused, scroll}` (`state.rs:339-343`) —
  a searchable keybind list. Settings opens the settings overlay with
  sections Theme/Indicators/Sound/Toast/Integrations
  (`ClientSettingsSection::ALL`, `state.rs:365-390`; rendered by
  `settings_overlay.rs render_settings_overlay` — a popup with section tabs;
  the integrations section lists installed plugins via `plugin.list`
  (`response.rs:229-231`, `api/schema/plugins.rs:37-52`)).

## 2. venule design

- `client/keymaps.blood` — the new actions: NewWorkspace,
  RenameWorkspace, CloseWorkspace, WorkspacePicker, NextWorkspace,
  PrevWorkspace, RenamePane, EditScrollback, ClearPane, LastPane, Help,
  Settings — plus `navigate_action_for_label` (the Navigate-mode registry
  scan: the navigate_* fields' direct labels, config-faithful — no hardcoded
  h/j/k/l). next_workspace/previous_workspace MOVE from CycleNext/CyclePrev
  to workspace-scoped focus actions; the cycle fields stay tab-scoped (P7b).
- `client/api.blood` — workspace.create/rename/close/focus, pane.rename/
  clear/edit_scrollback, server.reload_config (status + diagnostics),
  plugin.list; all param/response shapes verified against herdr-src and the
  live server. A live workspace lifecycle test (create focus:false → rename
  → close → gone) joins the P6b lifecycle tests; the concurrent-scratch
  identity checks gained a WORKSPACE-churn exclusion (a scratch workspace's
  tabs/panes carry server-assigned labels the `venule-` filter cannot see —
  tabs/panes whose workspace is absent from the final workspace list churned
  with it).
- `client/overlays.blood` (NEW) — the chrome frames under the picker/copy
  full-view contract (rows x cols, CRLF, the P2 width invariant):
  `navigate_frame` (workspace rows + the previewed workspace's pane rows,
  the focused-workspace marker), `help_frame` (scrollable keybind list +
  counter), `settings_frame` (section tab bar + per-section content),
  `confirm_frame` (centered bordered dialog). Basic SGR chrome — the theme
  palette is P9/UG6.
- `client/config.blood` — `theme_name`/`ui_confirm_close` accessors +
  `theme_names()` (herdr's 18 THEME_NAMES, `config/theme.rs:4-23`).
- `client/main.blood` — the dispatch integration:
  - Dispatch order (herdr `route_key_press` parity): popup gate → picker →
    rename → **confirm dialog → Navigate mode → help → settings** (P8
    overlays) → resize → prefix → copy → terminal dispatch.
  - The rename prompt retargets ("" tab / "workspace" / "pane"); an empty
    pane label CLEARS the manual label (herdr parity).
  - Confirm-close gating: workspace close always confirms (under
    `ui.confirm_close`, default true); tab close confirms when it is the last
    tab of its workspace; pane close when it is the last pane of the last
    tab. y/enter dispatches, n/esc cancels (herdr's accept/cancel parity).
  - Navigate mode: composed workspace preview beside the tiled desktop; workspace
    and pane preview moves update server focus live. Enter accepts; esc/prefix
    cancels; digits 1-9 switch workspace; the configured navigate registry
    drives workspace/pane movement.
  - Workspace-scoped next/prev: WorkspaceFocus over the workspace list
    (wrapping) — herdr `actions.rs:944-966` parity.
  - `last_pane` tracks `previous_pane_id` from the snapshot focus changes
    (the same sync that keeps sel == server focus, P7).
  - `reload_config` reloads the client table AND pushes server.reload_config,
    reporting "reload: client ok · server applied — <first diagnostic>".
  - Help lists the effective table (prefix+label — field); settings shows the
    theme picker (selection recorded; full theming is P9) + indicator/sound/
    toast toggles + the plugin.list integrations.
  - Navigate mode composes a sidebar-width preview with the existing tiled
    desktop, instead of replacing the frame. The navigation registry remains
    config-faithful; live preview focus uses workspace.focus/pane.focus.

## 3. Divergences from herdr (documented, deliberate)

1. **Navigate target revalidation is narrower than herdr.** Herdr guards a
   preview against endpoint identity and target validity (workspace_navigation.rs:
   78-97), then routes focus via focus_or_activate (166-200). Venule's local
   API path has current IDs/snapshots but does not expose endpoint status or
   snapshot generation, so it cannot reproduce that stale-target guard.
2. **The confirm dialog is a centered bordered box**, not herdr's popup
   chrome; the target re-validation against a live snapshot (herdr
   `accept_close_confirmation`) is approximated by the dialog's short life.
3. **Help has no search** (herdr's TextEditor query); a scrollable list with
   the counter. Minimal per the audit.
4. **Settings toggles are in-memory.** The theme selection is recorded and
   noted ("full theming is P9"); indicator/sound/toast flip client state —
   herdr applies them live to its chrome/notifications, which venule does not
   yet have (P9/UG6, P6i). The integrations list is real (plugin.list).
5. **The rename prompt is inline** (the P3b pattern) retargeted per
   ClientRenameTarget, not herdr's overlay popup; herdr's
   `workspace_preview_action_blocked` guard (rename/close blocked during a
   foreign navigate preview) is not mirrored — venule's Navigate mode
   consumes all keys, so no foreign preview can be acted on.
6. **last_pane tracking is client-side over the snapshot focus** (herdr
   tracks the same value client-side, `model.rs:429-430`); a focus move made
   by ANOTHER client between venule's polls is not recorded (same 33ms
   window as every other sync).
7. **The edit_scrollback editor pane is a visible side effect.** herdr's TUI
   and venule both leave the server-spawned editor pane open (herdr's own
   client-shell path does the same — `spawn_overlay_argv_command`); the P8
   proof closes it as scratch.

## 4. Proof (evidence/p8/)

`bash evidence/p8/proof.sh` — one canonical run under the Blood PTY harness
at 100x30 against the LIVE server, with `--config evidence/p8/proof-config.toml`
(a copy of Lucas's config shape PLUS the four bindings his config leaves
unset — clear_pane, last_pane, next_workspace, previous_workspace; the live
config is never modified). Staged: workspace rename + rename-back,
workspace create (focus:true — herdr parity), pane rename, clear_pane,
close-confirm CANCEL then close-confirm ACCEPT, Navigate mode (preview +
cancel), workspace-scoped next/prev, pane focus + last_pane,
edit_scrollback, help, settings, reload_config, quit. The script closes the
proof-added editor pane, restores the pre-run focus over the API, then
verifies the preservation rule.

Result (committed run): **PASS, 23/23 checks** — every P8 feature noted in
the frames; pane count 8=8, identical pane_id sets, focus preserved
(w9:p47), workspace set preserved (2), workspace label restored, server pid
1672 unchanged, zero scratch leaks. The P7 tiled tab bar survives
(composition, not regression).

Test suite: 94/94 green (88 pre-existing + keymaps P8 mapping/registry tests
+ overlays frame tests + the live workspace lifecycle test); `blood check`
ok.

## 5. Known gaps / deferrals (documented, not implemented)

- **P9/UG6**: the theme system (the settings theme picker records; chrome
  stays basic SGR), auto light/dark, accent.
- **P6i**: CJK/emoji display width; agent notifications + sound + system
  toasts (the settings toggles precede the behaviors).
- **P6i/P9**: the persistent sidebar column (P7 §3.6) and sidebar token
  fidelity — noted in the P7 residuals, still open.
- Navigate preview focus is live. Venule cannot fully reproduce herdr's
  endpoint/status/generation validity guard because its local API snapshot
  carries no equivalent ownership/generation state.
- No herdr-style target re-validation in the confirm dialog (§3.2).
- `open_notification_target`, worktree overlays, remote machines — P6i/P10
  (out of P8 scope per the audit §4).