# DESIGN — P6b: COPY MODE parity (scrollback navigation + selection + copy)

Status: implemented on top of main @ 8efb45c (P6a). Grounding read from the
pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only.

## 1. How herdr copy mode works (grounding)

### Entry / exit bindings

- The copy-mode binding is the herdr config field `copy_mode`; the default is
  **`prefix+[`** (tmux-style) — `src/config/model.rs:1161`
  (`copy_mode: BindingConfig::one("prefix+[")`), with the test
  `copy_mode_uses_tmux_prefix_bracket_by_default` at
  `src/config/keybinds.rs:1698`. The prefix itself defaults to **`ctrl+b`**
  (`src/config/model.rs:1123`).
- The key table maps the binding to `KeybindAction::CopyMode`
  (`src/input/keybindings.rs:56,125`); the client shell dispatches it to
  `enter_copy_mode` (`src/client/shell/actions.rs:166-167`).
- `enter_copy_mode` (`src/client/shell/copy_mode.rs:12-102`) snapshots the
  focused pane's scroll metrics, sets the cursor to the live viewport top (or
  the visible cursor position), clears any selection, and switches the shell
  to `ClientShellMode::Copy`.
- Exit paths in `route_copy_mode_key` (`copy_mode.rs:104-263`):
  - `q` — exit without copying (line 206).
  - `Esc` — first press clears an active selection/search; a second press
    (nothing to clear) exits (lines 113-138).
  - `Enter` and `y` — copy the selection, then exit (lines 139-144, 207-211;
    `exit_copy_mode(true, …)` at 813-855 requests the copy before dropping
    the mode).
  - On exit the pane scroll offset is restored to the entry offset
    (`push_pane_scroll_offset(entry_offset_from_bottom)`, line 848).

### Navigation keys (in copy mode)

From `route_copy_mode_key` (copy_mode.rs:112-263):

- cursor: arrows + `h`/`j`/`k`/`l` (vi), `Home`/`0` (column 0), `End`/`$`
  (line end), `^` (first non-blank col).
- pages: `PageUp`/`PageDown` (full page), `Ctrl+b`/`Ctrl+f` (full page),
  `Ctrl+u`/`Ctrl+d` (half page). Page size = `copy_mode_page_lines`
  (`src/copy_mode.rs:33-41`): full = `height - 2`, half = `height / 2`,
  minimum 1.
- history ends: `g` (top: cursor row 0, offset = max), `G` (bottom: cursor =
  last row, offset 0) — `move_copy_history` (copy_mode.rs:578-601).
- word/paragraph motion (`w b e W B E { }`) and `$`/`^` are delegated to the
  server via `pane.copy_motion` (`dispatch_next_copy_operation`,
  copy_mode.rs:698-787); the coordinate space is absolute rows over
  scrollback + screen (row 0 = oldest retained line;
  `total_rows = max_offset_from_bottom + height`, copy_mode.rs:523-537).
- search: `/` `?` prompts, `n`/`N` repeat — server-side `pane.copy_search`.

### Selection model

Visual-style, not block (`begin_copy_selection`, copy_mode.rs:643-668):

- `v` or `Space` — characterwise visual: anchor = cursor point (row, col);
  moving the cursor extends the selection.
- `V` — linewise visual: anchor = (cursor row, full-line range).
- `sync_copy_selection` (670-696) keeps the selection as the ordered
  anchor→cursor range on every motion. There is no block/rectangular mode.

### Copy / clipboard mechanism

`exit_copy_mode(true)` → `request_selection_copy` (actions.rs:271-301) sends
**`pane.selection.read {pane_id, anchor{row,col}, cursor{row,col},
content_revision}`** (`src/api/schema/panes.rs:250-256`, method name at
`src/api/schema.rs:174`). The server extracts the text and returns it; the
client writes it with `crate::selection::write_osc52_bytes`
(`src/selection.rs:355-373`):

1. platform clipboard tool first (macOS: pbcopy) **unless** the environment
   prefers OSC 52 (SSH sessions / WSL — `should_prefer_osc52`, 337-353);
2. fallback: **OSC 52**, BEL-terminated: `\x1b]52;c;<base64>\x07`
   (test at selection.rs:425-427).

So on a local macOS session herdr itself prefers pbcopy and keeps OSC 52 as
the fallback. venule mirrors that order (see §3).

## 2. ReadSource semantics (how venule fetches scrollback)

`src/api/schema/common.rs:79-84` — `enum ReadSource { Visible, Recent,
RecentUnwrapped, Detection }` (serde snake_case on the wire). Server handling
(`src/app/api_helpers.rs:112-137`, `read_terminal_snapshot`):

- `visible` — the pane's current screen text, `lines.min(1000)`, default 80.
- **`recent`** — `recent_text_snapshot(lines)`: the trailing `lines`
  (min 1000, default 80) of **scrollback + visible screen**, trailing blank
  rows trimmed (`ghostty_recent_read_range` spans history through the
  viewport, `src/pane/terminal.rs:3039-3069`; trailing-blank trim at
  3005). This is the scrollback read: `source:"recent"`, `lines:N` with
  `N <= 1000`.
- `recent_unwrapped` — same range, soft-wrapped lines joined (one row per
  logical line).
- `detection` — detection-oriented text.

The response carries `text` and a `truncated` flag. venule's copy mode uses
`recent` with `lines:1000` (the server cap) — one fetch per copy-mode entry.

## 3. venule P6b design

### Dispatch

- `client/keymaps.blood`: new `VenuleAction::CopyMode`; `action_for_field`
  maps field `copy_mode` → `.CopyMode` (was `.Recognized`). The two keymap
  tests that asserted `copy_mode` → Recognized are updated. The binding
  itself already exists in `client/config.blood` defaults (`copy_mode =
  "prefix+["`, line 628) and in user configs — no table changes needed.
- `client/main.blood`: in the key loop, an active copy mode consumes EVERY
  key before the picker/rename/prefix/legacy/passthrough branches (herdr
  parity: `route_copy_mode_key` sees all keys). `prefix+[` (or any configured
  copy_mode binding) enters copy mode on the SELECTED pane.

### Copy-mode state (client-side coordinate space)

On entry: `pane_read_recent(pane_id, 1000)` → split into `copy_lines`;
`copy_top` = first visible row; `copy_cursor` = last row (the live bottom);
`copy_col` = 0; selection off. The buffer is a **snapshot** taken at entry —
the live pane keeps producing output, and re-entering copy mode refreshes the
snapshot. Documented divergence: herdr live-updates via `content_revision`;
venule's per-request NDJSON model has no cheap revision channel, and the
snapshot is sufficient for the scroll-back-and-copy workflow.

Movement/clamping mirrors herdr's formulas: rows clamp to `[0, len-1]`;
page step = herdr's `copy_mode_page_lines` over venule's content height
(`rows - 2`): full page = `max(1, h-2)`, half = `h/2`; `g`/`G` jump to the
buffer ends; the viewport follows the cursor (`reveal`, herdr
copy_mode.rs:609-641) — on entry `copy_top` starts at the bottom so the live
view is what the user sees first.

### Keys implemented (P6b scope)

| key | action |
| --- | --- |
| up/down/left/right, h/j/k/l | move cursor (extends selection) |
| pageup/pagedown, ctrl+b/ctrl+f | full page |
| ctrl+u/ctrl+d | half page |
| g / G | top / bottom of buffer |
| home/0, end/$, ^ | column 0 / line end / first non-blank |
| v, space | begin characterwise visual selection |
| V | begin linewise visual selection |
| esc | clear selection, else exit copy mode |
| q | exit without copying |
| y, enter | copy selection to the clipboard, then exit |

Deferred (documented): `/ ? n N` search (herdr searches server-side over the
full history; venule would need a client-side search over the 1000-line
snapshot — not in P6b), word/paragraph motion (`w b e W B E { }` — herdr
delegates these to the server via pane.copy_motion), block selection (herdr
has none), mouse.

### Selection + copy semantics

- Selection is the ordered anchor→cursor range (herdr's model). Linewise
  (`V`): whole rows anchor..cursor. Characterwise (`v`/space): from
  (anchor row, col) to (cursor row, col), inclusive.
- Copy text: each selected row followed by `\n` (trailing newline included —
  tmux/herdr convention; herdr's extraction lives in the ghostty core and its
  exact byte shape is server-side, so venule defines and documents its own).
- Clipboard: `client/clipboard.blood` (new module):
  - `pbcopy(text) -> bool` via `std.sys.Process` (`spawn_stdin` on
    `command("pbcopy")`, `write_all`, `close` → exit Code 0).
  - `base64_encode` + `osc52_sequence(text)` → `\x1b]52;c;<b64>\x07`.
  - main: pbcopy first (herdr's local-macOS order); on failure write the OSC
    52 sequence to the host terminal (herdr's fallback mechanism) and say so
    in the note.
- Note after copy: `yanked N lines` (linewise) / `copied N chars`
  (characterwise), or the OSC-52 variant; `ERR clipboard` on total failure.
  Then exit copy mode (herdr: y/Enter exits with the copy).

### Rendering

`client/render.blood`: new `copy_frame(...)` — same rows×cols bordered grid
invariant as `frame()`; top border `venule · COPY · <pane_id>`; content rows
from `copy_lines[copy_top..]`; the cursor cell drawn in reverse video
(`\x1b[7m…\x1b[27m`); the selected range likewise reverse-videoed (escape
sequences are invisible, so the visible width stays `cols`; the frame tests
strip escapes before counting codepoints). Bottom status: `[COPY] r/total ·
sel · q:exit v:vis V:line y:copy`. The live grid/sidebar is untouched; copy
mode is a separate view like the picker.

### Preservation

No server-side mutation: copy mode only reads (`pane.read`, and
`pane.list` already used at entry). The only side effect is the macOS
clipboard write on `y`/Enter — the same side effect herdr's copy has. Scratch
proof uses a `focus:false` tab; the server focus (w9:p1Q) is never touched;
the server is never restarted.

## 4. Proof plan (STEP 3)

1. Inventory before: `herdr pane list` / `herdr tab list` (8 panes, focus
   w9:p1Q).
2. Scratch: `herdr tab create --no-focus --label venule-p6b-copy` → scratch
   pane id.
3. PTY harness run against `client/client <scratch-pane>` with staged keys:
   `seq 1 300 | sed s/^/VLINE-/` + enter (generate scrollback), `ctrl+b` `[`
   (enter copy mode), `G` then `k` (cursor on VLINE-300), `v` `k` `k`
   (select VLINE-298..300), `y` (copy + exit). Raw capture + log.
4. `render_capture` replays the raw bytes into frames: scrollback view,
   selection highlight, post-copy live view with the yanked note.
5. `pbpaste` must equal `VLINE-298\nVLINE-299\nVLINE-300\n`.
6. Inventory after: identical pane/tab sets, focus preserved, scratch closed.