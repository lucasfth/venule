# P6c KEY DISPATCH parity — proof under the Blood PTY harness

Mission: venule P6c — KEY DISPATCH parity. Design + grounding:
`DESIGN-p6c-dispatch.md` (repo root). Live server herdr 0.9.5, protocol 22,
NEVER restarted (herdr-core up 47 days, `ps` elapsed 47-23:39 at proof time).
Client: `client/client` built from main + P6c changes (blood 0.0.25).

## Result — bare q/n/p/s (and every unbound key) reach the pane; herdr's dispatch order is proven

One harness run, exit 0, against scripted scratch only. The core parity claim:

1. **`echo qsnap queen print` typed through venule reaches the pane intact.**
   frame-07 shows the zsh command line `echo qsnap queen print` AND its output
   `qsnap queen print` — the characters `q`, `s`, `n` and `p` all passed
   through to the pane. Under the old dispatch the run would have died at the
   `q` in "qsnap" (legacy alias: quit).
2. **Bare n/p/s/q no longer act as aliases.** frames 11-12 show `npsq` sitting
   on the zsh prompt — typed as text, not interpreted. The selection stayed
   `[9/9]` across all of them (the old `n`/`p` aliases would have cycled it to
   `[1/9]`), and the old `s` would have flipped to the sidebar, the old `q`
   would have quit.
3. **Prefix commands still work** — same run:
   - frame-13: `prefix+b` (8.4s) toggled the agent sidebar view
     (`venule · agents` title bar).
   - frame-15: `prefix+b` (10.4s) toggled back to the grid.
   - frame-17: `prefix+[` (12.4s) entered COPY mode over the scrollback
     (echo line, output and `npsq` prompt visible, cursor gutter `│▸`,
     status `[COPY] r3/3 · q:exit esc:back v:vis V:line y:copy`);
     bare `q` (14.0s) exited copy mode (frame-18) — the copy router's `q`,
     untouched by P6c.
   - frame-20: `prefix+x` (16.4s) → `no venule action: close_pane`
     (recognized-but-unimplemented field reporting, unchanged).
   - frame-22: `prefix+q` (18.4s) → `prefix+q: unbound` — Lucas's live config
     binds `detach = "prefix+d"`, so prefix+q is unbound; the unbound path
     drops the key (herdr parity) and reports in the status line.
   - **The run exited 0 via `prefix+d` (20.4s)** — the config-driven detach,
     herdr's grounded client-exit path (actions.rs:10 → ClientMessage::Detach
     → clean exit; DESIGN-p6c-dispatch.md §1.3).
4. **Status chrome is P6c-correct**: the bottom hint is now
   `ctrl+b:commands · [9/9] w9:p73 · 80x24` (the stale `q:quit n/p` hint is
   gone from render.blood/sidebar.blood).

### Harness run

```
harness/pty_harness --rows 24 --cols 80 --timeout 24 \
  --log   evidence/dispatch/dispatch-session.log \
  --raw   evidence/dispatch/dispatch-session.raw \
  --at 0.3:resize:80x24 --at 0.6:sigwinch \
  --at 2.0:key:$'echo qsnap queen print' \   # q/s/n/p must ALL reach the pane
  --at 3.4:key:$'\r'       \   # enter -> zsh executes; output "qsnap queen print"
  --at 5.0:key:n --at 5.4:key:p --at 5.8:key:s --at 6.2:key:q \
                                          \   # bare aliases must NOT act
  --at 8.0:key:$'\x02' --at 8.4:key:b     \   # prefix+b -> sidebar
  --at 10.0:key:$'\x02' --at 10.4:key:b   \   # prefix+b -> grid
  --at 12.0:key:$'\x02' --at 12.4:key:$'[' \   # prefix+[ -> copy mode
  --at 14.0:key:q                         \   # q -> exit copy mode
  --at 16.0:key:$'\x02' --at 16.4:key:x   \   # prefix+x -> no venule action
  --at 18.0:key:$'\x02' --at 18.4:key:q   \   # prefix+q -> unbound (config)
  --at 20.0:key:$'\x02' --at 20.4:key:d   \   # prefix+d -> detach, exit 0
  -- client/client w9:p73
```

Exit 0 (`child exited code=0`, `harness done exit=0` in the log). 23 distinct
frames replayed by `harness/render_capture --rows 24 --cols 80` into
`frames/` (+ `manifest.txt`).

### Frame map (23 distinct frames, 80x24)

| frames | content |
|---|---|
| 01-03 | initial grid render of w9:p73, `[9/9]`, hint `ctrl+b:commands` |
| 04-10 | `echo qsnap queen print` typed (command line echo); from 07 the output `qsnap queen print` is on screen |
| 11-12 | bare `npsq` typed at the zsh prompt; selection stays `[9/9]` (12 carries the PREFIX indicator) |
| 13-14 | sidebar view via `prefix+b` (14 adds the PREFIX indicator) |
| 15-16 | grid restored via `prefix+b` (16 adds the PREFIX indicator) |
| 17 | COPY mode via `prefix+[` — scrollback (echo line, output, `npsq`), cursor `│▸` at r3, `[COPY] r3/3` status |
| 18 | grid after bare `q` exited copy mode |
| 19-20 | PREFIX indicator; `prefix+x` → `no venule action: close_pane` |
| 21-22 | PREFIX indicator; `prefix+q` → `prefix+q: unbound` (live config binds detach to prefix+d) |
| 23 | PREFIX indicator; then `prefix+d` (20.4s) → detach → exit 0 |

### Scratch + preservation

- `herdr tab create --no-focus --label venule-p6c-dispatch` -> tab `w9:t3F`,
  pane `w9:p73` (server focus untouched at `w9:p1Q` throughout — venule's
  pass-through carries an explicit pane_id on every call, so the preservation
  rule holds structurally).
- An earlier identical run (tab `w9:t3C`, pane `w9:p60`) passed the same way
  but was closed and the run repeated against the final binary (the stale
  `q:quit n/p` status hint had just been corrected); both scratch tabs are
  closed and gone.
- Inventories: `pane-list-before.json` (8 panes, focus w9:p1Q),
  `pane-list-mid.json` (9 panes incl. scratch w9:p73, focus w9:p1Q),
  `pane-list-after.json` (8 panes, **identical pane_id sets**, focus w9:p1Q,
  scratch tabs w9:t3C/w9:t3F gone — `herdr tab list` confirms).
- Server never restarted: no restart command issued; herdr-core process
  elapsed 47 days at proof time.

## Not exercised by this run (documented gaps)

- **Double-prefix send** (prefix key pressed again exits prefix mode and
  forwards the literal prefix to the pane — herdr input.rs:694-698):
  implemented and unit-reasoned, but a literal `ctrl+b` into an idle zsh
  prompt (backward-char on an empty line) produces no visible frame change,
  so it is not frame-provable here. Path: `client/main.blood` prefix branch →
  `forward_label` (shared with the P6a pass-through, itself proven).
- **Copy-mode prefix nesting** (prefix key entered FROM copy mode, copy state
  retained — herdr input.rs:724-737): implemented; the harness run entered
  copy mode from the grid, not from within prefix mode.
- **Direct config bindings firing in terminal mode** (`find_direct_action`):
  covered by the new keymaps unit test (modified chords fire; unsafe bare
  printables dropped; navigate fields inert; prefix combo reserved). Lucas's
  live config has zero direct bindings, so nothing fires by default — exactly
  herdr's behavior.