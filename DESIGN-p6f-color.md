# DESIGN — P6f: ANSI COLOR rendering

Status: designed on top of main @ 9767e90 (P6e). Grounding read from the
pinned herdr source `.refs/herdr-src` (rev 2ecf19a9, v0.9.5) — read-only.
Live server: herdr 0.9.5, pid 1672, never restarted. Tag v2026.0.0-beta and
the GitHub Release were cut by the parent — P6f adds NO tag/release.

Mission: venule renders pane content monochrome (pane.read strip_ansi=true /
format=text); herdr renders colored output. Close the most visible fidelity
gap: fetch pane content with format=Ansi and render SGR colors through
venule's grid builder to the host terminal.

## 1. What format=Ansi actually returns (grounding)

### 1.1 Server side (herdr-src)

- `ReadFormat::{Text, Ansi}` — src/api/schema/common.rs:96-102 (snake_case
  serde: "text" / "ansi"). `PaneReadParams { pane_id, source, lines, format,
  strip_ansi }` — src/api/schema/panes.rs:347-357.
- `handle_pane_read` (src/app/api/panes.rs:1512-1551) dispatches through
  `read_terminal_snapshot` (src/app/api_helpers.rs:109-141):
  `(Ansi, Visible)` → `terminal.visible_ansi()`; `(Ansi, Recent)` →
  `recent_ansi_snapshot(lines)`; `(Ansi, RecentUnwrapped)` →
  `recent_unwrapped_ansi_snapshot`. NOTE: `strip_ansi` is NOT consulted on
  this path — the format field alone decides. (The herdr CLI sets
  strip_ansi=false alongside format=ansi, src/cli/pane.rs:504-534; venule
  mirrors that pairing for schema honesty.)
- `visible_ansi()` (src/pane/terminal.rs:2169, 2832-2843) →
  `core.terminal.read_ansi_viewport((0,0),(cols-1,rows-1), false)` →
  crates/ghostty-vt/src/lib.rs:1577-1590 → `read_formatted_selection(...,
  FormatterFormat::Vt, unwrap=false, trim=true)`.

So format=ansi is **ANSI-encoded SCREEN content, not the raw PTY stream**:
libghostty-vt's ScreenFormatter/PageFormatter (vendored
vendor/libghostty-vt/src/terminal/formatter.zig) re-serializes the cell grid.
Per-cell styles are emitted by `Style::formatterVt()`
(vendor/libghostty-vt/src/terminal/style.zig:341-430):

- EVERY style run is self-contained and starts with `\x1b[0m` ("Always reset
  the style. Styles are fully self-contained.").
- Flags follow as INDIVIDUAL sequences (not joined params): `\x1b[1m` bold,
  `\x1b[2m` faint, `\x1b[3m` italic, `\x1b[5m` blink, `\x1b[7m` inverse,
  `\x1b[8m` invisible, `\x1b[9m` strikethrough, `\x1b[53m` overline,
  underline `\x1b[4m` / `\x1b[4:2m` double / `\x1b[4:3m` curly / `\x1b[4:4m`
  dotted / `\x1b[4:5m` dashed.
- Colors: `\x1b[38;5;{idx}m` (palette reference) or `\x1b[38;2;{r};{g};{b}m`
  (RGB) for fg (38), bg (48), underline color (58). Palette colors stay
  indexed (herdr's read path sets no palette override, so appendColor emits
  the `;5;` form — formatter.zig formatStyleOpen passes `opts.palette`,
  which the FFI options leave null).
- Row separator in VT format is `\r\n` (formatter.zig:1242).
- `trim=true` trims trailing whitespace; basic ANSI colors (30-37/90-97)
  arrive NORMALIZED to indexed form: a live probe (§1.2) shows `\x1b[31m`
  rendered back as `\x1b[38;5;1m` and `\x1b[91m` as `\x1b[38;5;9m`.

### 1.2 Live probe (evidence/color/probe/)

`probe_ansi.py` (the Blood port is `evidence/color/probe/probe_ansi`) against the live server (scratch tab focus:false, closed,
verified gone; 8 panes / focus w9:p1Q preserved): printf with 16-color,
bold, dim, italic, underline, blink, inverse, 256-color fg/bg, 24-bit
fg/bg, bright fg. `format=ansi` returned (probe2-ansi-visible.txt, ESC
shown as <ESC>):

```
<ESC>[0m<ESC>[38;5;1mRED16<ESC>[0m <ESC>[0m<ESC>[38;5;2mGREEN16<ESC>[0m
<ESC>[0m<ESC>[1mBOLD<ESC>[0m ... <ESC>[0m<ESC>[38;5;204mC256FG<ESC>[0m
<ESC>[0m<ESC>[48;5;22mC256BG<ESC>[0m <ESC>[0m<ESC>[38;2;255;128;0mTRUE24FG<ESC>[0m
<ESC>[0m<ESC>[48;2;0;0;128mTRUE24BG<ESC>[0m <ESC>[0m<ESC>[38;5;9mBRIGHTRED<ESC>[0m
PLAINTAIL
```

Confirms §1.1 exactly: reset-first self-contained runs, individual flag
sequences, `38;5;`/`38;2;`/`48;5;`/`48;2;` color forms, `\r\n` rows
(Blood `.lines()` splits `\r\n` correctly — verified: trailing `\r` is
stripped, no phantom empty row). The `format` field echoes "ansi" in the
result. `format=text` on the same screen returns the same characters with
all SGR stripped (probe-text-visible.txt).

### 1.3 herdr's OWN color model (render_ansi.rs — the host-terminal side)

herdr's TUI blits pane surfaces to the host terminal with a diff-based
BlitEncoder (src/protocol/render_ansi.rs). The color model venule must
match:

- Cells carry `fg`/`bg` as packed u32 (src/protocol/wire.rs:1516-1540
  `color_to_u32`): top byte 0x00 = named 16 colors (0x00 reset/default,
  0x01 black … 0x08 gray, 0x09 darkgray … 0x10 white), 0x01 = indexed 256
  (`0x01_00_00_NN`), 0x02 = RGB (`0x02_RR_GG_BB`).
- `modifier` u16 = ratatui Modifier bits (render_ansi.rs:422-470):
  BOLD 1<<0 → "1", DIM 1<<1 → "2", ITALIC 1<<2 → "3", UNDERLINED 1<<3 →
  "4" (herdr extension bits 12-15 carry the underline STYLE: 2→"4:2",
  3→"4:3", 4→"4:4", 5→"4:5"; wire.rs:1577-1594), SLOW_BLINK 1<<4 → "5",
  RAPID_BLINK 1<<5 → "6", REVERSED 1<<6 → "7", HIDDEN 1<<7 → "8",
  CROSSED_OUT 1<<8 → "9".
- `build_sgr(fg, bg, modifier)` (render_ansi.rs:472-487) = ONE joined
  sequence: `\x1b[` + "0" + modifier parts + fg part + bg part + `m`.
  `color_to_sgr_fg` (343-379): named 0x00→"39", 0x01-0x08→"30"-"37",
  0x09-0x10→"90"-"97"; indexed→"38;5;N"; RGB→"38;2;R;G;B". `color_to_sgr_bg`
  (381-414): 49 / 40-47 / 100-107 / "48;5;N" / "48;2;R;G;B".
- Diffing: `cells_equal` compares symbol+fg+bg+modifier (+hyperlink);
  unchanged cells are skipped; `last_sgr` avoids re-emitting an identical
  SGR string.
- Highlight compositing (src/client/shell/composition.rs:356-410, 740-805;
  src/ui/panes.rs:806-830): selection and search highlights are drawn ON
  TOP of the pane surface via `buffer.set_style(...)` — they REPLACE the
  cell style within the highlighted rect (order: non-current search →
  selection → current search). venule's P6d already mirrors the priority
  (current > selection > non-current); P6f keeps that and adds pane colors
  as the BASE layer under venule's highlights.

### 1.4 venule's rendering model — where color is injected (the crux)

- `client/render.blood frame()` builds a bordered cell grid from PLAIN text
  rows: `cell(lines[i], content_w, " ")` pads/truncates by codepoint; rows
  joined `\r\n`. No style concept in the grid view.
- `copy_frame()` (P6b/P6d) ALREADY emits SGR: per-cell `styles: Vec<u64>`
  (0 none / 1 selection / 2 match / 3 current) rendered as style runs —
  `\x1b[7m…\x1b[27m`, `\x1b[43m…\x1b[49m`, `\x1b[1;43m…\x1b[22;49m`. The
  rows×cols invariant counts CODEPOINTS (escapes invisible; `strip_rev`
  test helper).
- `client/host.blood write()` → `host_term.c venule_term_write` → raw
  `write(2)` to stdout: SGR bytes pass through untouched; the real terminal
  interprets them. (The harness vt model is codepoint-only — it skips
  unknown CSI — so frames stay correct and the raw capture carries the SGR
  bytes for byte-verification. P6d proved this path.)
- venule has NO VT emulator (herdr vendors libghostty-vt). But it does not
  need one: format=ansi already delivers per-cell styled SCREEN content, so
  venule only needs an SGR RUN parser, not terminal state.

**Chosen mechanism: parse SGR in the grid builder; emit SGR when writing
cells.** Concretely:

1. `client/api.blood`: new `pane_read_ansi(pane_id, lines)` and
   `pane_read_recent_ansi(pane_id, lines)` — identical to the existing
   readers except `"format":"ansi","strip_ansi":false`. Existing text
   readers stay (tests + any plain-text consumer).
2. New `client/ansi.blood` (namespace client.ansi): the SGR parser and
   herdr-model style emitter (§2).
3. `client/render.blood`: `frame()` and `copy_frame()` consume parsed
   (text, styles) pairs and emit herdr-style SGR runs per style change;
   venule's own highlight codes (0/1/2/3) compose ON TOP of pane styles and
   win inside their ranges (herdr set_style replacement semantics).
4. `client/main.blood`: grid view fetches via pane_read_ansi; copy-mode
   entry fetches via pane_read_recent_ansi and parses into plain `copy_lines`
   (search/selection/copy keep operating on codepoint-indexed PLAIN text —
   unchanged semantics) plus a parallel `copy_styles` grid for rendering.

Parsing happens at INGESTION, so every downstream consumer (search,
selection_text, selection_counts, clipboard, cursor clamping, width
invariant) keeps seeing plain codepoint-indexed text exactly as in P6e.
Pane SGR can never clobber venule highlights because highlights are applied
as a separate overlay layer at render time, after parsing.

## 2. client/ansi.blood — style model + parser

### 2.1 Style representation (herdr's packed model, widened to u64)

`pub struct CellStyle { pub fg: u64, pub bg: u64, pub modifier: u64 }`

- fg/bg packing EXACTLY herdr's u32 scheme (wire.rs color_to_u32), stored
  in u64 (Blood has no u32; values fit the low 32 bits):
  - `0x00000000` default/reset; `0x000000NN` named NN=1..16 (1 black …
    8 gray, 9 darkgray … 16 white);
  - `0x01000000|NN` indexed 256-color NN=0..255;
  - `0x02000000|RRGGBB` 24-bit RGB.
- modifier bits = herdr/ratatui bits: BOLD 1, DIM 2, ITALIC 4, UNDERLINED
  8, SLOW_BLINK 16, RAPID_BLINK 32, REVERSED 64, HIDDEN 128,
  CROSSED_OUT 256; underline STYLE in bits 12-15 (herdr extension,
  wire.rs:1577) so 4:2/4:3/4:4/4:5 round-trip.
- `default_style()` = all zeros. `is_default(s)` = all zeros.

### 2.2 SGR parsing (`parse_line`)

`pub fn parse_line(s: str) -> (str, Vec<CellStyle>)` — walks codepoints:

- `\x1b[` … `m` (CSI with final 'm'): parse the parameter list, apply to
  the CURRENT style, emit nothing. Parameters are `;`-separated numbers
  (also tolerate `:`-separated sub-params per ECMA-48 and the colon forms
  `4:2`..`4:5`, `38:5:N`, `38:2:R:G:B` — herdr/libghostty emit the `;`
  forms; the parser accepts both).
- Other `\x1b[`… final CSI sequences: skipped (no text, no style change).
  The formatter emits only SGR + text + `\r\n`, but the parser is
  defensive (the raw screen could carry other CSI in future herdr versions;
  OSC 8 hyperlinks are NOT emitted by the VT formatter — HTML only,
  formatter.zig:1455-1460 — but OSC is skipped defensively too).
- `\x1b]` … BEL/ST (OSC): skipped.
- Bare `\x1b` + one char (e.g. ESC 7): skipped as a pair.
- Printable codepoint: appended to the visible text with the current style.
- `\r`: ignored (rows are split on `\n` by the caller; `.lines()` already
  strips `\r` — verified §1.2).

SGR parameter semantics implemented (the common set, matching herdr's
render_ansi vocabulary + libghostty's SGR handler sgr.zig:300-330):

| params | effect |
|---|---|
| `0` | full reset (fg=bg=modifier=0) |
| `1` / `22` | bold on / bold+dim off |
| `2` | dim (faint) on |
| `3` / `23` | italic on / off |
| `4`, `4:0`..`4:5` / `24` | underline (style 0-5 in bits 12-15) / off |
| `5`, `6` / `25` | slow blink / rapid blink / blink off |
| `7` / `27` | inverse on / off |
| `8` / `28` | hidden on / off |
| `9` / `29` | strikethrough on / off |
| `21` | double underline (libghostty sgr.zig:312 maps 21 → underline
  double; venule: underline style 2) |
| `30`-`37`, `90`-`97` | fg named 1-8 / 9-16 (herdr packing) |
| `38;5;N`, `38:5:N` | fg indexed N |
| `38;2;R;G;B`, `38:2:R:G:B` | fg RGB |
| `39` | fg default |
| `40`-`47`, `100`-`107` | bg named 1-8 / 9-16 |
| `48;5;N` / `48;2;R;G;B` (+colon forms) | bg indexed / RGB |
| `49` | bg default |
| `58;5;N` / `58;2;R;G;B` | underline color — PARSED AND DROPPED
  (herdr's CellData has no underline-color field; wire.rs:697-709 —
  documented gap, §5) |
| `59` | underline color default (dropped, same reason) |
| unknown | ignored (defensive) |

Extended-color parameter consumption follows the standard: `38`/`48`/`58`
consume the next params according to the type byte (5 → one more; 2 → four
more), scanning past `;`/`:` separators.

### 2.3 SGR emission (herdr's build_sgr)

`pub fn sgr_for(style: CellStyle) -> str` — herdr's `build_sgr` VERBATIM
(render_ansi.rs:472-487): parts = ["0"] + modifier parts (in herdr's order:
1,2,3,4[:style],5,6,7,8,9) + `color_to_sgr_fg(fg)` + `color_to_sgr_bg(bg)`,
joined with ";" inside ONE `\x1b[…m`. Default fg/bg emit "39"/"49" (herdr
includes them unconditionally). `sgr_reset()` = `\x1b[0m` (herdr's
formatStyleClose, formatter.zig:2058).

Emission discipline in the grid builders (matches herdr's blit + the
formatter's self-contained-run model):

- A style RUN = a maximal stretch of cells with the same final composed
  style. Before a run whose style is not default: emit `sgr_for(style)`.
  After the last styled run of a row (or before a default-styled run
  following a styled one): emit `\x1b[0m` so borders/status/next row never
  inherit pane colors.
- venule highlight codes keep their EXISTING P6b/P6d byte shapes when the
  underlying pane style is default (byte-identical frames for uncolored
  content — existing tests stay green untouched): selection `\x1b[7m…`,
  match `\x1b[43m…`, current `\x1b[1;43m…` with the established closes.
  When the cell ALSO carries a pane style, the highlight is composed onto
  it (herdr set_style replacement semantics): the composed style is emitted
  as ONE herdr-style `sgr_for` sequence — highlight attributes win over
  the pane's for the attributes the highlight defines (selection: REVERSED
  bit added, pane fg/bg preserved so the highlight inverts the pane colors
  — visible on any background; match: bg replaced with the highlight bg,
  pane fg preserved; current: + BOLD). Pane SGR therefore can never
  clobber a venule highlight: the highlight layer is applied AFTER parsing,
  per cell, at render time.

### 2.4 Width invariant

All width math (cell(), padding, truncation, strip_rev/codepoint_count
tests) operates on the VISIBLE text returned by parse_line — escapes are
invisible exactly as in P6b/P6d. Rows stay exactly `cols` codepoints wide.

## 3. Integration points

- `render_once` (main.blood): grid view switches pane_read →
  pane_read_ansi; `frame()` parses each row via client.ansi.parse_line and
  renders styled runs. FrameInput keeps `screen: str` (now possibly ANSI);
  parsing inside frame() keeps existing plain-text tests byte-identical.
- CopyMode entry (main.blood): pane_read_recent → pane_read_recent_ansi;
  parse the snapshot ONCE into `copy_lines` (plain — search, selection,
  clipboard, cursor math unchanged) + `copy_styles: Vec<Vec<CellStyle>>`
  (parallel grid). CopyFrameInput gains a `styles` field (empty = legacy
  monochrome behavior; existing tests construct with empty styles and stay
  green).
- Search (P6d) runs over plain copy_lines — match columns are codepoint
  indices of the VISIBLE text, which is exactly the coordinate space the
  style grid uses. Search highlights therefore work over colored content
  with zero changes to client/search.blood.

## 4. Preservation rules (unchanged from P6b-P6e)

Lucas's 8 panes / focus w9:p1Q identical before/after; scratch is
focus:false, closed and verified gone; zero leaks; server never restarted.
The harness proof runs the scripted scratch only.

## 5. Documented divergences / deferred gaps

- Underline COLOR (SGR 58/59): parsed, dropped — herdr's wire CellData has
  no underline-color field either (wire.rs:697-709), so herdr's own TUI
  path loses it too; parity holds.
- herdr's palette (config/theme.rs surface1/accent etc.) is approximated by
  venule's basic-SGR highlights (P6d divergence, kept).
- Wide chars/emoji: codepoint-width model (P2/P3 divergence, kept) — a
  wide char's style applies to its codepoint; the formatter emits grapheme
  clusters, venule counts codepoints.
- No VT emulation: venule trusts the server's format=ansi serialization
  (herdr does the emulating). If the server ever emits non-SGR CSI in
  screen content, the parser skips it defensively.
- 24-bit fidelity: RGB colors round-trip exactly (0x02 packing +
  38;2;/48;2; emission); terminal palette rendering of 38;5;N depends on
  the HOST terminal's palette (same as herdr).
## 6. Implementation status (landed with the P6f proof)

Implemented per §2-§3 above: `client/ansi.blood` (style model, ECMA-48
SGR parser, herdr-verbatim `sgr_for`, dual-mode `emit_styled_row`),
`pane_read_ansi`/`pane_read_recent_ansi` in `client/api.blood`, styled
`frame()`/`copy_frame()` in `client/render.blood` (`CopyFrameInput.styles`
overlay layer; empty = byte-identical legacy path), and the
`format=ansi` reads wired in `client/main.blood`. The harness gained an
additive `--colors=1` replay (`harness/vt.blood replay_styled` +
`render_capture grid_to_color`); the default monochrome contract is
byte-identical (P6e frames re-verified diff-clean).

Proof: `evidence/color/color.md` — one canonical PTY-harness run, 36/36
verification checks (`evidence/color/verify-colors`, the Blood port of the former `verify-colors.py`): five color
regions byte-verified in raw AND frames (grid + copy views), selection
and search highlights composing over pane colors with the legacy P6b/P6d
shapes preserved on default cells, 8 panes / 2 tabs / focus w9:p1Q
identical before/after, scratch gone, server never restarted.
