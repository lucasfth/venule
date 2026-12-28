# P6e PANE LAYOUT parity — proof under the Blood PTY harness

Mission: venule P6e — pane layout management parity (split/zoom/resize/
swap/move). Design + grounding: `DESIGN-p6e-pane-layout.md` (repo root).
Live server herdr 0.9.5, pid 1672 (up 48 days, NEVER restarted —
`server-state.txt` / `server-state-post.txt` bracket the work). Client:
`client/client` built from main + P6e changes (blood 0.0.25).

## herdr's bindings for each pane operation (grounding, DESIGN §1)

| operation | herdr DEFAULT | Lucas live config | API method + params |
| --- | --- | --- | --- |
| split vertical (side by side) | `prefix+v` | `prefix+\|` (override) | `pane.split {workspace_id, target_pane_id, direction:"right", focus:true}` |
| split horizontal (stacked) | `prefix+minus` | `prefix+-` (override) | `pane.split {... direction:"down", focus:true}` |
| zoom toggle | `prefix+z` | `prefix+z` | `pane.zoom {pane_id, mode:"toggle"}` |
| resize mode | `prefix+r` | DISABLED — `reload_config="prefix+r"` collides; herdr's own conflict rule (keybinds.rs:1099-1108) keeps the user binding and disables the default | `pane.resize {pane_id, direction, amount:None}` per h/j/k/l key inside the mode |
| swap pane | `prefix+shift+h/j/k/l` | same | `pane.swap {pane_id, direction}` |
| focus pane | `prefix+h/j/k/l` | same | `pane.focus_direction {pane_id, direction}` |
| close pane | `prefix+x` | same | `pane.close {pane_id}` |
| move pane | NO TUI BINDING (KeybindAction lacks MovePane; CLI-only `herdr pane move`) | — | `pane.move {pane_id, destination:{type:"new_tab",...}, focus:true}` via venule's `prefix+m` extension (bound iff the label is free) |

Exact param/result shapes: DESIGN-p6e §2 (herdr-src api/schema/panes.rs).
Resize-mode key semantics: input.rs:1042-1070 — esc/enter/the binding's
own right-hand label exit; h/j/k/l+arrows resize; everything else (the
prefix key included) drops; copy state is retained across the mode.

## Result — ALL operations proven end to end on the scratch tab

One canonical harness run (below), exit 0, against scripted scratch only.
Every operation drove herdr's API with herdr's TUI params; every layout
change refreshed the snapshot and re-rendered (the status notes are the
frame evidence).

1. **Scratch creation** — `prefix+c` → "created tab w9:t4D (unfocused)"
   (focus:false; frame-04). `prefix+9` → "selected [9/9] w9:p81"
   (frame-06).
2. **SPLIT** — `prefix+|` (Lucas's split_vertical override) →
   "split w9:p81 -> w9:p82 (2 in w9:t4D)" with the NEW pane rendered and
   selected [10/10] (frame-08). Mid-run inventory (`pane-list-mid.json`,
   `tab-list-mid.json`): 10 panes; the scratch tab w9:t4D carries exactly
   TWO panes (w9:p81, w9:p82); w9:t1/w6:t1 untouched (4+4).
3. **ZOOM** — `prefix+z` → "zoom w9:p82: ON (pane.layout)" (frame-12):
   the state is VERIFIED with a follow-up `pane.layout` call, not just the
   toggle result. `prefix+z` again → "OFF" (frame-14) — toggle restored.
   Mid-run zoomed-state capture (`pane-layout-mid.json`, run 2): the
   scratch tab w9:t4D reports `zoomed: true`, `focused_pane_id: w9:p82`
   server-side — the authoritative confirmation. (Run 1's equivalent
   `pane-layout-mid-run1.json` shows the same `zoomed: true` on its
   scratch pane w9:p70.)
4. **RESIZE** — `prefix+r` enters herdr's resize MODE: "resize 98x65 —
   h/j/k/l · esc" (frame-16, the pane.layout baseline rect). `l` →
   "resized w9:p82 right -> 88x65" (frame-17); `l` again →
   "resized w9:p82 right -> 78x65" (frame-18) — SIZE CHANGE CONFIRMED
   (amount omitted → server default 0.05, herdr parity; the rightmost pane
   shrinks as the nearest split's ratio grows — herdr's own
   nearest_resize_split/or_else semantics, reproduced exactly). `esc` →
   "resize mode exit" (frame-19).
5. **FOCUS-DIRECTION** — `prefix+h` → "focus left -> w9:p81" [9/10]
   (frame-21); `prefix+l` → "focus right -> w9:p82" [10/10] (frame-23).
   Both directions proven; the client selection follows the server's
   focused pane (herdr has no fallback cycle — a missing neighbor reports
   "no pane <dir> (focus unchanged)").
6. **SWAP** — `prefix+shift+H` (Lucas/default swap_pane_left) →
   "swapped w9:p82 <-> w9:p81" (frame-25) — the direction form
   (source/target None), herdr TUI params.
7. **MOVE** — `prefix+m` (venule extension; herdr has no TUI move binding)
   → "moved w9:p82 -> tab w9:t4E" (frame-27) — `pane.move` NewTab
   destination, focus:true (herdr CLI parity).
8. **TEARDOWN** — `prefix+shift+X` → "closed w9:t4E" [9/9] (frame-29);
   `prefix+9` → "selected [9/9] w9:p81" (frame-31); `prefix+shift+X` →
   "closed w9:t4D" [8/8] (frame-33). `prefix+d` → detach, exit 0.

### Proof config (documented divergence, DESIGN §1.1)

`proof-config.toml` = Lucas's live config MINUS `reload_config = "prefix+
r"`. Rationale: with the live config, herdr's own conflict rule disables
the default `resize_mode = "prefix+r"` binding (the user's reload_config
holds the chord) — resize mode is keyboard-unreachable in REAL herdr too.
The proof config drops only that override so herdr's default resize_mode
binding survives (reload falls back to its `prefix+shift+r` default).
Everything else — prefix, split overrides, detach, copy_mode, the omni
command — is Lucas's live config verbatim (21 entries; `blood run
client.config_dump` on it parses ok, 9 keybind overrides). The live config
path itself is proven by the P6c evidence (prefix+r → ReloadConfig) and by
the new keymaps unit tests (both collision directions).

### Harness run (canonical)

```
harness/pty_harness --rows 24 --cols 80 --timeout 44 \
  --log   evidence/pane-layout/pane-layout-session.log \
  --raw   evidence/pane-layout/pane-layout-session.raw \
  --at 0.3:resize:80x24 --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.4:key:c \
  --at 3.4:key:$'\x02' --at 3.8:key:9 \
  --at 5.4:key:$'\x02' --at 5.8:key:'|' \
  --at 10.0:key:$'\x02' --at 10.4:key:z \
  --at 13.8:key:$'\x02' --at 14.2:key:z \
  --at 15.8:key:$'\x02' --at 16.2:key:r \
  --at 17.8:key:l --at 19.3:key:l \
  --at 20.8:key:$'\x1b' \
  --at 22.4:key:$'\x02' --at 22.8:key:h \
  --at 24.4:key:$'\x02' --at 24.8:key:l \
  --at 26.4:key:$'\x02' --at 26.8:key:H \
  --at 28.4:key:$'\x02' --at 28.8:key:m \
  --at 30.4:key:$'\x02' --at 30.8:key:X \
  --at 32.4:key:$'\x02' --at 32.8:key:9 \
  --at 34.4:key:$'\x02' --at 34.8:key:X \
  --at 36.4:key:$'\x02' --at 36.8:key:d \
  -- sh -c '(mid-run herdr captures at 8.2s/12.2s) & exec client/client --config evidence/pane-layout/proof-config.toml w9:p1Q'
```

Exit 0 (`child exited code=0`, `harness done exit=0`). 36 distinct frames
replayed by `harness/render_capture --rows 24 --cols 80` into `frames/`
(+ manifest.txt). NOTE: the manifest's `size=` field picks up the FIRST
WxH token in the status line — frames 16-18 show 98x65/88x65/78x65 because
the resize note carries the pane rect; the host grid is 80x24 in all of
them (the status line ends "· 80x24").

### Frame map (36 distinct frames, 80x24)

| frames | content |
|---|---|
| 01-03 | initial grid render of w9:p1Q, `[5/8]`, config note (9 keybind overrides) |
| 04-05 | `prefix+c` → "created tab w9:t4D (unfocused)", `[5/9]` |
| 06-07 | `prefix+9` → "selected [9/9] w9:p81" (the scratch pane) |
| 08-15 | `prefix+\|` SPLIT → "split w9:p81 -> w9:p82 (2 in w9:t4D)", `[10/10]`, the new pane rendered; frames 12/14 the zoom ON/OFF notes |
| 16-18 | resize mode: baseline "resize 98x65 — h/j/k/l · esc", then "resized w9:p82 right -> 88x65", "-> 78x65" |
| 19-20 | `esc` → "resize mode exit" |
| 21-22 | `prefix+h` → "focus left -> w9:p81", `[9/10]` |
| 23-24 | `prefix+l` → "focus right -> w9:p82", `[10/10]` |
| 25-26 | `prefix+shift+H` → "swapped w9:p82 <-> w9:p81" |
| 27-28 | `prefix+m` → "moved w9:p82 -> tab w9:t4E" |
| 29-30 | `prefix+shift+X` → "closed w9:t4E", `[9/9]` |
| 31-32 | `prefix+9` → "selected [9/9] w9:p81" (the remaining scratch pane) |
| 33-35 | `prefix+shift+X` → "closed w9:t4D", `[8/8] w9:p47` |
| 36 | PREFIX indicator before `prefix+d` → detach, exit 0 |

## Preservation

- **Inventories** (`pane-list-before/mid/after.json`,
  `tab-list-before/mid/after.json`): BEFORE 8 panes / 2 tabs (4+4);
  MID 10 panes / 3 tabs — the scratch tab w9:t4D carries exactly 2 panes
  (w9:p81, w9:p82), w9:t1 and w6:t1 keep 4+4; AFTER 8 panes / 2 tabs,
  **identical pane_id sets**, both scratch tabs gone, zero leaks.
- **Focus**: the layout ops carry focus:true (herdr/CLI parity), so the
  proof restores server focus with a scripted `pane.focus {pane_id:
  w9:p1Q}` (`focus-restore.json`, result type pane_info, focused:true) —
  AFTER focus = w9:p1Q, the task baseline. (`pane-current-before.json`
  reads w9:p1Q via the shell's HERDR_PANE_ID caller context; the
  `focused_pane_id: w9:p47` in `pane-layout-before2.json` is the w9:t1
  TAB-layout focus left by run 1's teardown — a per-tab field, not the
  server focus. The live server is shared with Lucas's client.)
- **w9:t1 layout**: run 2 never touched it (all ops on the scratch tab).
  `pane-layout-after2.json` = the original 2x2 grid: root ratio 0.5,
  p1Q/p42/p43/p47 at 98x33/98x32/98x33/98x32.
- **Server never restarted**: pid 1672, started Tue Nov 10, elapsed
  48-00:18:22 → 48-00:19:26 across the work.

### Run-1 anomaly + restoration (documented, kept as `*-run1.*`)

The first harness run had a SCHEDULING bug: the digit `9` was fed WITHOUT
its prefix (the preceding `prefix+c` had consumed the prefix), so the
selection never moved to the scratch pane and the layout ops hit
w9:p1Q in Lucas's REAL tab w9:t1 instead: "split w9:p1Q -> w9:p70 (5 in
w9:t1)" (run-1 raw + `pane-layout-mid-run1.json`: w9:t1 with 5 panes,
zoomed p70 ON). Every operation still executed correctly (the run-1 log
shows split/zoom/resize/swap/focus/move/close notes). Teardown closed the
split pane (moved to scratch tab w9:t4C, then closed) and both scratch
tabs; w9:t1 returned to 4 panes. Two residual deltas from the misplaced
ops were restored by scripted API calls:

1. The two resize keys had grown the ROOT split of w9:t1 (ratio 0.5 →
   0.6, boundary x98 → x118) — `pane-layout-before2.json` captures the
   drifted state; restored via
   `layout.set_split_ratio {tab_id:"w9:t1", path:[], ratio:0.5}`
   (response: root ratio 0.5, rects back to 98/98/98/98 — the tree is
   column-major, path [] = the root split).
2. A stray `9` typed into w9:p1Q's line buffer by the same bug — cleared
   with `herdr pane send-keys w9:p1Q ctrl+u`.

After restoration, the canonical run 2 executed cleanly on the scratch
tab alone. Run-1 artifacts (`pane-layout-session-run1.log/.raw`,
`*-mid-run1.json`, `pane-layout-before2.json`) are kept as the anomaly +
restoration record.

## Deferred gaps (DESIGN §5, not implemented)

- Drag/mouse resize + drag-split (herdr mouse.rs ClientChromeDrag — no
  mouse capture in venule).
- `pane.move --tab <id>` / `--new-workspace` destinations (the prompt-free
  TUI move covers NewTab only).
- `layout.set_split_ratio` / `layout.export` / `layout.apply` as venule
  actions (herdr drives ratio via mouse drag; no keybinding) — the API
  wrapper pattern exists; only the binding/surface is missing.
- `pane.neighbor` / `pane.edges` (API-only in herdr; no default keybinding).
- herdr's navigate-mode direct h/j/k/l pane focus (venule has no navigate
  mode — P3b, unchanged).
- herdr's resize-mode exit via a DIRECT resize_mode binding
  (matches_direct_key) — no default or live config has one.