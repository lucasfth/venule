# P6b COPY MODE parity — proof under the Blood PTY harness

Mission: venule P6b — COPY MODE parity (scrollback navigation + selection +
copy). Design and grounding: `DESIGN-p6b-copy-mode.md` (repo root). Live
server herdr 0.9.5, protocol 22, NEVER restarted. Client: `client/client`
built from main + P6b changes (blood 0.0.25).

## Result — the full scrollback → select → copy loop is proven

One harness run, exit 0, against scripted scratch only. The complete loop is
proven end to end:

1. **Scrollback view** — copy mode renders pane rows that had scrolled off
   the live screen (frame-07 shows VLINE-220..241; the live screen, frame-03,
   shows VLINE-278..299).
2. **Selection** — a 3-row linewise selection is recorded in the status line
   (`r242-244 3L sel`, frame-10) and the cursor row is gutter-marked (`│▸`).
3. **Copy** — `y` writes the selection to the system clipboard via pbcopy and
   returns to the live view with the note `yanked 3 lines` (frame-11).
4. **Clipboard content verified** — `pbpaste` equals the three selected rows.

### Harness run

```
harness/pty_harness --rows 40 --cols 100 --timeout 20 \
  --log   evidence/copy-mode/copy-mode-session.log \
  --raw   evidence/copy-mode/copy-mode-session.raw \
  --at 2.0:key:$'\x02'   \   # ctrl+b  -> prefix mode
  --at 2.3:key:$'\x5b'   \   # [       -> enter copy mode (herdr prefix+[)
  --at 3.5:key:G         \   # G       -> bottom of the scrollback buffer
  --at 4.0:key:$'\x1b[5~'\   # pageup ×3 -> up into the middle of the output
  --at 4.3:key:$'\x1b[5~'\
  --at 4.6:key:$'\x1b[5~'\
  --at 5.2:key:V         \   # V       -> linewise selection anchor
  --at 5.6:key:j         \   # j ×2    -> extend the selection down 2 rows
  --at 5.9:key:j         \
  --at 6.8:key:y         \   # y       -> copy to clipboard + exit copy mode
  --at 9.5:key:q         \   # q       -> quit venule
  -- client/client w9:p6M
```

Exit 0. (The run renders at 80x24, not the requested 100x40: on macOS the
harness window size is best-effort — TIOCSWINSZ on the master is ENOTTY until
the slave is opened, and with no `--at …:resize:` event the post-fork set never
fires. This is pre-existing: the P6a parity run rendered at 80x24 too. The
copy-mode proof is size-independent.)

### Scratch + seeding

`herdr tab create --no-focus --label venule-p6b-copy` -> tab `w9:t20`, pane
`w9:p6M` (server focus untouched at w9:p1Q throughout). The scrollback was
seeded over the NDJSON socket (`pane.send_text` + `pane.send_keys ["enter"]`,
the P6a delivery pattern) with `seq 1 300 | sed s/^/VLINE-/`, then
`pane.read` polled until `VLINE-300` was on screen.

Seeding went through the socket rather than by typing into venule because
venule's legacy direct aliases consume the bare characters `q`/`n`/`p`/`s`
before pass-through — `seq …sed…VLINE…` contains all four, so a typed command
would be mangled (the first attempt, `seq…` typed through venule, lost its
`s`/`q` characters and quit on `q`). Navigation-only keys (G/pageup/V/j/y/q)
are unaffected: inside copy mode every key is consumed by the copy router
before the alias branch.

### Frames (`frames/`, replayed from the raw capture)

`render_capture --raw … --out evidence/copy-mode/frames --prefix frame`
produced 11 distinct frames. The load-bearing ones:

- **frame-03 — the LIVE screen** (before copy mode): the bottom of the pane,
  `VLINE-278 … VLINE-299`, status `PREFIX ctrl+b`. This is what the pane shows
  without scrolling.
- **frame-07 — copy mode, scrolled back**: `VLINE-220 … VLINE-241`, cursor
  gutter `│▸` on VLINE-241, status `[COPY] r242/302`. Rows 220-241 are ABOVE
  the live screen (278-299) — this is genuine scrollback, fetched with
  `pane.read source=recent`.
- **frame-10 — selection active**: the last rows `VLINE-241/242/243`, cursor
  gutter on VLINE-243, status `[COPY] r244/302 · r242-244 3L sel` — a 3-row
  linewise selection.
- **frame-11 — after `y`**: back on the live view (`VLINE-295 … VLINE-299`)
  with the status note `yanked 3 lines`.

```
frame-07 (scrollback view)            frame-10 (selection)
┌─ venule · COPY · w9:p6M ─────────┐  ┌─ venule · COPY · w9:p6M ─────────┐
│ VLINE-220                        │  │ VLINE-221                        │
│  …                               │  │  …                               │
│ VLINE-240                        │  │ VLINE-241                        │
│▸VLINE-241                        │  │ VLINE-242                        │
└─ [COPY] r242/302 · q:exit … ─────┘  │▸VLINE-243                        │
                                      └─ [COPY] r244/302 · r242-244 3L sel┘
```

The harness `vt` model is codepoint-only (it skips SGR), so the reverse-video
highlight does not appear in the replayed frame TEXT. It is present in the raw
capture: `copy-mode-session.raw` contains 198 `\x1b[7m` / 198 `\x1b[27m`
pairs (the cursor/selection cells as venule actually emitted them). The
selection is therefore evidenced three ways: the status line (`3L sel`), the
raw escape sequences, and the clipboard content below.

### Clipboard verification

```
$ pbpaste
VLINE-241
VLINE-242
VLINE-243
```

Exactly the three selected rows, each followed by `\n` (the documented
trailing-newline convention, DESIGN §3). The copy mechanism is **pbcopy**
(`std.sys.Process` + `spawn_stdin`), herdr's local-macOS order: the platform
clipboard tool first, with BEL-terminated OSC 52 (`\x1b]52;c;<b64>\x07`,
herdr-src src/selection.rs:355-373) as the fallback when pbcopy fails. pbcopy
was chosen because it is directly verifiable under the harness (`pbpaste`),
matching herdr's own preference on a local macOS session.

Side effect (documented): the `pbcopy round trips through the macOS clipboard`
unit test, and this proof's `y`, both write the shared system clipboard — the
same side effect herdr's copy has. The server (panes/tabs/focus) is untouched.

## Preservation audit

Before/after inventories (`herdr pane list` / `herdr tab list`):

```
PANES 8            TABS 2
w6:p1 w6:t1         w6:t1 EcoRay   4
w6:pG w6:t1         w9:t1 Personal 4  FOCUSED
w6:pB w6:t1
w6:pE w6:t1         diff before/after: PANES IDENTICAL, TABS IDENTICAL
w9:p1Q w9:t1 FOCUSED
w9:p42 w9:t1
w9:p43 w9:t1
w9:p47 w9:t1
```

8 panes before/after, identical pane_id sets, focus preserved (w9:p1Q), 2
tabs, the scratch tab (`w9:t20`) closed and verified gone, zero leaks. The
server was never restarted. Copy mode itself is read-only over the server
(`pane.read`); the only mutation is the clipboard write on `y`.

## Test suite

`blood test` 35/35 (27 carried + 8 new: 3 clipboard — base64 vectors, OSC 52
format, live pbcopy→pbpaste round trip; 1 api — live pane_read_recent;
4 render — copy_frame grid/COPY chrome, scroll + linewise selection,
selection_text slicing, tiny-size degradation). `blood check` ok; `blood
lint` exit 0 (three advice items: the two pre-existing sidebar ones plus a
new `bool_param_flag` on `order_selection`, documented); `blood build` ok.
The two pre-existing live lifecycle tests were made scratch-aware (their
concurrent `before` snapshots could capture the other test's `venule-*`
scratch tab, which is then closed — a pre-existing race the third concurrent
live test widened); they now exclude `venule-*` scratch from the identity
preservation check. Harness untouched: `blood test` 16/16.