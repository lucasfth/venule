# DESIGN — P6c: KEY DISPATCH parity (herdr's route_key_press model)

Status: designed + implemented on top of main @ 6597075 (P6b). Grounding read
from the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) —
read-only. The P6b worker and DESIGN-p6a-input-parity.md §4.5 both flagged the
gap this closes: venule's legacy P2 direct aliases (bare `q`/`n`/`p`/`s`)
intercept keys BEFORE the P6a pass-through, while real herdr with Lucas's
config (ZERO `[[keys.command]]` direct bindings) routes every non-binding,
non-prefix key to the focused pane.

## 1. herdr's dispatch model (grounding)

### 1.1 route_key_press order — src/client/shell/input.rs:610-739

Per key press, in exact order:

1. **Overlay/popup gates** (input.rs:619-644): onboarding/announcement/
   release-notes and any other overlay route to `route_overlay_key`; popup
   targets take the key; modifier-only keys are dropped. Overlays win over
   every mode.
2. **Mode match** (input.rs:671-738):
   - **Terminal mode** (input.rs:672-685):
     a. `resolve_direct_binding` (config direct bindings — action fields,
        custom `[[keys.command]]` bindings, indexed bindings; input.rs:673-678)
        → fires the command; the key is NOT forwarded.
     b. `matches_prefix(key)` (input.rs:679-683) → mode = Prefix.
     c. otherwise → `focused_pane_id().map(ClientInputTarget::Pane)` —
        **the key goes to the focused pane** (input.rs:684). This is the
        default route: every unbound, non-prefix key types into the pane.
   - **Prefix mode** (input.rs:686-715):
     - prefix key pressed again (input.rs:694-698) → exit prefix mode AND
       forward the literal prefix key to the pane (tmux send-prefix; the
       `return self.focused_pane_id().map(Pane)` arm).
     - `Esc` (input.rs:699-703) → cancel, back to Terminal (or Copy when the
       focused pane is in copy mode — `return_mode`, input.rs:687-693).
     - `resolve_prefix_binding` (input.rs:704-711) → fire the command.
     - anything else (input.rs:712-714) → **dropped** (no forwarding).
   - **Copy mode** (input.rs:724-737): the prefix key enters Prefix mode
     (copy state retained; prefix commands return to Copy via `return_mode`);
     every other key routes to `route_copy_mode_key`.

### 1.2 herdr's default keybindings — src/config/model.rs:1122-1184

`KeysConfig::default()` — **every default action binding is prefix-scoped**:

- `prefix = "ctrl+b"` (model.rs:1123)
- `detach = "prefix+q"` (model.rs:1140) — the client-exit binding
- `toggle_sidebar = "prefix+b"`, `settings = "prefix+s"`, `help = "prefix+?"`
- `goto = "prefix+g"`, `new_tab = "prefix+c"`, `previous_tab = "prefix+p"`,
  `next_tab = "prefix+n"`, `switch_tab = "prefix+1..9"`,
  `close_tab = "prefix+shift+x"`, `rename_tab = "prefix+shift+t"`
- `copy_mode = "prefix+["`, `cycle_pane_next = "prefix+tab"`,
  `cycle_pane_previous = "prefix+shift+tab"`, focus/swap pane `prefix+h/j/k/l`
  and `prefix+shift+h/j/k/l`, `zoom = "prefix+z"`, `resize_mode = "prefix+r"`,
  `split_vertical = "prefix+v"`, `split_horizontal = "prefix+minus"`,
  `close_pane = "prefix+x"`, `reload_config = "prefix+shift+r"`
- navigate fields (`navigate_pane_left = "h"`, `navigate_pane_down = "j"`,
  `navigate_pane_up = "k"`, `navigate_pane_right = "l"`,
  `navigate_workspace_up = "up"`, `navigate_workspace_down = "down"`) are
  DIRECT labels — but they live in a separate navigate registry
  (`parse_navigate_bindings`, keybinds.rs:896) that only fires inside Navigate
  mode (`route_navigate_key`, input.rs:751+). In Terminal mode
  `resolve_direct_binding` does not scan navigate fields
  (src/input/keybindings.rs:99-160) — bare h/j/k/l type into the pane.

**Default direct bindings: NONE.** And herdr actively rejects them: a direct
binding on an unmodified printable char is disabled at config time with
"unsafe direct keybinding: {field} = {label} would intercept typing; use
prefix+{label} to require the prefix; disabling binding"
(`reject_binding`, keybinds.rs:1110-1119; test
`unsafe_direct_printable_binding_is_disabled_with_diagnostic`, keybinds.rs
~1740). The check applies to action fields and `[[keys.command]]` keys (test
asserts `keys.command[0].key`), NOT to the navigate registry. Shift counts as
unmodified (`is_unmodified_printable`, keybinds.rs:1569). Direct bindings must
carry ctrl/alt (or super).

Lucas's live config (`~/.config/herdr/config.toml`): prefix ctrl+b, one
`[[keys.command]]` with `key = "prefix+g"` (prefix-scoped omni picker),
`detach = "prefix+d"` — **zero direct bindings**, exactly the case herdr
routes entirely to the pane.

### 1.3 The quit/exit path (grounded, not guessed)

herdr's client exit is the **detach** action: default binding `prefix+q`
(model.rs:1140). `KeybindAction::Detach` → `outcome.detach = true`
(src/client/shell/actions.rs:10-11) → the client loop writes
`ClientMessage::Detach` to the server and `return Ok(())`
(src/client/mod.rs:951-954) — the client exits cleanly (code 0 semantics);
the server session and panes survive. venule already maps the `detach` config
field to `VenuleAction::Quit` (`action_for_field`, client/keymaps.blood) and
exits 0 — **P6c keeps that path**; with Lucas's config the quit key is
`prefix+d` (config override), with herdr defaults it is `prefix+q`. There is
no bare-`q` quit and no bare-Ctrl+C quit in herdr's terminal mode: both type
into the pane (Ctrl+C is not a default binding).

### 1.4 Key encoding

`parse_key_combo` (keybinds.rs:1281) — the binding-string vocabulary venule's
`parse_binding_labels`/`decode_keys` already mirror (documented in
client/keymaps.blood's header). No changes needed.

## 2. The gap (P2 legacy aliases)

venule's main loop handled, per decoded label, in order: copy → picker →
rename → prefix mode → prefix-key entry → **legacy aliases** (`q`/`ctrl+c`
quit, `n` next pane, `p` prev pane, `s` sidebar) → P6a pass-through. The
aliases predate P6a and swallow the four letters before the pane ever sees
them (P6b's seeding had to go through the socket for exactly this reason —
DESIGN note in evidence/copy-mode/copy-mode.md). Real herdr types q/n/p/s
(and every other unbound key) into the pane.

## 3. P6c design

### 3.1 Dispatch order (client/main.blood)

Per decoded label, herdr's order (overlays first — herdr input.rs:638-641):

1. **picker mode** (venule overlay; row 12) — moved ABOVE copy mode: with
   prefix-in-copy nesting (3.3) picker+copy can coexist, and herdr gives
   overlays precedence over modes. Unchanged internals.
2. **rename mode** (venule overlay; row 11) — same reason. Unchanged internals.
3. **prefix mode active** (herdr Prefix arm) — unchanged command dispatch,
   plus the grounded double-prefix rule: prefix key pressed again EXITS
   prefix mode and forwards the literal prefix key to the pane (replaces
   P3b's "stay active"; herdr input.rs:694-698). Esc cancels (unchanged).
   Unbound prefix keys report "prefix+<key>: unbound" and drop (unchanged —
   herdr drops silently; the note is venule status chrome).
4. **copy mode active** (herdr Copy arm) — unchanged router, plus: the prefix
   key enters prefix mode with copy state retained (herdr input.rs:724-737;
   prefix commands then dispatch at step 3 and copy resumes after — herdr's
   `return_mode = Copy`). `ctrl+b` keeps its page-up role ONLY when it is not
   the configured prefix (herdr's `route_copy_mode_key` ctrl-b branch is
   unreachable while ctrl+b is the prefix — the Copy arm checks
   `matches_prefix` first).
5. **Terminal-mode dispatch** (herdr Terminal arm), in herdr's order:
   a. **direct config bindings** fire — NEW `client.keymaps.find_direct_action`
      (3.2). This activates the table's direct bindings, including
      `[[keys.command]]` chords (the task's step-1 requirement) and any
      modified-chord `[keys]` overrides.
   b. **prefix key** → enter prefix mode (unchanged).
   c. **everything else → pane pass-through** (the P6a
      `pane_input_for`/`pane.send_text`/`pane.send_keys` path, unchanged).
      The legacy alias block (q/ctrl+c/n/p/s) is REMOVED: those keys now take
      route 5c. Their commands stay reachable: quit = `detach` (prefix+q
      default / prefix+d in Lucas's config), next/prev pane = prefix+n/p
      (defaults; venule maps next_tab/previous_tab/focus_pane_* /cycle_pane_*
      to cycling), sidebar = prefix+b (herdr default `toggle_sidebar`).

### 3.2 find_direct_action (client/keymaps.blood) + the unsafe-direct rule

`find_direct_action(table, label)` returns the action of a TERMINAL-mode
direct binding, with herdr's two exclusions:

- **navigate_* fields never fire** — herdr's navigate registry only fires in
  Navigate mode (input.rs:751+; `resolve_direct_binding` skips navigate
  fields, src/input/keybindings.rs:99-160). venule has no navigate mode, so
  the bare h/j/k/l/up/down defaults stay inert here and type into the pane
  (herdr parity).
- **the prefix combo itself is reserved** — herdr reserves every configured
  prefix key in the direct registry (`reserve_prefix_keys`, keybinds.rs:461-468)
  so no binding can hijack it before prefix mode starts. A direct binding on
  the prefix label resolves to None here; the prefix-key branch (5b) then
  enters prefix mode.

**Unsafe-direct drop at build time** (parity with `reject_binding`,
keybinds.rs:1110-1119): `build_table` drops any binding that is
(a) direct (`prefix_mode == false`), (b) not a navigate_* field, and
(c) an unmodified printable label (`is_printable(label)` — single codepoint;
shift folded into char case counts as unmodified, matching herdr). Venule
drops silently where herdr disables with a diagnostic — consistent with the
existing documented "venule skips silently" pattern for invalid binding
shapes. Effect: a user's `[keys] next_tab = "n"` or bare `[[keys.command]]
key = "g"` no longer intercepts typing; `ctrl+…`/`alt+…` chords survive.

### 3.3 Preserved behavior

- Prefix mode: entry, indicator, command dispatch, Esc cancel, unbound note —
  all unchanged (plus the double-prefix send).
- P6a pass-through: `pane_input_for` mapping and the send path unchanged;
  extracted into `forward_label(panes, sel, label) -> str` (error note or "")
  so the pass-through and the double-prefix send share one implementation.
  Server focus still never touched (explicit pane_id on every call).
- P6b copy mode: router, snapshot, selection, copy, chrome unchanged; only
  the prefix-key arm is added (and picker/rename move above it — herdr
  overlay precedence; unreachable before P6c because the copy router consumed
  everything).
- Sidebar, tabs, picker, config reload: unchanged. Exit codes unchanged
  (0 quit / 2 tty init / 3 no panes).

### 3.4 Known divergences kept (documented, out of P6c scope)

- herdr's modifier-only key drop (input.rs:642-644) and retained-selection
  copy (input.rs:646-661): venule's raw-mode decoder does not deliver
  modifier-only events and venule has no persistent selection outside copy
  mode. Nothing to route.
- herdr's prefix-mode IME fallback (`generated_character_key`,
  src/input/keybindings.rs:86-93): venule's label space already folds
  generated text into characters.
- herdr's per-field config diagnostics: venule reports config notes wholesale
  (P3b decision, unchanged).

## 4. Proof plan (evidence/dispatch/)

Under the Blood PTY harness against scripted scratch (server never restarted;
live focus w9:p1Q untouched — pass-through carries explicit pane_id):

1. Scratch tab (`herdr tab create --no-focus --label venule-p6c-dispatch`);
   before/after `herdr pane list` inventories (8 panes, focus, zero leaks).
2. Type `echo qsnap queen print` + CR through venule into the scratch pane:
   q, n, p AND s must all reach the pane (the old loop quit on the first `q`).
   The replayed frame must show the command line and its output.
3. Bare-key regression: the same run's q/n/p/s prove the aliases are gone;
   prefix commands re-proven in the same run (prefix+b sidebar toggle and
   back, prefix+[ copy mode entry + q exit), and the run ends with the
   config-driven detach key (prefix+d in Lucas's config) exiting 0.
4. Frames via harness/render_capture; logs + raw under evidence/dispatch/.