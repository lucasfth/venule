# DESIGN — P6i: FIDELITY BUNDLE (PARITY PUSH)

Status: **5 of 5 fidelity items implemented + PROVEN** on top of main
(P8 @ 2895291), plus the UG18 resize-reflow fix. Item 4 (copy-mode word
motion + prompt-editor keys) and item 5 (agent notifications) are now
**implemented + proven** (§5-§6); UG19 is **at parity** (herdr itself caps at 1000
lines). Grounding read from the pinned herdr source `.refs/herdr-src`
(rev 2ecf19a9, v0.9.5, protocol 22) — read-only — and LIVE-probed against
the running server (pid 1672, never restarted; scratch-only mutations).
Blood-only tooling (no new Python); `blood check`/`test`/`lint`/`build`
after every step; conventional commits, each increment pushed.

Pushed SHAs (origin/main == main): `e3b711b` (item 1 CJK width),
`5810061` (UG18 resize reflow), `4b550f9` (item 3 host tokens),
`a15ee18` (item 2 bracketed paste), `aa3604e`+`737012f` (item 4 copy-mode
word motion + prompt-editor keys), `95148e4` (item 5 notification card),
`061bcb1` (harness positioned-cursor VT), `810cc39` (item 4/5 proof evidence).

Test total: **129/129** client tests pass (112 carried → 117 item 4a → 122
item 4b → 129 item 5), plus **20/20** harness tests. `blood lint` categories
identical to baseline (needless_clone advice 15 → 11, an improvement). Every
proof preserves: pane.list 8=8, identical pane_id sets, focus preserved,
server pid 1672 never restarted, zero scratch leaks.

---

## 1. Item 1 — CJK/emoji display width (IMPLEMENTED, `e3b711b`)

**herdr grounding.** Display width is UAX #11 + UTS #51 (`ui/text.rs`
`display_width` / `take_prefix_width`). The surface blit skips the
`cell_width - 1` following cells of a wide grapheme
(`protocol/render_ansi.rs:622-645`). `cell_width`
(`render_ansi.rs:750-770`) carries the halfwidth-katakana voiced-mark
special case: U+FF66..FF9D are narrow, U+FF9E/FF9F are Wide. The LIVE
server (`cjk_probe.blood`) encodes a wide grapheme as
`[wide grapheme][spacer-tail SPACE]` with `skip=false` (e.g. `界` at cell[4],
a space at cell[5]; `🦀` at cell[13], space at cell[14]).

**venule gap.** `render.blood` counted 1 codepoint = 1 column, so CJK/emoji
titles desynchronised the column layout.

**Implementation.** `render.blood`: `cell()` truncates/pads in CELLS; new
`vis_width`/`vis_width_rev` over `std.text.str_width`; `copy_frame` slices
rows width-aware. `ansi.blood`: `fit_width` walks grapheme clusters
(`next_grapheme` + `grapheme_width`; styles stay codepoint-indexed); added
`fitted_width`. `desktop.blood`: `surface_line` reproduces herdr's blit
(emit the symbol, skip `cell_width - 1`); new `cell_width()` with the
katakana special case; `tab_segments`/`fit_visible`/`mode_bar_row` measure
in cells; fixed a pre-existing narrow-frame overflow of the tab-bar
placeholder; added `priv surface_line_old` as a regression guard.
`sidebar.blood`: `cp_len`/`vis_len` now `std.text.str_width`.
`overlays.blood`: settings tab row measures in cells.

**Tests.** 12 new width tests (106 total at the commit).

**Divergences.** None material — venule adopts herdr's cell model verbatim.

---

## 2. UG18 — resize reflow via the surface lease (IMPLEMENTED, `5810061`)

**The gap (AUDIT UG18).** Before P7 a terminal resize only re-rendered
venule locally — the pane PTYs kept stale dimensions. P7 landed
`ClientShellResize` on SIGWINCH, but the reflow ALSO needs the server's
geometry claim.

**herdr grounding.** The claim path
(`set_client_shell_surface_active` → `claim_shell_tab_geometry`,
`surface_interest.rs:75-90`) runs ONLY from the `client_shell.surface.set`
LEASE request (`endpoint_requests.rs:41`, ClientShellSurfaceSet). The
hello's `surface_active` flag merely sets the connection flag
(`headless.rs` ClientShellConnected). `client_views.rs:736
resize_shell_tab_if_controller` gates the reflow on being the tab's
controller. The real herdr client sends the lease from its activation
subsystem (`client/endpoint/activation/protocol.rs surface_interest_request`
`{active:true/false}`, paired with `ClientShellFocus` on
activation/rollback, `activation.rs:376-482`).

**Grounding discovery (`controller_probe.blood`).** A second client shell is
connected — Lucas's persistent herdr TUI (pid 25951, /dev/ttys000, 196x65) —
and it owns the tab geometry. WITHOUT a surface lease, venule's hello
geometry is ignored (the scratch pane's `viewport_rows` stayed 65 through
hello+resize). Sending tag 15 `client_shell.surface.set{active:true}` with
the session `boot_id` fired the claim: PTY 65→22 (hello geometry applied),
then `send_resize(90,20)` → 22→20 (reflow works).

**Implementation.** `endpoint.blood`: `Snapshot.boot_id` (parsed; empty
sentinel degrades), `surface_set_request_frame` (tag 15
ClientShellEndpointRequest + boot_id + `{"method":"client_shell.surface.set","params":{"active":bool}}`
— the `wire.rs` roundtrip-test shape verbatim), `send_surface_set`.
`main.blood`: a `lease_boot` latch — after the first snapshot carries a
boot_id (and again if the server restarts and reports a new one), send
`surface.set{active:true}` once. The claim stays server-gated: a focused
other viewer keeps ownership (herdr semantics), so a second client is never
stolen from.

**Proof (`evidence/p6i/resize`).** SERVER-SIDE (immune to the zsh-startup
race that made an in-pane `stty` differential flaky): two mid-run geometry
queries bracket a staged 100x30→120x34 resize under the Blood PTY harness.
Pre-resize the scratch pane carries venule's hello-era geometry
(`viewport_rows` 23, rect 80x23 — the lease claim applied, NOT the other
client's 65); post-resize it is reflowed to the declared surface
(`viewport_rows` 33, rect 120x33). The differential 23→33 is the proof; a
stale pane repeats 23. The in-pane `stty size` outputs are kept as a soft
client-side cross-check (they agree: `33 119`).

**Tests.** 2 (lease wire format active true/false; boot_id extraction
present + absent).

**Divergences.** Venule sends the lease unconditionally after the first
snapshot; herdr's client sends it on activation/rollback paired with
`ClientShellFocus`. Venule does not track outer terminal focus (UG7
deferred), so it never sends `ClientShellFocus` — but the claim is
server-gated on a focused other viewer, so ownership is never stolen. The
lease is re-sent on a server restart (new boot_id).

---

## 3. Item 3 — host-summary token rendering (IMPLEMENTED, `4b550f9`)

**herdr grounding.** `protocol/wire.rs` `ClientShellWorkspace` carries
`tokens: Vec<(String,String)>`, `git_ahead_behind: Option<(usize,usize)>`,
`branch: Option<String>`. `ui/sidebar/tokens.rs`: `GitStatus` is filtered
when both counts are zero (`:157-161`); `Custom` tokens render their label
verbatim. `ui/sidebar.rs:246-265`: `GitStatus` renders `↑{ahead}` (green) /
`↓{behind}` (red); `Branch` renders with the secondary style. Lucas's live
config renders the space rows explicitly:

```toml
[ui.sidebar.spaces]
rows = [["$host_load"], ["$host_storage"], ["state_icon", "workspace"], ["branch", "git_status"]]
```

`tokens_probe.blood` confirms only the FIRST workspace on a machine carries
the host-summary tokens (w6 `host_load`/`host_storage`; w9 `tokens:[]`).

**venule gap.** The endpoint parser dropped `tokens`/`branch`/
`git_ahead_behind`; the sidebar never showed the host summary.

**Implementation.** `endpoint.blood`: `SnapshotWorkspace` gains `branch`,
`git_ahead`, `git_behind`, `host_load`, `host_storage`; `parse_snapshot`
extracts them — `branch` via `str_or` (null → ""), `git_ahead_behind` via a
try-guarded array read (a null value makes `get_field` return `Some(null
cursor)` whose `next_elem` errors; the guard degrades null/malformed to
0/0 instead of failing the whole snapshot), `tokens` scanned by kind.
`sidebar.blood`: `SidebarGroup` gains the token fields (`build_groups`
initialises empty/zero); `attach_tokens` fills them from the snapshot by
workspace_id; `token_row` renders an indented muted line at exactly
`content_w` cells; `branch_git_text` builds `branch ↑a ↓b` (arrows only when
non-zero); `sidebar_frame` renders `host_load`/`host_storage` ABOVE each
workspace header and `branch`+`git_status` BELOW — herdr's order.
`main.blood`: `render_once` carries the snapshot workspaces and attaches the
tokens before the sidebar frame (the two call sites now pass the snapshot
fields by borrow — needless_clone advice 15 → 11).

**Proof (`evidence/p6i/tokens`).** Runs the real client in `--sidebar` mode
against the live server (read-only; no scratch tab). The token lines render
from the live snapshot — `host_load` "65% 8.2G", `host_storage` "37G 80%",
branch "main" — once per sidebar (first workspace only; w9's tokens are
empty). Values are live (they fluctuate), so the checks match the token
FORMAT, not exact values. Cell-width invariance is proven by the unit tests.

**Tests.** 3 (parse live shape + null/missing cases; attach matching/absent;
frame rendering with cell-width invariance).

**Divergences.** Venule's sidebar is PANE-based (machine → workspace header
→ pane rows); herdr's is SPACE-based. The host-summary lines attach to each
workspace group in herdr's relative order (host tokens above the workspace
line, branch/git below). Venule renders them muted rather than herdr's
per-token colours (text capture; the ↑/↓ glyphs carry the semantic).

---

## 4. Item 2 — bracketed paste (IMPLEMENTED, `a15ee18`)

**herdr grounding.** `raw_input.rs:57-70`: `BRACKETED_PASTE_START`
`\x1b[200~` / `BRACKETED_PASTE_END` `\x1b[201~`;
`complete_text_bracketed_paste` returns the UTF-8 payload when `data` is
exactly one complete bracketed paste. `RawInputEvent::Paste(String)`
(`input.rs:282` routes it). The server `pane.rs:3703 try_send_paste` /
`paste_payload` wraps `\x1b[200~…\x1b[201~` only when
`bracketed_paste_enabled()`; `api_helpers.rs:25-28 encode_api_text` does the
same for API text.

**venule gap.** No DECSET 2004 enable and no paste-marker handling — a
multi-line paste reached the pane as individual keystrokes.

**Implementation.** `host_term.c`: `venule_term_init` writes
`\x1b[?2004h` (best-effort), `venule_term_restore` writes `\x1b[?2004l` —
the host terminal now wraps pastes for venule, exactly as herdr's client
does. `keymaps.blood`: `extract_pastes(chunk, carry)` scans `carry++chunk`
for `\x1b[200~ <payload> \x1b[201~` and returns `(payloads, rest,
new_carry)`: a complete paste yields its UTF-8 payload with both markers
consumed; a trailing INCOMPLETE paste is carried verbatim (start marker
included) so a paste split across reads reassembles; a trailing PARTIAL
start marker (length 2-5 prefix) is carried; a lone trailing ESC stays in
rest (the `decode_keys` "esc" path, matching `mouse.parse_stream`). Every
other byte passes through to the mouse/key path untouched. `main.blood`: a
`paste_carry` latch; the key chunk runs through `extract_pastes` BEFORE
`mouse.parse_stream` (the markers must not reach the key decoder); extracted
payloads are forwarded to the selected pane via `pane.send_text` (the popup
gate matches the key path — herdr routes Paste through the same dispatch).

**Key design — no double-wrapping.** The payload is forwarded RAW (not
pre-wrapped). Herdr's `pane.send_text` encodes it through
`encode_api_text`, which adds `\x1b[200~/\x1b[201~` iff the pane app has
DECSET 2004 — so a bracketed-paste app sees a paste and a plain app sees the
text, with no double-wrapping.

**Proof (`evidence/p6i/paste`).** Runs the real client under the Blood PTY
harness and sends a staged bracketed paste + enter into a scratch pane (the
harness key event writes the raw bytes, emulating a 2004-enabled terminal).
Two load-bearing checks: (1) the raw capture contains venule's
`\x1b[?2004h` enable (host_term.c); (2) the frame shows the pasted command
EXECUTED ("PASTED_V6I" output) with no literal marker garbage — i.e. venule
parsed the markers, forwarded the payload and herdr delivered it.

**Tests.** 1 test, 8 cases (complete paste; paste amid surrounding keys;
multiple pastes; incomplete-paste carry + completion; partial-start-marker
carry + reassembly; non-paste passthrough; multiline payload preserved; lone
ESC passthrough).

**Divergences.** Herdr's byte framer has an escape-grace timeout for
lone-ESC disambiguation; venule's `extract_pastes` carries partial markers
of length 2-5 but leaves a lone ESC in rest — a paste split exactly after
the ESC (1-byte boundary) would rarely misassemble (terminals emit the
markers atomically with the payload). Copy-mode/picker/prefix-mode paste
edge cases forward to the pane (rare); the main path (popup gate + pane)
covers daily use.

---

## 5. Item 4 — copy-mode word motion + prompt-editor keys (IMPLEMENTED, `aa3604e` + `737012f`)

**herdr grounding.** The API method `pane.copy_motion` (params
`pane_id`, `cursor{row,col}`, `motion`, `content_revision`; response
`pane_copy_motion {pane_id, cursor, content_revision}`) moves a copy-mode
cursor. `PaneCopyMotion` (`app/api/panes.rs:292-362`): `LineEnd`,
`FirstNonBlank`, `NextWordStart`, `PreviousWordStart`, `NextWordEnd`,
`NextBigWordStart`, `NextBigWordEnd` → `TerminalWordMotion::NextStart/
NextEnd/…`. The prompt editor `text_editor.rs handle_key` key table:
Left/ctrl-b, Right/ctrl-f, Home/ctrl-a, End/ctrl-e, alt-b/alt-f word
boundary, ctrl-u/ctrl-k/ctrl-w kill. `copy_mode.rs`:
`first_non_blank_col`/`last_character_col`/`copy_mode_page_lines`. LIVE
probe (`nc -U herdr.sock`): from cursor (5700,0), `next_word_start` → col 8,
`previous_word_start` → col 0, `line_end` → col 36.

**venule gap (before).** Copy mode exists (P6b, `DESIGN-p6b-copy-mode.md`) —
scrollback navigation + selection — but had NO word/paragraph motion (only
h/j/k/l, g/G, ^, $), and the rename + copy-search prompts were APPEND-ONLY
text boxes with no cursor.

**Implementation — item 4a (copy-mode word motion, `aa3604e`).** Venule's
copy mode navigates a codepoint-indexed scrollback snapshot (`render.copy_lines`),
so the motion is reproduced CLIENT-SIDE rather than via the server's
`pane.copy_motion` API: `render.blood` gains private `word_class`/`cp_at`/
`class_at`/`advance`/`retreat` and public `copy_word_motion(lines,row,col,
motion,big)` (motion 0=w,1=b,2=e) + `copy_paragraph_motion(lines,row,col,
direction)`, mirroring herdr's atom classes (`COPY_MODE_WORD_SEPARATORS`,
`src/pane/terminal.rs:97` — the `!"#$%&'()*+,-./:;<=>?@[\]^`{|}~` punctuation
set) with line boundaries as whitespace atoms, big-word merge, and paragraph
blank-line scan. The `main.blood` copy router binds w/b/e/W/B/E/{/} between
the `^` and `v` blocks; `{`/`}` clamp `copy_col` to the blank line's last
codepoint. Edge motions return the cursor unchanged (herdr's `None → no move`,
`panes.rs:365-370`).

**Implementation — item 4b (prompt-editor key table, `737012f`).**
`render.blood` gains `pe_class`/`pe_byte_at`/`pe_word_boundary`,
`pe_render_cursor(text,col)` (a "_" glyph at the codepoint position) and
`prompt_edit_apply(text,col,killed,label) -> (str,u64,str)` mirroring
`text_editor.rs handle_key`: movement left/ctrl+b, right/ctrl+f, home/
ctrl+a, end/ctrl+e, alt+b/alt+f; bs/ctrl+h, delete/ctrl+d; kills ctrl+u/
ctrl+k/ctrl+w/alt+bs/alt+d; ctrl+y yank; printable insert AT the cursor
(single-entry kill ring). `CopyFrameInput` gains `search_col`; `main.blood`
carries `rename_col`/`rename_killed` + `search_col`/`search_killed`, sets the
cursor on prompt entry (rename-pane prefills → cursor at end), renders the
cursor via `pe_render_cursor`, and routes both dispatch blocks through
`prompt_edit_apply`.

**Tests.** 10 (5 item 4a: w crosses a line, b, e, paragraph, big-word;
5 item 4b: movement, kills, yank, insert-at-cursor, cursor rendering).

**Proof (`evidence/p6i/copy-motion`, `evidence/p6i/prompt-editor`).** Both
run the real client read-only under the Blood harness. copy-motion: `g`
reaches the top (`[COPY] r1/`), `w`×30 crosses line boundaries into the
mid-scrollback (`r6`); the `│▸` gutter + `[COPY]` status render.
prompt-editor: ctrl+a homes the cursor (`/_abc`), X inserts AT the cursor
(`/X_abc`), and the append-only form (`/abcX_`) is absent. Both PASS with
preservation holds.

**Divergences.** (1) Word motion is CLIENT-SIDE (`render.copy_word_motion`
over the scrollback snapshot), not the server's `pane.copy_motion` API —
venule's copy mode is codepoint-indexed, so herdr's atom-class semantics are
reproduced locally. (2) The omni picker filter stays append-only (it is a
filter, not a TextEditor). (3) ctrl+backspace == ctrl+h in the byte world
(one-char delete); `alt+bs` is the word-kill chord. (4) Non-ASCII letters
classify as "other" (herdr uses Unicode `is_alphanumeric`), so only mixed
ASCII+non-ASCII runs diverge.

---

## 6. Item 5 — agent notifications (IMPLEMENTED, `95148e4` + harness `061bcb1`)

**herdr grounding.** `wire.rs:1367 SemanticNotification { kind:
SemanticNotificationKind (NeedsAttention/Finished/UpdateInstalled/Custom),
title, body: Option, sound: Option (Done/Request), agent, workspace_id,
tab_id, pane_id }`. It is `ServerMessage` **wire tag 14** (frozen variant
order — verified against the `wire.rs` frozen-tag test: PaneSurface=13,
ClientShellError=15, EndpointControl=20; the unit variant
`ReloadSoundConfig` occupies tag 7, which a naive variant index misses).
Venule's `process_message` skips it (handles only tag 20 EndpointControl
+ tag 13 PaneSurface). `client/shell/notification_policy.rs`: queue 8;
durations NeedsAttention 8s, Finished 5s, UpdateInstalled 3s, Custom 5s.
`client/shell/notifications.rs render_notification_card`: bordered card,
`content_width = max(width(title), width(body)) + 6`, height 3 or 4,
position from `ToastHerdrPosition`.

**venule gap (before).** A `settings_toast` config exists (system/tui/off)
but there was NO SemanticNotification render path — tag 14 was parsed
nowhere and notifications never rendered. Agent state IS rendered
persistently in the sidebar (`status_label` working/done/input/blocked/
idle/stale), so the marginal gap was the transient toast only.

**Implementation (`95148e4` + harness `061bcb1`).** `endpoint.blood`: a
`Notif { kind, title, body, position, ticks }` type + `Session.notif_current`
/ `notif_queue` / `notif_ticks` / `notif_fired` / `toast_delivery`; the tag-14
branch in `process_message` decodes kind/title/body and the
sound/agent/workspace/tab/pane Options (discarded) + position (None →
BottomRight, herdr's default); durations kind0=240/kind1=150/kind2=90/else=150
ticks (30 ticks/s ≈ 33ms); `tick_notifications` decrements and promotes with
herdr's `MAX_QUEUED_NOTIFICATIONS=8` cap (oldest evicted via re-slice).
`overlays.blood`: `notification_card(title,body,kind,cols)` (width =
max(title_w,body_w)+6 clamped to cols; height 3 no-body / 4 with; kind-colored
status dot) + `notification_position(rows,cols,position,card)` (1-cell margin).
`clipboard.blood`: `osascript_notify(title,body)` via `std.sys.spawn_stdin`.
`main.blood`: a `--toast <delivery>` flag overrides `settings_toast`; "system"
fires `osascript_notify` once (`notif_fired` latch), "tui" composites the card
over `render_once` via `\x1b[y;xH`, "off" drops at arrival. `harness/vt.blood`:
the replay VT now honors POSITIONED cursor moves (`row;col H`) — previously
every `H` forced home (0,0), which dropped the floating card from the frames.

**Tests.** 7 (3 endpoint: tag-14 parse, queue-cap-8 eviction, tick promotion
+ "off" drop; 4 overlays: card render, no-body 3-row, width clamp, position
anchor).

**Proof (`evidence/p6i/notification`).** The original design assumed
SemanticNotification was event-driven only (no on-demand trigger). That was
WRONG for the proof: `herdr notification show <title> --body <text>` fires one
on demand (it returns `shown:true`). The proof runs the real client with
`--toast tui`, fires `herdr notification show` mid-run, and verifies the
server reported `shown:true` AND the card (`● title` / body, bordered) is
composited into the replayed frames. PASS with preservation holds. The
positioned-card capture depends on the `harness/vt.blood` positioned-`H` fix.

**Divergences.** Venule's card approximates herdr's `render_notification_card`
(basic SGR for the kind dot / dim border rather than herdr's surface1/accent
palette; the "system" delivery fires a plain `osascript display notification`
rather than herdr's NSUserNotification). `--toast` overrides the live config
for a proof run without editing `~/.config/herdr/config.toml`.

---

## 7. UG19 — full-history copy/search scope (AT PARITY)

**herdr grounding.** `api_helpers.rs:117`:
`lines.map(|lines| lines.min(1000))` — herdr caps API scrollback retrieval
at 1000 lines (default 80); the server scrollback limit is 10MB.

**venule state.** Caps at 1000 (documented).

**Status: at parity.** Herdr itself caps at 1000 lines, so "full history"
is server-side bounded for BOTH. Venule's 1000 cap equals herdr's cap; a
true full-history copy/search would require a server scrollback-streaming
change beyond the 1000-line API cap. Deferred as a herdr-side bound, not a
venule gap.

---

## 8. Residual risks / prerequisites

- **UG7 (outer terminal integration) deferred.** Venule does not track
  outer focus (DECSET 1004 `\x1b[I`/`\x1b[O`) and never sends
  `ClientShellFocus`. The UG18 lease claim is server-gated, so a focused
  other viewer keeps ownership — venule neither steals nor is stolen from,
  but it also does not proactively re-claim on focus gain the way herdr's
  client does. Prerequisite for full activation parity.
- **Item 4 / Item 5 implemented + proven** (§5-§6). Neither blocks the
  shipped items; both preserve server state (8=8, focus, pid 1672).
- **Live-server coupling.** Every proof runs against the LIVE herdr server
  (pid 1672) and Lucas's persistent TUI (pid 25951) is a second client
  shell — the UG18 lease claim and the token rendering both depend on the
  server's multi-client ownership semantics. Proofs capture focus/pane
  baselines dynamically and restore them.
- **zsh-startup race.** The PTY harness's staged keys can land before a
  fresh scratch tab's zsh is ready (the macOS PTY winsize race compounds
  it). The paste/resize proofs use a delayed + retried schedule and
  server-side geometry queries to stay robust.