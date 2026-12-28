# DESIGN — P9: TERMINAL INTEGRATION + PERSISTENCE (PARITY PUSH)

Status: designed + implemented + PROVEN on top of main (P8 @ 603057d is this
phase's first commit; the phase spans 588ea9a → 1b375cd). Grounding read
from the pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) —
read-only — and LIVE-proven against the running server (pid 1716, never
restarted; the preservation baseline is the 8-pane set + focus w9:p1Q, not
the pid — the server was restarted once earlier in the session by someone
else with the baseline intact). Mission (AUDIT §2.6/§2.7/§2.15/§4, UG6/UG7/
UG13 + the redraw model): make the settings-overlay theme picker functional
(herdr's 18 palettes applied to venule's chrome), integrate the host
terminal (window title, bell, cursor visibility, focus reporting), move the
redraw model to event-driven, and persist chrome state — then prove it all
live.

## 1. herdr grounding (what each target really does)

- **Themes (UG6)** — `config/theme.rs`: `THEME_NAMES` (18: catppuccin,
  catppuccin-latte, terminal, tokyo-night, tokyo-night-day, dracula, nord,
  gruvbox, gruvbox-light, one-dark, one-light, solarized, solarized-light,
  kanagawa, kanagawa-lotus, rose-pine, rose-pine-dawn, vesper);
  `canonical_theme_name()` (line 25) normalizes case/space/underscore → `-`.
  `app/state.rs:35` `Palette` (19 tokens: accent, panel_bg, sidebar_bg,
  active_row_bg, selection_bg, surface0, surface1, surface_dim, overlay0,
  overlay1, text, subtext0, mauve, green, yellow, red, blue, teal, peach)
  with 18 named constructors (state.rs:78-527) and `from_name` dispatch
  (:529). `app/mod.rs:264-289` `theme_runtime_config()` — manual name
  defaults to "catppuccin", sibling light/dark pairs (:239-263), the legacy
  `ui.accent` rule (set only when != "cyan" && no custom accent).
  `resolve_palette_for_theme_name` (:291-315): base → custom overrides →
  legacy accent → mode overrides. `resolve_effective_theme` (:317-349):
  auto_switch + appearance (None treated as Dark, :324-326); luminance rule
  `r*299+g*587+b*114 >= 128000` → Light (`terminal_theme.rs:22-28`).
  `config/theme.rs:139-197` `parse_color` (reset aliases, `#rrggbb`, `#rgb`
  ×17, `rgb(r,g,b)`, named colors, unknown → cyan).
- **Chrome semantics** — tabs (`client/shell/tabs.rs:18,100-115`): bar bg
  panel_bg; focused tab panel_contrast_fg on accent; unfocused overlay0 on
  surface0. Mode bar (`client/shell/render.rs:40-68`): base overlay0 on
  panel_bg; mode segment contrast-on-accent (mauve in Resize), bold.
  Sidebar (`client/shell/sidebar.rs:8-23,140-200,318-322`): selection_bg
  else active_row_bg; focused row active_row_bg; number fg text/overlay0/
  overlay1; status icon + color. `client/shell.rs:178-238`: `status_icon`
  (Dots ●/○/·; Symbols ×/◐/✓/○/·), `status_color` (Working yellow, Blocked
  red, Done teal, Idle green, Unknown overlay0). `ui/widgets.rs:8-14`
  `panel_contrast_fg`: panel_bg == Reset ? surface_dim : panel_bg.
  Settings (`client/shell/settings_overlay.rs:3-30`): selected choice =
  contrast-on-accent BOLD, else text on panel_bg; `" ▸ label ✓"` rows.
  Panels (`client/shell/overlays.rs:221-237`): border fg/bg on panel_bg.
  Notification card (`client/shell/notifications.rs:107-180`): width =
  max(title,body)+6, height 3/4, border overlay0 on panel_bg, dot colored
  by kind, title text BOLD, body overlay0 indented 2.
- **Settings behavior (UG13)** — `client/shell/settings.rs`:
  `open_settings_overlay` (:35-45) records original_theme_name +
  original_palette; navigation live-previews (`preview_selected_theme`
  :141-152 mutates config.theme_name + palette); `apply_settings_choice`
  (:188-235) writes each edit via `save_settings_edit` →
  `config::write_edit` → `reload_client_config` → ServerReloadConfig (the
  Theme arm closes the overlay on success); `cancel_settings_overlay`
  (:154-160, esc) restores the original theme name + palette.
  `config/write.rs:21-77`: ConfigEdit::Theme → upsert `[theme] name` +
  `auto_switch = false`; StatusIndicators → `[ui] status_indicators`;
  Sound → `[ui.sound] enabled`; ToastDelivery → `[ui.toast] delivery` +
  removes the retired `enabled`. Indicators are a Dots/Symbols choice
  (`config/model.rs:113-117`) — there is NO off. Toast delivery has 4
  variants (Off/Herdr/Terminal/System, :1249-1255 default Off).
  `ClientChromePreferences` (`client/shell/preferences.rs:18-31`) persists
  sidebar_width/section_split/collapsed/agent_panel_sort/collapsed_groups —
  chrome state venule does not have (see §4).
- **Host-terminal integration (UG7)** — wire tags (protocol/wire.rs:1384+
  frozen variant order): **6 WindowTitle** {title: Option<String>} (:1428),
  **8 MouseCapture** {enabled, sgr_pixels} (:1437), **9 TerminalBell**
  {count: u16} (:1445). `terminal_effects.rs`: `write_window_title` writes
  `\x1b]0;{safe}\x07` stripping ESC/BEL/ST, defaulting to "herdr" on None;
  `write_terminal_bells` emits exactly count × `\x07`.
  `client/mod.rs:2001-2006`: the WindowTitle arm writes OSC 0 and does
  NOT repaint (host-only effect). Focus reporting: `\x1b[?1004h` enabled
  (`client/terminal_setup.rs:799`); `\x1b[I`/`\x1b[O` parsed
  (`raw_input.rs:1045-1046`); `shell/input.rs:316-328` OuterFocusGained →
  `repaint |= config.redraw_on_focus_gained` (default true,
  `config/model.rs:963`), re-query host appearance, push
  ClientShellFocus{focused:true}; OuterFocusLost → clear link hover +
  release input leases. Host cursor: `terminal_setup.rs:417`
  `should_draw_host_cursor` — Auto → platform default (macOS: false,
  `platform/macos.rs:184`), Native → false, Drawn → true; the frame
  preamble hides the cursor (`render_ansi.rs:616`) and the exit postlude
  restores `\x1b[?25h\x1b[0 q` (`terminal_setup.rs:403-415`).
- **Redraw model** — herdr repaints on events (`outcome.repaint`), diffing
  through ratatui's `Terminal` (incremental cell writes) with synchronized
  updates; an idle client writes nothing. WindowTitle/MouseCapture/bell
  arms do not repaint. venule pre-P9: unconditional `\x1b[H` + full-frame
  overwrite every 33ms tick (~30Hz) regardless of change.

## 2. venule implementation

- **`client/theme.blood`** (new, 588ea9a): packed-color helpers on herdr's
  wire format (rgb tag 33554432, C_RESET..C_WHITE), the 19-token `Palette`
  + all 18 built-ins verbatim (state.rs:78-527), `canonical_theme_name` /
  `palette_from_name` (unknown → catppuccin) / `sibling_theme_names`,
  `parse_color` (theme.rs:139-197), custom/mode overrides
  (`with_overrides`/`with_mode_overrides`, state.rs:553-640), `ThemeRuntime`
  + `runtime_from_values` (theme_runtime_config parity incl. the legacy
  ui.accent rule), `resolve_for_name`/`resolve_effective` (incl. AP_NONE
  → Dark), chrome semantics (`panel_contrast_fg`, `status_color`,
  `status_icon`, `notif_dot_color`, `appearance_from_rgb`), SGR helpers
  (`style_span`/`span_pad`) on venule's `client.ansi.build_sgr` discipline.
  17 tests.
- **`client/config.blood`** (c9bade8): P9 read helpers (`theme_auto_switch`,
  `theme_dark_name`/`theme_light_name`, `theme_custom`, `theme_runtime`,
  `ui_accent`, `ui_status_indicators`, `ui_sound_enabled`,
  `ui_toast_delivery` + `toast_delivery_venule`, `ui_redraw_on_focus_gained`,
  `ui_host_cursor`) and the write path (`upsert_section_value`,
  `upsert_section_bool`, `remove_section_key`, `apply_theme_edit`,
  `apply_indicators_edit`, `apply_sound_edit`, `apply_toast_edit`,
  `save_text` — herdr config/io.rs:571-635 + config/write.rs:21-77 ports;
  truncate write for config.toml, temp+rename stays herdr-internal). 6 tests.
- **Chrome wiring** (603057d): `desktop.blood` (tab bar + mode bar per
  §1; `DesktopInput.palette`), `sidebar.blood` (rows per sidebar.rs:140-170;
  box chrome surface_dim, status overlay0), `overlays.blood` (settings/help/
  confirm panels accent-border on panel_bg; selected choice
  contrast-on-accent bold; notification card per notifications.rs:107-180;
  SettingsInput gains `palette` + `indicator_style`), `render.blood`
  (frame + picker_frame themed; FrameInput gains `palette`), `main.blood`
  (render_once carries the palette; startup resolves
  `client.config.theme_runtime(cfg)` → `resolve_effective`).
- **Settings behavior** (603057d): j/k live-previews (resolve_for_name with
  mode = empty — preview parity); space/enter on the theme section saves via
  `apply_theme_edit` + `save_text`, re-parses the config (reload parity),
  re-resolves the palette and closes the overlay; esc cancels and restores
  `settings_open_palette`; indicator/sound/toast toggles persist immediately
  (herdr saves each edit on apply). The indicators section became herdr's
  Dots/Symbols choice (no Off — model.rs:113-117). Settings state now
  initialises FROM the config (UG13 read side).
- **UG7 host effects** (b3d884c): `endpoint.blood` decodes tag 6
  (sanitized via `sanitize_title` — ESC/BEL/ST stripped, None/empty →
  "venule"), tag 8 (mouse capture state) and tag 9 (bell count) into
  session fields; `main.blood` applies them after each drain (OSC 0 write,
  count × `\x07`, enable/clear mouse sets on change with the applied state
  seeded from `ui.mouse_capture`). Init writes `\x1b[?1004h`; cursor
  visibility follows `ui.host_cursor` (auto/native hidden — the pre-P9
  behavior; drawn → `\x1b[?25h`); the exit postlude gains herdr's
  `\x1b[0 q` DECSCUSR reset + `\x1b[?1004l`. `keymaps.extract_focus`
  separates `\x1b[I`/`\x1b[O` before the mouse/key paths (carry discipline
  per extract_pastes; lone trailing ESC stays in rest); focus-gained sets
  dirty under `ui.redraw_on_focus_gained`. 2 tests.
- **Redraw gating** (b3d884c + 1b375cd): `should_draw = dirty ||
  need_clear || note_changed`. dirty is set on input (n>0), screen-affecting
  server pushes (`rx_screen_last` — tags 13/14/19/20 only), note expiry,
  toast transitions, focus sync, popup-close refresh, focus-gained repaint;
  need_clear already marks the ~25 mutation sites; note_changed tracks the
  last-drawn note text. The first cut used a `visible_transient` superset
  (any overlay/note up → 30Hz) — the proof exposed two leaks (the startup
  config note held it for its whole TTL; WindowTitle re-pushes dirtied
  every tick via rx_bytes_last) and 1b375cd tightened it. Frames remain
  full-frame `\x1b[H` overwrites when drawn (§4).

## 3. Proof (evidence/p9/, `bash evidence/p9/proof.sh` → RESULT: PASS)

Five PTY runs (harness/pty_harness + render_capture, 100x30) against the
LIVE server with scratch configs (P8 proof-config shape; the live config
untouched):

1. **nord theme** — the chrome renders in the nord palette: 99 hits of the
   nord-only tab-bar panel_bg marker `48;2;46;52;64`; init sequences
   `\x1b[?1004h` + `\x1b[?25l` present.
2. **idle redraw** — 29 `\x1b[H` writes in a ~3.5s idle window (the
   pre-gating proof run measured 109; an unconditional 30Hz client writes
   ~100+) — event-driven repaint proven.
3. **settings persistence** — open → j → space saved `name =
   "catppuccin-latte"` + `auto_switch = false` into the scratch config
   (diff captured; the note "theme: catppuccin-latte saved" rendered;
   catppuccin chrome before, catppuccin-latte after — 162/158 marker hits);
   reopen → j → j previewed tokyo-night live (2 hits of the tokyo-night-
   only accent marker `48;2;122;162;247`) → esc cancelled: the file still
   says catppuccin-latte (cancel does not write).
4. **host_cursor drawn** — differential `\x1b[?25h` count: auto baseline 1
   (exit defer) vs drawn 2 (config-driven write + defer).
5. **bell + window title** — `printf '\a'` typed into a live shell pane →
   3 BEL bytes in the raw capture; a focus change → 2 OSC 0 title writes.

Preservation (all runs): pane.list 8=8, identical pane_id sets, focus
w9:p1Q preserved, workspace set 2=2, server pid 1716 never restarted, zero
scratch leaks. `blood test` 164/164 client (139 → 156 → 162 → 164) + 20/20
harness; `blood check` ok in both packages.

## 4. Divergences (documented, deliberate)

- **status vocabulary**: venule's status_label has no herdr AgentStatus
  equivalent for "input"/"stale" — they map to the blocked/unknown color
  families (theme.status_color).
- **toast delivery**: venule cycles 3 values (system/tui/off); herdr has 4
  (off/herdr/terminal/system). Write mapping: venule "tui" → herdr
  "herdr" (in-app delivery); read mapping collapses herdr/terminal → "tui".
- **host_cursor "drawn"**: herdr's Drawn mode makes the SERVER include the
  pane cursor in the frame; venule's surface protocol carries no per-pane
  cursor state, so "drawn" simply keeps the host cursor visible (static
  underscore prompts unchanged). auto/native → hidden (macOS default
  parity).
- **ClientChromePreferences not ported**: herdr persists sidebar
  width/section split/collapsed/agent-panel sort/collapsed groups — chrome
  state venule does not have (fixed-width text sidebar, no collapsing, no
  sorting). UG13 for venule = the config.toml write-back above (theme +
  toggles) + the config-read initialisation.
- **focus-lost**: herdr clears link hover + releases input leases; venule
  has neither → no-op (the gate keeps frames fresh via rx_screen).
- **focus-gained**: herdr also re-queries host appearance (OSC 10/11/996)
  and pushes ClientShellFocus{focused:true}; venule repaints only — the
  host-color query plumbing is not ported yet, so auto_switch light/dark
  palettes stay unreachable (appearance remains AP_NONE → Dark).
- **WindowTitle default**: "venule" (herdr: "herdr").
- **redraw model**: when drawn, venule still overwrites the FULL frame
  (`\x1b[H` + frame) — no cell-level diffing. The user-visible gap herdr
  closes with ratatui diffing (smoothness on slow links, synchronized
  updates) is not ported; the CPU/IO gap (30Hz idle writes) is closed by
  the gate. herdr's `\x1b[?2026h` synchronized-update wrapper is not
  ported.
- **mode-bar filler**: venule's P7 "─" filler is replaced by spaces under
  the row base style (herdr fills spaces); the P3a dim ATTRIBUTE is
  replaced by herdr's color-only muting (overlay0).
- **settings save errors**: herdr surfaces an endpoint error and keeps the
  overlay open; venule notes "theme: save failed (<path>)" and keeps the
  overlay open (same lifecycle, different error surface).

## 5. Residual risks

- Gating correctness rests on the audited mutation sites (25 need_clear
  sites + the dirty sites + rx_screen + note_changed). A future mutation
  that sets neither would leave a stale frame; the P10 ecosystem phase
  re-runs the P6i/P7/P8 evidence to re-verify.
- Full-frame overwrite (no diffing) can tear on slow terminals for large
  frames; herdr's synchronized updates would mitigate. Unmeasured.
- The bell proof depends on a live shell pane (w9:p47); a pane mid-editor
  would receive the staged printf as editor input (observed: worked).
- WindowTitle content is the server's template rendering — venule consumes
  what it is pushed (template parity is the server's responsibility).
- Live-server tests flake under concurrency (tab/pane-layout lifecycle) —
  rerun to confirm; the P9 proof runs are serial and were stable.