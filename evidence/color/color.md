# P6f ANSI COLOR rendering — proof under the Blood PTY harness

Mission: venule P6f — render pane content in color, matching herdr's color
model. Design + grounding: `DESIGN-p6f-color.md` (repo root, committed
`36ba8a4`, incl. the live-server `format=ansi` probes under
`evidence/color/probe/`). Live server herdr 0.9.5, pid 25951 (up
26-22:30:41 → 26-22:34:36 across the work — `server-state.txt` /
`server-state-post.txt`; NEVER restarted during this work; the P6e-era pid
1672 predates a Dec 1 server restart, the 8-pane/2-tab baseline is
identical). Client: `client/client` built from main + P6f changes
(blood 0.0.25). Harness: `harness/pty_harness` + `harness/render_capture`
(the latter extended with `--colors=1`, see §4).

## Result — colors proven end to end, highlights compose over them

One canonical harness run (§3), exit 0, against scripted scratch only.

1. **Existing content renders colored from the first frame** — frames
   01-05: Lucas's real pi pane (w9:p1Q) renders its 24-bit catppuccin TUI
   content (`\x1b[0;38;2;137;220;235;49m` etc.) with NO seeding — the
   grid view path alone proves the parser/emitter on live content.
2. **Seeded color regions byte-verified** — the scratch pane ran a printf
   with 16-color/bold+underline/256-fg/256-bg/24-bit-bg regions; venule
   emitted each as a herdr-style self-contained SGR run, in BOTH the grid
   view (frames 10-13) and copy mode's scrollback view (frames 14-16):
   - `RED16`    → `\x1b[0;38;5;1;49m`    (indexed 256 fg — herdr
     normalizes basic ANSI to indexed form, probe-verified)
   - `STYLED`   → `\x1b[0;1;4;39;49m`    (bold + underline modifiers)
   - `C256FG`   → `\x1b[0;38;5;204;49m`  (indexed 256 fg)
   - `SEARCHME` → `\x1b[0;39;48;5;22m`   (indexed 256 bg)
   - `TRUE24BG` → `\x1b[0;39;48;2;0;0;128m` (24-bit bg, exact round-trip)
3. **venule's own highlights compose ON TOP of pane colors** (the P6f
   injection contract — parse at ingestion, overlay after):
   - linewise selection (V) over the colored row (frame 19): every cell
     carries REVERSED composed onto its pane style —
     `\x1b[0;7;38;5;1;49mRED16`, `\x1b[0;1;4;7;39;49mSTYLED` (bold +
     underline + reversed), `\x1b[0;7;38;5;204;49mC256FG`,
     `\x1b[0;7;39;48;2;0;0;128mTRUE24BG` (24-bit bg PRESERVED under the
     overlay); the status carries `r3-3 1L sel` (P6b semantics intact).
   - Search over colored content (frames 17-18): the non-current match
     renders `\x1b[0;39;43mSEARCHME` (yellow bg composed over the pane's
     bg-22 cell); after `n` the CURRENT match renders
     `\x1b[0;1;39;43mSEARCHME` — bold+yellow REPLACING the pane bg, one
     self-contained run (pane SGR can never clobber the highlight layer).
   - Legacy P6b/P6d byte shapes survive on default-pane cells: the
     selection over the plain spaces between words is still
     `\x1b[7m \x1b[27m` (322 open/close pairs in the raw capture; the
     cursor-row cell likewise). Uncolored frames stay byte-identical —
     the strip test (§5) proves it over the whole capture.
4. **Preservation** (§6): 8 panes / 2 tabs / focus w9:p1Q identical
   before and after; scratch tab w9:t5H created mid-run and gone after;
   zero leaks; server never restarted; no focus restore needed (client-side
   tab navigation never moved server focus — unlike P6e's focus:true ops).

## 1. What `format=ansi` returns + herdr's color model (grounding summary)

Full grounding: `DESIGN-p6f-color.md` §1-§2 (committed). Key facts:

- `pane.read` with `"format":"ansi"` returns ANSI-encoded SCREEN content:
  libghostty-vt's formatter re-serializes the cell grid — every style run
  self-contained starting with `\x1b[0m`, colors as `\x1b[38;5;N m` /
  `\x1b[38;2;R;G;B m`, `\r\n` row separators, trailing whitespace trimmed.
  `strip_ansi` is NOT consulted on this path (format decides; herdr-src
  `src/app/api_helpers.rs:109-141`). Live probes: `evidence/color/probe/`.
- herdr's color model (`src/protocol/render_ansi.rs`, `wire.rs`): cells
  carry packed `fg`/`bg` (top byte 0x00 named-16 / 0x01 indexed-256 /
  0x02 RGB) and a ratatui-bit `modifier`; `build_sgr(fg,bg,modifier)` emits
  ONE joined `\x1b[0;<mods>;<fg>;<bg>m` per run; highlights (selection /
  search) are drawn ON TOP via `buffer.set_style` — they REPLACE the cell
  style within the rect (composition order: non-current search →
  selection → current search).
- venule has no VT emulator and needs none: `format=ansi` output is parsed
  at ingestion (`client/ansi.blood`), and venule's highlights are applied
  as an overlay layer AFTER parsing, so pane SGR can never clobber them.

## 2. Implementation (committed with this proof)

- **`client/ansi.blood`** (new, ~800 lines): the style model + parser +
  emitter. `CellStyle {fg,bg,modifier}` (herdr packing, u64-widened);
  ECMA-48-faithful `sgr_tokenize` (`;` vs `:`); `apply_sgr` covering
  0,1,2,3,4(+`:N` styles),5,6,7,8,9,21-29,30-37,39,40-47,49,90-97,
  100-107,38/48 with `5;N` and `2;R;G;B` (58/59 parsed-and-dropped —
  herdr's wire has no underline-color field either); `parse_line` /
  `parse_snapshot` (CSI/OSC/ESC-pair scanning, one style per visible
  codepoint); `sgr_for` = herdr `build_sgr` byte-for-byte;
  `legacy_highlight_open/close` = the exact P6b/P6d shapes;
  `emit_styled_row` = the dual-mode row emitter (legacy pair for
  default-pane highlighted cells, herdr composed runs for pane-colored
  cells, plain otherwise, reset discipline at run transitions and row
  tails); `fit_width` (style-aware rows x cols invariant). 11 unit tests.
- **`client/api.blood`**: `pane_read_ansi` / `pane_read_recent_ansi`
  (`format:"ansi"`, `strip_ansi:false`); the text readers stay (now
  `priv` — test-only; lint-clean) for the lifecycle test + future
  text-only paths. Live-socket test for both new readers.
- **`client/render.blood`**: `frame()` parses each screen row and emits via
  `emit_styled_row` (plain screens byte-identical to the P6e `cell()`
  path — regression test included); `CopyFrameInput` gains `styles`
  (empty = legacy monochrome); `copy_frame()` emits through
  `emit_styled_row` with the P6b/P6d highlight codes as the overlay
  layer. Search/selection/clipboard/cursor math unchanged (plain
  codepoint-indexed text).
- **`client/main.blood`**: grid view reads `pane_read_ansi`; copy mode
  reads `pane_read_recent_ansi` → `parse_snapshot` into `copy_lines` +
  `copy_styles`.
- **`harness/vt.blood` + `harness/render_capture.blood`**: additive
  `--colors=1` mode — `replay_styled` (parallel per-cell VStyle grid,
  same SGR vocabulary) + `grid_to_color`/`trim_grid_s`. The default
  monochrome contract is untouched: re-running render_capture over
  `evidence/pane-layout/pane-layout-session.raw` reproduces the P6e
  frames BYTE-IDENTICALLY (diff-clean). 4 new unit tests.

## 3. Harness run (canonical)

```
harness/pty_harness --rows 24 --cols 80 --timeout 30 \
  --log   evidence/color/color-session.log \
  --raw   evidence/color/color-session.raw \
  --at 0.3:resize:80x24 --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.4:key:c \
  --at 3.4:key:$'\x02' --at 3.8:key:9 \
  --at "5.4:key:${CMD}"$'\r' \        # CMD = the seeded printf below
  --at 10.0:key:$'\x02' --at 10.4:key:'[' \
  --at 12.0:key:/ --at 12.3:key:SEARCHME --at 13.3:key:$'\r' \
  --at 15.5:key:n \
  --at 16.5:key:V \
  --at 18.5:key:$'\x1b' \
  --at 19.5:key:q \
  --at 21.0:key:$'\x02' --at 21.4:key:X \
  --at 23.0:key:$'\x02' --at 23.4:key:d \
  -- sh -c '(mid-run herdr captures at 8.2s/14.5s) & exec client/client --config evidence/pane-layout/proof-config.toml w9:p1Q'
```

CMD (typed into the scratch zsh, executed with `\r`):

```
printf '\033[0m\033[38;5;1mRED16\033[0m \033[0m\033[1;4mSTYLED\033[0m \033[0m\033[38;5;204mC256FG\033[0m \033[0m\033[48;5;22mSEARCHME\033[0m \033[0m\033[48;2;0;0;128mTRUE24BG\033[0m\n'
```

Timeline: prefix+c creates scratch tab w9:t5H (unfocused) → prefix+9
selects its pane w9:p95 → seeded printf renders → prefix+[ copy mode →
`/SEARCHME<enter>` commits (2 matches, §3.1) → `n` advances to match 2
(cursor jumps to the colored row, current-match highlight) → `V` linewise
selection over the colored row → esc clears selection+search → q exits →
prefix+shift+X closes w9:t5H → prefix+d detaches. Exit 0
(`child exited code=0`, `harness done exit=0`).

### 3.1 Search buffer note (why the total is 2 and match 1 is invisible)

The recent-read snapshot stores LOGICAL rows: row 1 is the prompt + the
full echoed command line (~187 chars incl. the literal `SEARCHME` inside
`\033[48;5;22mSEARCHME\033[0m`), which the 80-column frame TRUNCATES at
~76 chars — so match 1 exists in the searched buffer but is not visible in
any frame (commit correctly parked the cursor on r1, `SEARCHME 1/2`; the
visible row-3 SEARCHME carried the NON-current highlight). `n` moved to
match 2 (the visible output row) — `r3/4 · SEARCHME 2/2` with the
current-match highlight. The exact total (2) proves the whole-buffer scan
(P6d semantics); the hidden-match behavior is venule's pre-existing
truncation divergence, unchanged by P6f.

## 4. Frame map (24 distinct frames, 80x24 — `frames/` mono, `frames-color/` colored)

| frames | content |
|---|---|
| 01-05 | grid view of w9:p1Q (Lucas's pi pane) — EXISTING 24-bit content colored from frame 01 |
| 06-08 | scratch pane w9:p95 selected (`selected [9/9] w9:p95`), prompt chrome |
| 09 | transition — the seeded command being typed/echoed |
| 10-13 | GRID VIEW of the colored printf output (frame 11 = the five-region verification row) |
| 14-16 | COPY MODE with colored scrollback (14 = clean, 15 = `/_` prompt, 16 = `/SEARCHME_` prompt) |
| 17 | search committed `SEARCHME 1/2`, cursor r1, non-current highlight on the visible row (§3.1) |
| 18 | after `n`: `SEARCHME 2/2`, cursor r3, CURRENT match `\x1b[0;1;39;43m` over the pane bg-22 cell |
| 19 | after `V`: linewise selection composed over every cell of the colored row + `r3-3 1L sel` status |
| 20 | after esc: search+selection cleared (`[COPY] r3/4 · q:exit esc:back …`) |
| 21-22 | after q: grid view, colored output intact |
| 23 | `closed w9:t5H` → `[8/8] w9:p47` (teardown) |
| 24 | detach (`\x1b[?25h\x1b[?1049l\x1b[0m`, exit 0) |

Colored frames regenerate deterministically:
`harness/render_capture --raw evidence/color/color-session.raw --rows 24 --cols 80 --colors=1 --out evidence/color/frames-color`
(re-run after the proof: diff-clean).

## 5. Verification (`verify-colors` → `verify-output.txt`, 36/36 PASS)

`evidence/color/verify-colors` (the Blood port of the former
`verify-colors.py`; `--evidence DIR` defaults to the binary's own
directory) checks, all passing:

- preservation inventories (before/mid/after pane+tab sets, focus);
- server pid 25951 bracketed (never restarted);
- raw capture: herdr-style run count, legacy shapes present, all five
  color regions `(run + word)` adjacent in the byte stream, composed
  selection runs over red/bold+underline/24-bit-bg cells, current match
  REPLACING the pane bg, non-current match over the colored cell, legacy
  `\x1b[7m \x1b[27m` on the default-pane spaces;
- frames: mono/color key sets identical; **SGR-stripped color frames ==
  monochrome frames byte-for-byte** (the escapes are invisible to the
  rows x cols codepoint invariant over the whole capture); the five
  per-word preceding runs in the grid-view AND copy-view output rows;
  the search/selection frame assertions (§2.3 above).

## 6. Preservation

- **Inventories** (`pane-list-{before,mid,mid2,after}.json`,
  `tab-list-{before,mid,after}.json`): BEFORE 8 panes / 2 tabs
  (w6:t1 ×4 + w9:t1 ×4), focus w9:p1Q; MID 9 panes / 3 tabs — scratch tab
  w9:t5H carries exactly one pane (w9:p95), w9:t1/w6:t1 untouched;
  AFTER 8 panes / 2 tabs, **identical pane_id sets**, scratch gone, zero
  leaks.
- **Focus**: w9:p1Q server-side throughout (mid captures bracket it) —
  client-side tab navigation (prefix+9) never moved server focus, so no
  restore call was needed (contrast P6e, whose focus:true layout ops did).
- **Server never restarted**: pid 25951, started Tue Dec 1 12:58:11 2026,
  elapsed 26-22:30:41 → 26-22:34:36 across the work.
- The live config path was untouched; the run used
  `evidence/pane-layout/proof-config.toml` (P6e's proof config — Lucas's
  live config minus the reload_config override; bindings verbatim).

## 7. Run-1 anomaly (documented, superseded by the canonical run)

The first harness run committed the search with `\n` instead of `\r`:
venule's `base_label` maps byte 13 → "enter" but byte 10 → "ctrl+j"
(the ctrl+letter formula), so the copy-mode router never saw "enter" and
the prompt stayed open until esc (raw: no committed highlight; zsh
execution of the printf via `\n` DID work — zle accepts it — so run 1's
colors/copy-mode evidence was valid; only the search commit was missed).
No server-side residue (the run's teardown closed its scratch tab
w9:t5G). The canonical run (this document) uses `\r` for both the zsh
execution and the search commit, per the P6d proof pattern.

## 8. Tests / lint / build

- `client`: `blood check` ok; `blood test` 67/67 (35 baseline + 11 ansi +
  render P6f tests + api live-ansi test; one live-socket test is timing-
  flaky and passes on rerun); `blood lint` exit 0 (4 pre-existing advice
  items, unchanged; the two new `unwired_export` warnings on the
  now-test-only text readers were resolved by making them `priv`).
- `harness`: `blood check` ok; `blood test` 20/20 (16 baseline + 4 new
  style-replay tests); `blood lint` 0 findings.
- Builds: `client.main -> client/client`, `harness.render_capture`,
  `harness.pty_harness` all ok.
- Default render_capture contract: byte-identical replay of the P6e
  evidence frames (§2).

## 9. Deferred gaps (DESIGN-p6f-color.md §5, unchanged)

Underline COLOR (58/59 parsed, dropped — herdr's wire has no field);
basic-SGR approximation of herdr's palette highlights; codepoint (not
display) width model; no VT emulation (herdr emulates, venule trusts);
24-bit RGB round-trips exactly, 38;5;N palette rendering depends on the
HOST terminal's palette (same as herdr).