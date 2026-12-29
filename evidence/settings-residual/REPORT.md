# Settings overlay residuals (audit O2) — evidence + report

Date: 2026-12-29. Branch: pi-subagents/task-1-ccc5388-7265-s0-t0 (isolated
worktree; nothing pushed). Parity target: herdr 0.9.5 + Lucas's client.patch
(the patch does not touch toast delivery or theme appearance — verified by
grep of client.patch — so herdr 0.9.5 semantics apply verbatim).

## Residual 1 — the toast delivery selector collapsed herdr/terminal into "tui"

### Investigation (citations, herdr-src rev 2ecf19a9 = v0.9.5)

herdr's `ToastDelivery` has FOUR distinct paths (src/config/model.rs:63-69;
default Off, model.rs:1249-1252):

- `Off`      — nothing (src/server/notifications.rs:17).
- `Herdr`    — the in-TUI toast card: app/api.rs:1288-1306 sets
  `state.toast`, rendered inside the TUI.
- `Terminal` — a TERMINAL notification: server/notifications.rs:15 maps
  `Terminal -> NotifyKind::Toast`; client/notifications.rs:167-175 delivers
  it via `terminal_notify::show_notification` — terminal_notify.rs:11-30
  detect_backend (TERM_PROGRAM ghostty / iTerm.app / WezTerm,
  KITTY_WINDOW_ID, TERM xterm-ghostty / xterm-kitty / *wezterm*),
  :65-71 OSC 9 (ghostty/iterm2/wezterm), :73-82 OSC 99 (kitty structured
  title/body), :84-93 sanitize, :95-105 tmux passthrough.
- `System`   — the desktop notification: server/notifications.rs:16 ->
  `NotifyKind::SystemToast`; client/notifications.rs:176-184 ->
  `platform::show_desktop_notification` (macOS: osascript).

The settings overlay lists four choices
(settings_overlay.rs:185-197: `["off", "inside herdr", "via terminal",
"via system"]`; settings.rs:19-27 toast_index Off=0/Herdr=1/Terminal=2/
System=3; settings.rs:104 choice count 4). The delivery semantics are
therefore REAL — venule's collapse of `herdr`+`terminal` into `tui` lost a
distinct path (venule had no OSC 9/99 backend at all; the old
config.blood comment said "venule has no OSC 9/99 backend — P6i scoped it
out; documented divergence").

### Changes

- `client/config.blood:1268-1299` — `toast_delivery_venule` keeps
  "terminal" distinct (was collapsed to "tui"); new `toast_delivery_herdr`
  is the write-side inverse (tui->herdr; write.rs:37-40 serializes the four
  herdr values).
- `client/overlays.blood:212-244` — new `toast_delivery_label` (herdr's
  labels), `toast_delivery_choices` (herdr's order), `toast_delivery_index`
  (herdr toast_index).
- `client/overlays.blood:320-336` — the toast section now renders herdr's
  four distinct choices with the active delivery carrying the cursor "▸"
  (compact venule rendering: no description line, no row gaps — herdr's
  render_choice_section row_gap spacing is herdr popup geometry; the
  four-choice set + labels + order are the parity surface).
- `client/termnotify.blood` (NEW) — port of herdr terminal_notify.rs:
  `sanitize`, `backend_for`, `osc9_sequence`, `osc99_sequence`,
  `tmux_wrap`, `notification_sequence` (pure; env values are parameters)
  and `show` (reads env, writes the sequence via client.host.write; false
  when the host terminal has no backend — herdr's Ok(false)).
- `client/main.blood:693-703` — "terminal" delivery fires the OSC 9/99
  notification once per notification (alongside the existing "system"
  osascript path); `client/main.blood:1928-1948` — the settings cycle is
  herdr's four-value order (off -> inside herdr -> via terminal -> via
  system -> off) and persists through `toast_delivery_herdr`;
  `client/main.blood:240-249`+`client/main.blood:352-354`+
  `client/main.blood:812-818` — appearance wiring (residual 2).

## Residual 2 — palette auto light/dark unreachable (appearance query path)

### Investigation (citations)

herdr detects the host terminal's appearance with a VT query:

- Query: `\x1b[?996n` (HOST_COLOR_SCHEME_QUERY_SEQUENCE,
  terminal_theme.rs:59), written at startup and on focus gain
  (client/mod.rs:582-587, 965-966; terminal_geometry.rs:182-188;
  shell_runtime.rs:731).
- Reply: `\x1b[?997;1n` (dark) / `\x1b[?997;2n` (light) —
  raw_input.rs:55-56, parsed by parse_host_color_scheme_report
  (raw_input.rs:1105-1111; `\x1b[?997;0n`/`\x1b[?997;3n`/`\x1b[?998;1n`
  are Unsupported, raw_input.rs:1958-1971). A split report reassembles
  across reads (raw_input.rs:1975-1985).
- DEC mode 2031 (`\x1b[?2031h` enable, `\x1b[?2031l` disable,
  terminal_theme.rs:60-61; terminal_setup.rs:83-91 + TerminalGuard) makes
  the terminal report scheme CHANGES spontaneously.
- Handling: shell/input.rs:335-347 — `host_appearance = Some(appearance)`
  (explicit); the palette re-resolves under `theme.auto_switch`
  (app/mod.rs:317-349 resolve_effective_theme; unknown appearance -> Dark,
  app/mod.rs:324-326; dark_name/light_name config keys theme.rs:64-69).
- Fallback: OSC 10/10/11 default-color queries (terminal_theme.rs:57) +
  `RgbColor::inferred_appearance` luminance rule (terminal_theme.rs:22-28;
  shell/input.rs:349-368 — inference only when no explicit report).

venule already carried the RESOLUTION half (config.blood theme_auto_switch/
dark_name/light_name reads; theme.blood AP_* + resolve_effective +
appearance_from_rgb + parse_rgb_response) but nothing ever emitted the
query or consumed a reply — `host_appearance` stayed AP_NONE forever
(main.blood), so auto light/dark was unreachable.

### Changes

- `client/config.blood:1124-1160` — port of the protocol surface:
  `host_appearance_query_sequence` (\x1b[?996n),
  `host_appearance_report_enable_sequence` (\x1b[?2031h),
  `host_appearance_report_disable_sequence` (\x1b[?2031l),
  `parse_host_color_scheme_report` (exact-match raw_input.rs:1105-1111).
- `client/keymaps.blood:1105-1172` — `extract_host_color_scheme_reports`:
  carries split reports + rest discipline identical to extract_focus/
  extract_pastes (a lone trailing ESC stays in rest — extract_pastes'
  documented choice).
- `client/main.blood:240-249` — startup emits the query + mode 2031
  enable; `client/main.blood:218` — the teardown defer disables mode 2031
  (herdr's TerminalGuard); `client/main.blood:826-834` — focus-gained
  re-query; `client/main.blood:837-849` — the reply updates
  `host_appearance` and re-resolves the palette under auto_switch.

## Proof (PTY captures — proof.sh, both harness runs exit 0)

The live server carries an ACTIVE Herdr Omni popup surface (persisted
client-shell state); while it is open EVERY key routes to it (main.blood
popup gate, herdr input.rs:632-634). Both runs open with an ESC that
cancels the popup, then drive venule.

Run 1 (toast, frames/toast/):
- `frame-09` — settings overlay, toast section, INITIAL state: four
  distinct choices `off / inside herdr / via terminal / via system`,
  cursor on "via system" (config delivery = "system").
- `frame-12` — after three spaces: cursor on "▸ via terminal"
  (cycle system -> off -> inside herdr -> via terminal).
- `config/toast.toml` after the run: `delivery = "terminal"` — the
  four-value cycle persists through `toast_delivery_herdr`.

Run 2 (appearance, frames/appearance/):
- `*-session.raw` contains the startup query `\x1b[?996n` + `\x1b[?2031h`
  (grep count 1 each) — emitted before any reply.
- `frame-07` — desktop chrome DARK (catppuccin panel_bg 48;2;24;24;37).
- `frame-08`..`frame-14` — after the injected `\x1b[?997;2n` light report
  the chrome FLIPS to catppuccin-latte (panel_bg 48;2;239;241;245;
  zero dark panel cells). auto_switch + dark_name/light_name resolution
  driven by the host report.

## Tests

Baseline 206/206 (the two live-API scratch tests are flaky; the one that
failed on the baseline run passed on rerun). After the change:
**215/215 green** (`blood check` ok; `blood test` 215 executed, 215
passed). New tests (9):

- client/termnotify.blood (6): backend_for follows detect_backend;
  sanitize strips control bytes; osc9_sequence formats; osc99_sequence
  kitty structured form; tmux_wrap doubles ESCs; notification_sequence
  picks the backend + wraps tmux.
- client/config.blood (2): toast delivery mappings keep herdr's four
  choices distinct (read+write+round trip+edit); host appearance protocol
  + auto light/dark resolution (protocol sequences, exact-match report
  parsing, auto_switch config -> resolve_effective under
  AP_NONE/AP_DARK/AP_LIGHT, sibling defaults).
- client/keymaps.blood (1): extract_host_color_scheme_reports pulls 997
  reports and carries splits.
- Extended: overlays.blood "settings_frame renders sections" now asserts
  the four distinct toast choices + the cursor + label/index helpers.

## Honest residual

1. **The toast section rendering is compact, not geometry-exact**: herdr's
   render_choice_section adds a description line
   ("choose where background popup notifications should appear") and
   row gaps (row_gap=1 between choices); venule renders the title + four
   choice rows only. The four-choice SET, labels, order and cursor
   semantics are parity; the popup geometry is venule's documented
   minimal style.
2. **OSC 10/11 appearance-inference fallback not ported**: herdr also
   queries the default colors (`\x1b]10;?\x1b\\\x1b]11;?\x1b\\`,
   terminal_theme.rs:57) and infers appearance from background
   luminance when no explicit scheme report arrived (shell/input.rs:
   349-368; terminal_theme.rs:22-28). venule carries the pure halves
   (theme.blood appearance_from_rgb + parse_rgb_response) but the OSC
   response needs OSC framing (\x1b] ... \x1b\\ or BEL) in the input
   stream — a further extraction stage beyond the fixed 9-byte CSI
   report — and stays a residual. The primary 996/997 + mode-2031 path
   (Ghostty-class terminals) is ported and proven.
3. **herdr's held-ESC reply window not ported**: herdr holds a lone
   trailing ESC for one idle flush so a reply split at its ESC
   introducer stitches back together (raw_input.rs:289-296, 339, issue
   #549). venule's extractor carries only proper prefixes of length 2-8;
   a report split exactly between ESC and "[" is mangled (rare — the
   harness/terminal delivers the 9-byte report in one write). Same class
   of residual venule already accepted for bracketed pastes.
4. **Focus-gained re-query fires per focus event** (herdr
   raw_input.rs:995-998 does the same), but venule has no
   reply-quiet-window bookkeeping (herdr HOST_REPLY_QUIET_WINDOW,
   raw_input.rs:236) — harmless here because the query is idempotent.
5. The proof runs against the live server's persisted Herdr Omni popup
   state; the ESC-first step is a proof-harness accommodation, not a
   venule change.