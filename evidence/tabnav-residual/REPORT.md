# Audit residuals T4 + T5 + T6 + O4 — closure report

Branch `residuals4/t4-t5-t6-o4` (worktree off main @ f884396). Parity target:
herdr 0.9.5 (`2ecf19a9`, `.refs/herdr-src`) + Lucas's live config
(`~/.config/herdr/config.toml`); `~/config/configs/herdr/client.patch` touches
the agent sidebar only — no tab/nav/picker surface — so herdr 0.9.5 semantics
apply verbatim for these items. Live server pid 1716, never restarted.

Proof: `bash evidence/tabnav-residual/proof.sh` — **PASS, 18/18 checks**
(32 desktop frames @110x30 + 6 mobile frames @60x30; ctrl+b = `$'\x02'`,
ctrl+[ = the kitty explicit chord `$'\x1b[91;5u'` — a bare 0x1B decodes as
"esc"; herdr's `is_ctrl_bracket_key` matches `Char('[')+CONTROL`,
input.rs:22-24). Test suite: **264/264** (baseline 262 + 2 new regression
tests).

## T4 — new-tab focus behavior

**herdr ground truth (verified in source):**
- Direct NewTab (Lucas's live path, `prompt_new_tab_name=false`):
  `TabCreate { workspace_id: Some(focused), cwd: None, focus: TRUE, label: None }`
  — `.refs/herdr-src/src/client/shell/actions.rs:1021-1030`.
- Prompt-new-tab overlay commit: `focus: true`, label only when changed —
  `src/client/shell/overlay_input.rs:961-975`.
- Mobile switcher NewTab target records the NewTab action —
  `src/client/shell/mobile.rs:1064-1070` — the same focus:true path.
- Server: `workspace_id` None falls back to the server-active workspace;
  `cwd` None inherits the focused pane's cwd; `label` None leaves the server
  auto-name; `focus` true calls `switch_workspace_tab` —
  `src/app/api/tabs.rs:47-128`.

**venule changes:**
- `client/api.blood` — `tab_create(label, focus, workspace_id)`: empty label
  omits the field (server auto-names, herdr `label:None`); empty
  workspace_id omits it (server-active — the probe/test shape). All probe
  call sites updated (cjk/controller/p6j×2/surface probes + api tests);
  probes keep `focus:false` (audit instruction).
- `client/main.blood` — desktop `.NewTab` and the mobile switcher `new_tab`
  target: create with `focus:true` in the client-focused workspace, omit the
  label, refresh the snapshot, sync `sel` to the returned root pane (the
  server focus the client selection follows).
- Regression test: `client.api.T4: tab.create focus:true in the focused
  workspace moves server focus; focus restored` (retry-under-concurrency;
  restores the pre-test focus — preservation rule).

**PTY proof (this run):** baseline focus w9:p1QR; digit-1 step focuses w6;
`prefix+c` creates **w6:t1N** in the focused workspace; server focus lands on
its root pane **w6:p24** (`pane-layout-mid.json`); the omitted label
auto-names ("home › zsh"); focus restored to w9:p1QR afterwards. Frames:
"created tab w6:t1N (focused)" (5 frames).

## T5 — workspace navigation / picker preview semantics

**herdr ground truth (verified in source + herdr's own tests):**
- Workspace preview moves are CLIENT-SIDE ONLY — `move_navigate_workspace`
  pushes no focus (`src/client/shell/workspace_navigation.rs:104-163`;
  herdr's `preview_key` asserts `requests.is_empty()`,
  `src/client/shell/tests/workspace_navigation.rs:37-41`;
  `navigation_highlights_only_the_preview_and_activates_on_enter`,
  tests/workspace_navigation.rs:150-228 — `focused_workspace_id` stays put).
- Enter is the only workspace-focus commit — `accept_navigate_workspace`,
  workspace_navigation.rs:166-196 (None target exits without focusing).
- Pane moves push pane focus LIVE over the focused pane —
  `record_navigate_binding(preserve=true)` → `record_binding` →
  `PaneFocusDirection` (input.rs:840-880, actions.rs:1030-1040).
- Cancel: esc / bare prefix / ctrl+[ (input.rs:758-761, 930-939).
- Digits switch workspace live; an invalid digit is consumed (input.rs:
  810-828). Other prefix-bound keys run their action and EXIT Navigate
  (FocusPane* excluded) (input.rs:890-929).

**venule changes (`client/main.blood` navigate block, rewritten to
herdr's route_navigate_key order):**
- Workspace preview moves (registry `workspace_up/down`): client-side only,
  wrapping on desktop (herdr `rem_euclid`) — no server push. The previous
  venule behavior pushed `workspace_focus` + `pane_focus` on EVERY move.
- Enter: the only `workspace.focus` push; a None target exits without
  focusing.
- Pane moves (registry `pane_left/down/up/right`, arrows, tab/shift+tab):
  live `pane.focus_direction` over the server-focused pane (herdr's exact
  mechanism); the preview marker tracks the focused pane when the previewed
  workspace is the focused one.
- ctrl+[ cancels (was: consumed).
- Unhandled prefix-bound keys run their action and exit Navigate via
  fall-through to the prefix dispatch (FocusPane* excluded — herdr's
  input.rs:893-900 filter).

**PTY proof:** after `down` the preview marker sits on the non-focused
workspace while the status bar still shows the server-focus pane (7 + 1
frames); esc and ctrl+[ each note "navigate cancelled" (2 raw hits — the
cell-diff blitter writes them as partial updates, so the frame replay's
full-redraw snapshots do not carry them; `session.raw` does); Enter and
digit-1 each commit a workspace focus (4 frames).

## T6 — pane utilities + effective-table diagnostics

**herdr ground truth (verified):**
- Pane utilities: `RenamePane` → overlay → `pane.rename` (an empty label
  CLEARS the manual label — `src/app/api/panes.rs:1486-1512`; venule's
  empty-label path matches: `client/api.blood pane_rename` omits the field,
  the server clears). `EditScrollback` → `pane.edit_scrollback` (server
  opens $EDITOR as a new pane; stale target fails — panes.rs:212-229).
  `ClearPane` → `pane.clear`. `LastPane` → `PaneFocus previous_pane_id`,
  unset/identical/absent → no-op (actions.rs:1084-1108). venule's dispatch
  for all four already matched (verified line-by-line; P8).
- Effective bindings: herdr defaults `clear_pane`/`last_pane`/
  `next|previous_workspace`/`next|previous_agent`/`focus_agent`/
  `move_tab_*`/`switch_workspace`/`open|remove_worktree`/`resize_pane_*` to
  EMPTY (`src/config/model.rs:1125-1190`; `has_values` filters the empty
  string, keybinds.rs:81-83). Lucas's live config sets none of them — they
  are unreachable in live herdr AND live venule. `goto = []` is
  user-disabled; `resize_mode`'s `prefix+r` default loses to the user's
  `reload_config = "prefix+r"`.

**venule changes:**
- `client/config.blood` — `default_unbound_fields()` (herdr's 16
  default-empty fields) + `default_field_names()` (the full field set).
- `client/keymaps.blood` — `binding_diagnostics(table, cfg)` +
  `has_venule_action`: one line per field the effective table does not
  bind, with the state (disabled by config / user binding dropped / herdr
  default empty / default label taken) and the action column ("action
  supported" vs "no venule action" — herdr's KeybindAction lacks
  MovePane/ResizePane* variants). No new defaults assigned (audit rule).
- `client/main.blood` — the help overlay appends the diagnostics after the
  effective bindings.
- Regression test: `client.keymaps.T6: binding diagnostics surface
  unbound/disabled/unimplemented fields` — pins the live-config shape:
  exactly 15 diagnostic lines; clear_pane/last_pane/next|previous_workspace/
  switch_workspace/worktree fields "action supported"; move_tab_*/
  resize_pane_* "no venule action"; goto "disabled by config ([])";
  resize_mode "default prefix+r disabled (label taken or unsafe)".

**PTY proof:** the help overlay (filter "unbound") renders the diagnostics
section (1 frame) — raw carries "lear_pane — unbound (herdr default..." and
"rkspace — unbound (herdr..." (cell-diff fragmented writes). The goto/
resize_mode lines are outside the "unbound" filter view; the unit test pins
them.

## O4 — workspace picker / mobile switcher

**herdr ground truth:** the WorkspacePicker IS Navigate mode on every
layout (`actions.rs:151-159` — mode=Navigate, preview at the FOCUSED
workspace); the mobile switcher renders inside Navigate
(`mobile.rs:363-440`); taps/closes run through `focus_or_activate`
(`mobile.rs:940-1090`); cancel clears the navigation state
(`input.rs:935-939`).

**venule changes (`client/main.blood`):**
- The mobile switcher now SHARES the navigation state (`navigate_active` +
  `navigate_ws`/`navigate_pane` at the focused workspace) — herdr's
  switcher-is-Navigate model.
- The switcher's initial selection starts at the FOCUSED workspace row
  (herdr previews from the focused target, actions.rs:157) — was: the first
  list row. This also fixed the preservation failure in the first proof run
  (the switcher's Enter committed the wrong workspace).
- Switcher close (enter/esc/bare prefix key) clears the shared state
  (cancel_navigate parity). The bare prefix key now cancels the switcher
  (was: consumed).
- The navigate render branch yields to the switcher frame when it is open
  (the switcher composes over the desktop, as in herdr).
- The switcher's workspace/agent commits use the same workspace_focus/
  pane_focus handlers as desktop Navigate; its `new_tab` target gets the T4
  fix (focus:true).

**PTY proof (60x30 mobile):** the switcher frame renders (6 frames); its
Enter commits through the shared focus handler ("focused workspace" note,
1 frame); esc cancels; focus preserved across the run.

## Residual risks / documented boundaries (honest)

1. **T5 pending highlight**: herdr retains a 1-second `pending_workspace_
   highlight` after Enter for display continuity (workspace_navigation.rs:
   166-196); venule has no equivalent client state — the snapshot sync
   carries the focus marker instead. Cosmetic.
2. **T5 validity guard**: herdr guards a preview against endpoint identity/
   generation (`workspace_preview_action_blocked`); venule is single-
   endpoint with no generation state (DESIGN-p8 §3.1, pre-existing).
3. **O4 list model**: herdr's mobile switcher keyboard = the Navigate
   registry (workspace up/down CLAMP on mobile, `move_navigate_workspace`);
   venule's switcher is a j/k list over workspaces/agents/actions that
   WRAPS (the P10 §3.7 UI approximation). Commit/cancel/state model is now
   shared; the list interaction model remains a documented approximation.
   herdr's mobile item list also carries Machine/Tab rows; venule's does
   not (pre-existing).
4. **T6 diagnostics surface**: herdr reports binding collisions at config
   time (`herdr config check`); venule has no config-check surface — the
   help overlay carries the diagnostics. The clear_pane/last_pane
   unreachability is PARITY (herdr defaults empty), not a gap: binding them
   in `[keys]` enables them (build_table takes user fields).
5. **Shared live server**: sibling workers churn panes during proofs; the
   preservation check is identity-based (no-loss) instead of exact set
   equality. The two live-API scratch tests can flake under concurrency —
   rerun once (the T4 test retries internally).
6. **T4 label**: the live path omits the label (server auto-names, herdr
   `label:None`); the previous venule label "venule" is gone — tabs now
   carry the server's auto-name (cwd-derived, e.g. "home › zsh").

## Files

- Code: `client/api.blood`, `client/main.blood`, `client/keymaps.blood`,
  `client/config.blood`, `client/overlays.blood` (+ 5 probe call sites).
- Tests: `client/api.blood` (T4), `client/keymaps.blood` (T6).
- Evidence: this directory — `proof.sh`, `proof-log.txt`, `session.raw`,
  `frames/` (32), `mobile-frames/` (6), pre/mid/post inventory JSONs,
  `focus-restore.json`.