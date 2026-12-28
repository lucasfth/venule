# P6g command bindings — proof under the Blood PTY harness

Mission: venule P6g — make venule EXECUTE shell-type `[[keys.command]]`
bindings instead of substituting its built-in substring picker. Design +
grounding: `DESIGN-p6g-command-bindings.md` (repo root, incl. the live-server
probes under `evidence/command-bindings/` — `probe_api.py/.log`,
`probe_endpoint.py/.log`. (The probe/proof tooling is Blood now — the
`probe_api`, `probe_endpoint` and `proof` binaries in this directory;
the `.py` originals were deleted in the python-free cleanup.) Live server
herdr 0.9.5, **pid 1672** — verified
with `lsof -U` to own BOTH `herdr.sock` and `herdr-client.sock` (the plain
API and the client-shell endpoint); up 48-01:14:21 → 48-01:17:08 across the
work (`server-state.txt` / `server-state-post.txt`); NEVER restarted.
(pid 25951 is Lucas's herdr *client* session — PPID 1591, no `server` arg —
not the server; the P6f-era color.md label is corrected here.)
Client: `client/client` built from main + P6g changes (blood 0.0.25).
Harness: `harness/pty_harness` + `harness/render_capture` (`--colors=1`).

## Result — the binding EXECUTES end to end through herdr's own path

One canonical harness run (§3), exit 0, 87 distinct frames (§4).

1. **`prefix+g` executes via `command.invoke`** — frames 03-04: prefix mode
   → the "command invoked (prefix+g)" status note. The command text never
   runs inside venule: the endpoint manifest resolved
   `cmd_1672-1794303866381422000-1_0` for binding_label `prefix+g`, and the
   SERVER ran `"$HERDR_BIN_PATH" plugin pane open --plugin herdr-omni
   --entrypoint picker` (DESIGN §1.2/§3.4) — `$HERDR_BIN_PATH` expands
   server-side to the server's `current_exe` (DESIGN §1.6).
2. **The REAL omni popup renders** — frames 05-08 (cycle 1) + 45-49
   (cycle 2): `┌─ Herdr Omni ───…┐` carrying omni v0.17.2's own UI —
   catppuccin 24-bit RGB SGR runs (`\x1b[0;38;2;205;214;244;48;2;24;24;37m`
   etc.), the tab bar (`[All] (51) Workspaces … Agents … Tabs … Actions`),
   the search line, the action list. Decoded from the client-shell endpoint
   `PaneSurface` (bincode 2.0.1 width-classed wire) and rendered through
   venule's P6f `CellStyle` path — the wire `CellData` fg/bg/modifier packing
   is identical (DESIGN §1.4), so cells map field-for-field. Venule's frame
   chrome: `└─ keys go to omni · popup closes on select/cancel ─┘`.
3. **Keystrokes route to the popup** — frames 08 + 49: typing `p4` arrives
   as a `ClientShellPopupInput` TextCommit — omni's OWN filter shows `p4`
   and the list narrows to `[All] (0)` (from `(51)`); the built-in picker
   never opens ("type to filter" absent from the whole capture — no silent
   double-fire). Enter with 0 matches is ignored by omni (harmless; frames
   50+ stay grid).
4. **The popup closes and the baseline restores** — esc (a Key event)
   cancels: frames 09+/50+ return to the grid; a second `prefix+g` reopens
   the popup (frames 45-49) — close detection (surface `popup=None` →
   `popup_closed`) refreshes the pane snapshot (DESIGN §3.4).
5. **Clean exit** — after the popup closes the prefix key reaches venule
   again (the popup gate is inactive): frames 82-87 show the prefix state,
   then `\x1b[?25h\x1b[?1049l\x0m` restore + `child exited code=0` +
   `harness done exit=0`.

## The hello discovery (anomaly record)

The FIRST proof run connected to the endpoint and sent nothing: the server
pushes NOTHING (no welcome, no `shell.snapshot.v1`, no surface) until
`endpoint.hello.v1` arrives. The manifest stayed empty, `command_id_for`
returned None, and `prefix+g` fell back to the built-in picker — the log
section 1 shows exactly that degradation path working (358 "type to filter"
frames; the picker's enter selected w9:p42 — `selected w9:p42 (omni)`; the
run exited 0 through the picker path). Fix: `send_hello(fd, rows, cols)`
immediately after connect (DESIGN §3.1 updated; hermetic `hello_frame`
test). Sections 2-4 of the log (append-mode) are post-fix runs; section 2
(old timeline: enter@17.0 with 0 matches → popup stayed open → the popup
gate swallowed prefix+d → 30s timeout, one leaked herdr-omni) is the
timeline-fix anomaly record; sections 3-4 are the fixed-timeline runs.
The raw capture + frames belong to section 4 (the harness truncates the raw
per run).

## 3. Harness run (canonical)

```
harness/pty_harness --rows 24 --cols 80 --timeout 30 \
  --log   evidence/command-bindings/command-bindings-session.log \
  --raw   evidence/command-bindings/command-bindings-session.raw \
  --at 0.3:resize:80x24 --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.4:key:g \
  --at 6.5:key:p --at 6.8:key:4 \
  --at 8.5:key:$'\x1b' \
  --at 10.5:key:$'\x02' --at 10.9:key:g \
  --at 15.0:key:p --at 15.3:key:4 \
  --at 17.5:key:$'\r' \
  --at 19.5:key:$'\x1b' \
  --at 22.0:key:$'\x02' --at 22.4:key:d \
  -- sh -c 'exec client/client --config evidence/pane-layout/proof-config.toml w9:p1Q'
```

Exit 0 (`child exited code=0`, `harness done exit=0`) after 22.4s. The
config is the P6e-era proof config = Lucas's live config verbatim minus the
`reload_config` override; the `[[keys.command]]` prefix+g binding is the
live one verbatim. Timeline: cycle 1 = prefix+g → filter "p4" → esc cancel;
cycle 2 = prefix+g → filter "p4" → enter (0 matches, ignored) → esc cancel;
then prefix+d detaches. `proof.py` (now the Blood `proof` binary) wraps the
whole sequence (inventories → harness → focus restore → assertions) and
writes this directory's artifacts. Re-run: `./proof [--evidence DIR]
[--repo DIR]` (defaults: the binary's own directory and its grandparent).

## 4. Frame map (87 distinct frames, 80x24)

| frames | content |
|---|---|
| 01-02 | initial grid render of w9:p1Q, `[5/8]`, config note (9 keybind overrides) |
| 03 | `prefix+g` part 1: PREFIX indicator (ctrl+b at 2.0s) |
| 04 | "command invoked (prefix+g)" — the `command.invoke` status note |
| 05-08 | **OMNI POPUP cycle 1**: `┌─ Herdr Omni ─┐` + omni's RGB UI; `[All]` (51) → (38) live-list churn; frame 08 carries the `p4` filter + `[All] (0)` |
| 09-30 | grid — esc at 8.5s cancelled the popup |
| 31-39 | PREFIX indicator (ctrl+b at 10.5s — cycle 2) |
| 40-44 | "command invoked (prefix+g)" again (g at 10.9s) |
| 45-49 | **OMNI POPUP cycle 2**: (36) → (51) → (38); frame 49 carries `p4` + `[All] (0)` |
| 50-81 | grid — enter@17.5 (0 matches, ignored), esc@19.5 cancelled |
| 82-87 | PREFIX indicator (ctrl+b at 22.0s) → d at 22.4s → detach, exit 0 |

The visibly-omni frames: **05-08 and 45-49** (omni's own title bar, tab
bar, RGB colors, and the routed keystroke `p4` with the narrowed list).

## 5. Preservation

- 8 panes before/after, identical pane_id sets
  (`pane-list-before.json` / `pane-list-after.json`): w6:p1, w6:pB, w6:pE,
  w6:pG, w9:p1Q, w9:p42, w9:p43, w9:p47.
- Focus w9:p1Q before/after. The scripted restore step reported "focus
  already w9:p1Q — omni's selection did not move it" (enter with 0 matches
  selected nothing; the built-in-picker fallback in the pre-hello run moved
  only venule's local selection, never the server focus).
- Server pid 1672 (lsof: owns herdr.sock + herdr-client.sock), up
  48-01:14:21 → 48-01:17:08 — never restarted.
- Zero leaks: no herdr-omni process after the run (omni exits when the
  popup closes), no venule process, the harness reaped the child (exit 0).

## 6. Tests / lint / build

- `blood test` **74/74** client — including 6 `client.endpoint` tests (new
  module; one covers the `hello_frame` wire shape) and 1 `client.render`
  `popup_frame` test; the 2 P3b keymaps fixture assertions were UPDATED for
  the `.Command` action (they asserted `.Picker` from the command binding).
  One transient live-server flake (the tab_rename lifecycle test) failed a
  single full-suite run and passed on both the focused rerun and the next
  full run — recorded, not a code change.
- `blood check`: every source file ok.
- `blood lint`: exit 0, **zero warnings** (the 4 pre-existing advice items
  in render/search/sidebar only). The P6g code initially carried 3 lint
  warnings (silent catches in `connect_raw`/`process_message`/
  `popup_send_label`) — all fixed via the established error-keeping pattern
  (`catch { e => Option.Some(e) }` / `?? 0` precedents).
- `blood build`: ok.

## 7. Deferred gaps (DESIGN §4/§5)

- The popup's cursor and graphics fields are not rendered (omni's TUI paints
  its own cursor affordances).
- Venule renders the popup FULL-VIEW (the picker/copy overlay contract);
  herdr FLOATS it over the grid — documented divergence.
- While the popup is open the gate consumes EVERY key (herdr parity) —
  venule cannot be detached until the popup closes (esc); the pre-fix
  timeline's timeout is exactly this.
- `command_id_for` takes the FIRST manifest match (herdr requires
  uniqueness — documented divergence); unknown key labels are skipped.
- Endpoint IoError is swallowed per tick: the session state freezes and
  command bindings degrade to the built-in picker.
- Omni's list scope is server-side: the `[All]` count churns with live
  agent/workspace state ((51)→(38) within a run; a post-proof CLI probe
  saw (36) actions-only — identical via the CLI and the `command.invoke`
  path, so it is server state, not a venule difference). Venule renders
  whatever omni draws.