# venule acceptance criteria

Every parity row must be proven against the **live herdr server** before the
repo is tagged. Proof = captured evidence (log/output committed under
`evidence/`) plus the preservation rule below. Lucas's visual acceptance of
the running TUI is the final gate.

## Preservation rule

No probe or acceptance run may kill, resize, or refocus Lucas's existing
panes/tabs. Scratch resources are created unfocused (`focus:false`), used,
closed, and verified gone (`pane.list` counts match before/after).

## Parity checklist

| # | Feature | Origin | Proof | Status |
| --- | --- | --- | --- | --- |
| 1 | Attach: render a live pane's screen in the host terminal | herdr app | captured attach log vs herdr render | ✅ `evidence/frames/attach-01-80x24.txt` |
| 2 | Pane grid + borders + status line | herdr app | terminal-probe heritage + attach run | ✅ `evidence/frames/attach-01..05` (borders+status) |
| 3 | Raw mode + quit key + clean exit | herdr app | probe A evidence + attach run | ✅ `evidence/attach-session.log` (`q` w/o Enter, exit 0) |
| 4 | Resize handling (real SIGWINCH path) | herdr app | real-terminal resize capture | ✅ `evidence/frames/attach-05-110x34.txt` |
| 5 | Tab/pane navigation + selection | herdr app | scripted attach session log | ✅ `evidence/attach-session.log` ([1/8]→[2/8]→[3/8]→[2/8]) |
| 6 | Machine-grouped Agents sidebar | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01..04,06` (machine+workspace headers; selection moves with n/p) |
| 7 | Per-agent icons (Huginn/Pi/Claude/Codex/OMP) | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01` (U+EDEA/U+F120 live) + fixture test (all 5 products); glyph rendering = P4 gate |
| 8 | Status labels (working/blocked/done/idle) | client.patch | rendered capture | ✅ `evidence/frames/sidebar-01` (working/idle/unknown live) + fixture test (all 7 labels) |
| 9 | Ctrl+B key tables + shell submenu | herdr app + config | keypress capture | ✅ `evidence/frames/keymap-01..21` + `evidence/keymap-session.log` (config-driven prefix model: nav/tabs/sidebar/digit/new+close tab; shell submenu = Ghostty layer, unaffected by venule) |
| 10 | config.toml parsing parity | herdr app | TOML fixture tests | ✅ `client/config.blood` fixture tests (5; `blood test` 11/11) + live canonical parse `evidence/config-dump.txt` |
| 11 | Custom tab naming / automatic rename | herdr app + plugin | tab.create/rename capture | ✅ `evidence/rename-session.log` + `evidence/frames/rename-01..06` (TUI prompt → tab.rename; live label verified; scratch closed, gone) + live lifecycle test; automatic-rename plugin = server-side policy (boundary documented) |
| 12 | Omni-style picker binding | herdr app | scripted selection log | ✅ `evidence/picker-selection-log.md` + `evidence/frames/picker-01..07` (prefix+g omni binding → type-to-filter → enter selects; read-only, inventory intact) |


## P2 evidence (rows 1–5) — proven 2026-12-27

Staged PTY harness run against the LIVE herdr server (0.9.5): keys fed
after render starts, alarm-guarded, resize via TIOCSWINSZ + SIGWINCH. The
capture ran on the Python `pty.fork`-pattern tool; its Blood port
(`harness/pty_harness.blood` + `harness/pty_shim.c`) is parity-proven on
the same streams — `evidence/harness-parity/`. The client is read-only
(pane.list + pane.read), so the preservation rule is verified by
before/after inventory.

- `evidence/attach-session.log` — timestamped harness log: grid render,
  navigation keys (n/n/p), resize 80x24→110x34, quit `q`, child exit 0.
- `evidence/attach-session.raw` — raw PTY byte stream (frames' input).
- `evidence/frames/attach-01-80x24.txt` — initial attach: live pane w6:p1
  screen as a bordered cell grid + status line (rows 1, 2).
- `evidence/frames/attach-02..04` — navigation: selection [1/8]→[2/8]→
  [3/8]→[2/8] across w6:p1/w6:pG/w6:pB (row 5).
- `evidence/frames/attach-05-110x34.txt` — re-render at the new size after
  SIGWINCH (row 4).
- `evidence/frames/manifest.txt` — frame index (selection + size per frame).
- `evidence/pane-list-before.json` / `after.json` — preservation rule: 8
  panes before and after, identical pane_id sets, focus preserved (w9:p1Q),
  zero leaks.

Reproduce:

```
# harness binaries are tracked; rebuild after harness changes:
#   cd harness && ~/.blood/bin/blood build && ~/.blood/bin/blood build harness.render_capture -o render_capture
cd client && ~/.blood/bin/blood build
../harness/pty_harness --timeout 12 \
  --log ../evidence/attach-session.log --raw ../evidence/attach-session.raw \
  --at 1.8:key:n --at 2.6:key:n --at 3.4:key:p --at 4.4:resize:110x34 --at 5.4:key:q \
  -- ./client
../harness/render_capture --raw ../evidence/attach-session.raw \
  --rows 40 --cols 120 --out ../evidence/frames --prefix attach
```
## P3a evidence (rows 6–8) — proven 2026-12-27

Staged PTY harness run against the LIVE server: `./client --sidebar` at
100x30; keys n/n/p cycle inside the sidebar (the selection marker
follows), s toggles to the grid view and back, q exits 0. Full details,
the verified workspace↔machine mapping, design choices and the
U+EDEA codepoint-vs-rendered-glyph boundary (P4 gate) are in
`evidence/sidebar-evidence.md`.

- `evidence/sidebar-session.log` / `.raw` — canonical staged run (exit 0).
- `evidence/frames/sidebar-01..06` — sidebar frames: machine + workspace
  grouped headers, icon column (U+EDEA on the live Huginn-Pi panes,
  U+F120 unknown-agent marks), status labels, moving selection, grid
  toggle (frame index: `evidence/frames/sidebar-manifest.txt`).
- `evidence/pane-list-sidebar-before.json` / `after.json` — preservation
  rule: 8 panes before and after, identical pane_id sets, focus
  preserved (w9:p1Q), zero leaks. The client is read-only.
- Fixture tests (`blood test` in `client/`, 6/6 pass): status-label
  mapping (all 7 labels incl. blocked/input/done/stale, which the live
  server does not currently report), icon mapping (all 5 products +
  unknown), title-resolution chain (client.patch parity incl. the
  "π - " Pi-only strip), grouping, frame geometry.

Reproduce: see `evidence/sidebar-evidence.md`.

## P3b evidence (rows 9–12) — complete

### Row 9 — Ctrl+B key tables — proven 2026-12-27

- `client/keymaps.blood` — the herdr client prefix-key model on top of the
  P2 loop: binding-string parser (herdr `parse_binding_string` parity incl.
  `1..9` range expansion), a raw-mode key decoder producing the same
  normalized label space (ctrl/alt/shift folding, ESC-CSI arrows, ESC [ Z
  → shift+tab per herdr-src `src/input/parse.rs`, UTF-8), the herdr default
  table with config overrides (user-before-default conflict rule per
  herdr's BindingRegistry), and the venule action mapping (documented in
  the file header: flat pane-list approximation of herdr's tab/pane focus,
  navigate mode out of scope, omni command → internal picker).
- `client/main.blood` — prefix state machine: the configured prefix key
  (ctrl+b from the LIVE config.toml) enters prefix mode with a status-line
  indicator; the next key runs the bound command; unbound prefix keys and
  recognized-but-unimplemented herdr fields report in the status line;
  prefix+r re-reads the config live. Legacy P2 aliases (q/Ctrl+C/n/p/s)
  remain, handled before the table (documented). REMOVED in P6c — bare
  q/n/p/s type into the pane per herdr parity (DESIGN-p6c-dispatch.md).
- Capture (`evidence/keymap-session.log` + `evidence/frames/keymap-01..21`,
  staged PTY run, exit 0): config note ("config: 10 keybind overrides"),
  PREFIX indicator, prefix+n → [2/8], prefix+p → [1/8], prefix+b toggles
  the agent sidebar and back (frame titles `venule · agents` ↔ grid),
  prefix+z → "no venule action: zoom", prefix+Esc → "prefix cancelled",
  prefix+c → "created tab w9:tY (unfocused)" with snapshot refresh [2/9],
  prefix+9 → "selected [9/9] w9:p4J", prefix+Shift+X → "closed w9:tY"
  [8/8], q exits 0. The f/b/t/m/g/p shell submenu is Lucas's Ghostty/
  herdr-shell.conf layer against the server CLI — it stays valid
  regardless of venule (row-9 parity is the CLIENT key table).
- Preservation: `evidence/pane-list-keymap-before.json` / `-after.json` —
  8 panes before and after, identical pane_id sets, focus preserved
  (w9:p1Q), zero leaks (the scratch tab w9:tY was created unfocused,
  renamed-by-nobody, closed in-session and verified gone).
- Fixture tests (5 new; `blood test` 18/18 incl. the row-11 live lifecycle
  test): binding-string normalization, raw-byte decoding, field→action
  mapping, canonical-config override/command table construction,
  is_printable gating.

Reproduce:

```
cd client && ~/.blood/bin/blood test           # 18/18
../harness/pty_harness --rows 30 --cols 100 --timeout 22 \
  --log ../evidence/keymap-session.log --raw ../evidence/keymap-session.raw \
  --at 1.6:key:$'\x02' --at 2.4:key:n --at 3.2:key:$'\x02' --at 4.0:key:p \
  --at 4.8:key:$'\x02' --at 5.6:key:b --at 6.4:key:n --at 7.2:key:$'\x02' \
  --at 8.0:key:b --at 8.8:key:$'\x02' --at 9.6:key:z --at 10.4:key:$'\x02' \
  --at 11.2:key:$'\x1b' --at 12.0:key:$'\x02' --at 12.8:key:c \
  --at 14.0:key:$'\x02' --at 14.8:key:9 --at 15.6:key:$'\x02' --at 16.4:key:X \
  --at 17.6:key:q -- ./client
../harness/render_capture --raw ../evidence/keymap-session.raw \
  --rows 30 --cols 100 --out ../evidence/frames --prefix keymap
```

### Row 10 — config.toml parsing parity — proven 2026-12-27

- `client/config.blood` — a minimal TOML parser for the client-relevant subset
  (inventory: herdr-src `src/config/model.rs` KeysConfig/BindingConfig/
  CommandKeybindConfig + `src/config/keybinds.rs` parse_binding_string; the
  canonical `~/config/configs/herdr/config.toml`). Honored subset, refused
  subset and boundary simplifications are documented in the file header.
  Blood 0.0.25 has no TOML API — this is the documented workaround.
- Fixture tests (`blood test` in `client/`, 11/11 pass; 5 new): the canonical
  config shape (comments, bool/int/str scalars, nested tables, the multi-line
  `rows` string matrix, `goto = []` empty array, string/array BindingConfig
  forms, ranges, `[[keys.command]]` assembly), escapes/literal strings/ints/
  comments, eight error cases with line numbers, the herdr default keybind
  table (43 fields, verbatim from herdr-src), and BindingConfig normalization.
- `client/config_dump.blood` — dev/evidence main; `evidence/config-dump.txt`
  is its output on the LIVE canonical config: 22 entries, 1 command bind,
  10 keybind overrides (incl. `goto = []` disabled and the 3-entry copy_mode
  array), parsed with exit 0.
- Preservation: row 10 is read-only (parse + dump); no server mutation.

Reproduce:

```
cd client && ~/.blood/bin/blood test          # 11/11
~/.blood/bin/blood run client.config_dump     # parses the live config
```

### Row 11 — custom tab naming — proven 2026-12-27

- Flow: the herdr default `rename_tab` binding (prefix+shift+t, from the
  live config's default table) enters an inline rename prompt; printable
  keys build the label (bs/ctrl+h delete a codepoint, esc cancels,
  ctrl+c quits), enter commits via `tab.rename {tab_id, label}` (params
  verified live: `herdr api schema --json` → TabRenameParams requires
  both fields; herdr-src src/api/schema/tabs.rs matches) on the selected
  pane's tab, and the result is reported in the status line.
- Capture (`evidence/rename-session.log` + `evidence/frames/rename-01..06`,
  staged PTY run against the LIVE server, exit 0): PREFIX indicator →
  "rename tab: enter commits, esc cancels" → live prompt "rename:
  venule-tui-renamed_" → "renamed w9:t12 -> venule-tui-renamed"; the
  server label was verified independently (`herdr tab get w9:t12` →
  label "venule-tui-renamed", focused false), the scratch tab was closed
  (`tab_not_found` after) and the inventory verified: 8 panes before and
  after, identical pane_id sets, focus preserved (w9:p1Q), zero leaks
  (`evidence/pane-list-rename-before.json` / `-after.json`).
- API-level proof independent of the TUI: the `blood test` live lifecycle
  test (scratch tab focus:false → rename → label verified via tab.list →
  close → verified gone → counts match) — `client/api.blood`.
- Automatic-rename PLUGIN boundary (documented): Lucas's
  `~/config/configs/herdr/automatic-rename.sh` is the herdr plugin
  system's bash policy script (NAME_TABS=1 et al.) that auto-names tabs
  from window titles server-side. venule runs no plugin host; its parity
  scope is the manual rename binding + API. The plugin keeps naming
  tabs for the herdr server regardless of the client and was NOT
  reimplemented (not trivially cheap inside a read-only TUI client).

Reproduce:

```
herdr tab create --label venule-rename-probe   # focus:false by default
cd client && ../harness/pty_harness --rows 30 --cols 100 --timeout 12 \
  --log ../evidence/rename-session.log --raw ../evidence/rename-session.raw \
  --at 1.5:key:$'\x02' --at 2.3:key:T --at 3.1:key:venule-tui-renamed \
  --at 4.1:key:$'\r' --at 5.5:key:q -- ./client <scratch-pane-id>
herdr tab get <tab-id>    # label == venule-tui-renamed
herdr tab close <tab-id>  # then verify gone + inventory
```

### Row 12 — omni-style picker binding — proven 2026-12-27

- Trigger: the LIVE config's `[[keys.command]]` omni binding (`prefix+g` →
  the herdr-omni picker shell command) resolves to the internal Picker
  action in `client/keymaps.blood` (documented divergence: venule runs no
  plugin host, so the shell command is replaced by the client picker).
- Behaviour: the picker opens listing every pane; printable keys filter
  (case-insensitive substring over pane_id/tab_id/title/label/agent),
  up/down (or ctrl+p/n) move the cursor, enter selects the highlighted
  pane (selection + status note), esc cancels, bs deletes, ctrl+c quits.
  Rendering is a dedicated picker view (`client/render.blood`
  picker_frame) — herdr's omni is a server-side fuzzy overlay; venule's
  read-only parity scope is the substring filter + selection (documented).
- Scripted selection log: `evidence/picker-selection-log.md` — the
  staged capture table (keys → decoded labels → state → frame) plus
  `evidence/picker-session.log` / `.raw` and `evidence/frames/picker-01..07`
  (exit 0): PREFIX → omni view with all 8 panes → filter "p4" narrows to
  3 → down moves the cursor to w9:p43 → enter closes the picker and the
  grid shows `[7/8] w9:p43` with "selected w9:p43 (omni)".
- Preservation: `evidence/pane-list-picker-before.json` / `-after.json` —
  8 panes before and after, identical sets, focus preserved (w9:p1Q);
  the picker is read-only (no tabs created/closed, zero server mutation).
- Fixture tests (3 new; `blood test` 21/21): picker_frame shape/degrade
  (render.blood, 2) and the case-insensitive filter over pane fields
  (main.blood, 1).

Reproduce:

```
cd client && ~/.blood/bin/blood test           # 21/21
../harness/pty_harness --rows 30 --cols 100 --timeout 12 \
  --log ../evidence/picker-session.log --raw ../evidence/picker-session.raw \
  --at 1.5:key:$'\x02' --at 2.3:key:g --at 3.1:key:p4 --at 3.9:key:$'\x1b[B' \
  --at 4.7:key:$'\r' --at 6.0:key:q -- ./client
../harness/render_capture --raw ../evidence/picker-session.raw \
  --rows 30 --cols 100 --out ../evidence/frames --prefix picker
```

## P4 evidence (integration proof) — proven 2026-12-27

ONE staged PTY harness session against the LIVE server exercised the
full feature surface end-to-end (exit 0). All 12 rows above stay proven;
the integration session re-proved within a single run: config load
(row 10 — a fresh `config_dump` is byte-identical to
`evidence/config-dump.txt` and parses the LIVE
~/.config/herdr/config.toml), attach grid render + status line
(rows 1–2), n/p cycling (row 5), the s sidebar toggle with machine/
workspace headers, icons and status labels (rows 6–8), prefix+n
navigation + prefix+c/prefix+shift+x tab commands (row 9), the scratch-
tab rename lifecycle focus:false → prompt → commit → close → verified
gone (row 11), the prefix+g picker with type-to-filter and enter
selection (row 12), and q → exit 0 (row 3). Row 4 (resize) is covered by
the P2 attach-05 frame and was not re-run in the integration session.

Evidence paths:

- `evidence/integration/integration-session.log` / `.raw` — the
  canonical staged run (exit 0).
- `evidence/integration/frames/integration-01..26` + `manifest.txt` —
  frame index (selection per frame).
- `evidence/integration/pane-list-before.json` / `-after.json` and
  `tab-list-before.json` / `-after.json` — preservation rule.
- `evidence/integration/config-dump-fresh.txt` — byte-identical to
  `evidence/config-dump.txt` (row 10 re-proof against the live file).
- `evidence/integration/preservation-audit.md` — ALL six historical
  pane-list pairs re-verified against their before-states (identical
  8-pane sets, focus preserved w9:p1Q, zero leaks); the live server
  matches the session-start state after the run (8 panes, 2 tabs
  EcoRay + Personal, focus w9:p1Q, zero scratch leaks).

Reproduce:

```
cd client && ~/.blood/bin/blood test           # 23/23 (incl. the P4
                                                # integration smoke tests)
cd .. && harness/pty_harness --rows 30 --cols 100 --timeout 30 \
  --log evidence/integration/integration-session.log \
  --raw evidence/integration/integration-session.raw \
  --at 1.2:key:n --at 2.0:key:n --at 2.8:key:p --at 3.6:key:s --at 4.4:key:n --at 5.2:key:s \
  --at 6.0:key:$'\x02' --at 6.8:key:n \
  --at 7.6:key:$'\x02' --at 8.4:key:c \
  --at 9.6:key:$'\x02' --at 10.4:key:9 \
  --at 11.2:key:$'\x02' --at 12.0:key:T --at 12.8:key:venule-integration-rename --at 14.0:key:$'\r' \
  --at 15.2:key:$'\x02' --at 16.0:key:X \
  --at 17.2:key:$'\x02' --at 18.0:key:g --at 18.8:key:p4 --at 20.0:key:$'\x1b[B' --at 21.2:key:$'\r' \
  --at 22.6:key:q -- ./client/client
harness/render_capture --raw evidence/integration/integration-session.raw \
  --rows 40 --cols 120 --out evidence/integration/frames --prefix integration
```

## Phase gates

- **P2 (runtime):** rows 1–5 proven. ✅ DONE 2026-12-27 (see P2 evidence above).
- **P3 (parity):** rows 6–12 proven. ✅ DONE 2026-12-27 — P3a (rows 6–8,
  agent sidebar) and P3b (rows 9–12) both complete; see the P3a/P3b
  evidence sections above.
- **P4 (publication):** all rows + preservation rule + integration
  proof DONE 2026-12-27 (see the P4 evidence section above).
  Visual-acceptance gate CLOSED 2026-12-27 via Lucas's delegation
  ("you do it all"): acceptance performed by direct inspection of the
  P4 integration frames (grid attach `integration-01`, agent-sidebar
  groups `integration-08`, picker filter+select `integration-25`;
  icons byte-verified in P3a) plus fresh interactive PTY smokes on the
  final build in both modes (bare + `--sidebar`), each exit 0 —
  `evidence/acceptance/`. Lucas's own on-screen confirmation remains
  available as follow-up; it does not block the tag.
  → tag `v2026.0.0-beta` (applied on the acceptance commit; renamed from
  `v0.1.0` on 2026-12-28).

## Toolchain-upgrade rule

On any Blood upgrade: rerun both probes (`terminal-probe`, `herdr-probe`)
and update PROGRESS.md before continuing port work.