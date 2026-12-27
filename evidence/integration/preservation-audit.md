# venule P4 preservation audit — 2026-12-27

Audit of every historical evidence pane-list pair plus the live server state
at the time of the P4 integration run. Method: machine comparison of the
committed JSON inventories (pane_id sets, counts, focused pane) — no manual
eyeballing. All runs are read-only except the documented scratch-tab
lifecycle (focus:false → rename → close → verified gone).

## 1. Historical evidence pairs (before/after inventory)

| Run | Before file | After file | Panes | Sets identical | Focus before→after |
| --- | --- | --- | --- | --- | --- |
| P2 attach | `evidence/pane-list-before.json` | `evidence/pane-list-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |
| P3a sidebar | `evidence/pane-list-sidebar-before.json` | `evidence/pane-list-sidebar-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |
| P3b keymap | `evidence/pane-list-keymap-before.json` | `evidence/pane-list-keymap-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |
| P3b rename | `evidence/pane-list-rename-before.json` | `evidence/pane-list-rename-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |
| P3b picker | `evidence/pane-list-picker-before.json` | `evidence/pane-list-picker-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |
| P4 integration | `evidence/integration/pane-list-before.json` | `evidence/integration/pane-list-after.json` | 8/8 | yes | w9:p1Q → w9:p1Q |

Result: ALL PAIRS OK. Every pair matches its before-state: identical
pane_id sets, 8 panes before and after, focus preserved (w9:p1Q), zero
scratch leaks (scratch tabs created in earlier runs were closed in-run and
verified gone; none lingered into later before-states).

Cross-check: every historical *before* file's pane_id set equals the
session-start set below — no run observed a drifted inventory.

## 2. Live server state at the P4 integration run

Server: herdr 0.9.5 (live, never restarted during P4 work).
Captured via `herdr pane list` / `herdr tab list` immediately before and
after the integration harness session.

Session-start state (`evidence/integration/pane-list-before.json`,
`evidence/integration/tab-list-before.json`):

- 8 panes: w6:p1, w6:pG, w6:pB, w6:pE (tab w6:t1 "EcoRay", 4 panes) and
  w9:p1Q, w9:p42, w9:p43, w9:p47 (tab w9:t1 "Personal", 4 panes).
- 2 tabs: EcoRay (unfocused) + Personal (focused). Focused pane: w9:p1Q.
- Zero scratch leaks.

After the integration session (`evidence/integration/pane-list-after.json`,
`evidence/integration/tab-list-after.json`):

- Identical: 8 panes, identical pane_id sets, tabs w6:t1 "EcoRay" +
  w9:t1 "Personal" unchanged (labels, pane counts, focus flags), focus
  still w9:p1Q, zero leaks.
- The only server mutation in the session was the documented scratch
  lifecycle: tab w9:t1A created with focus:false (prefix+c), renamed to
  "venule-integration-rename" via the TUI prompt (prefix+shift+t → enter),
  closed in-session (prefix+shift+x), and verified gone in the after
  inventory (`w9:t1A` absent from tab.list; pane count back to 8).

No pane was killed, resized or refocused; Lucas's focus stayed on w9:p1Q
throughout (the client never sends a focus call — tab.create uses
focus:false, a documented divergence from herdr's focus-new-tab default).

## 3. Config-load verification (row 10, re-proven in-session)

`blood run client.config_dump` re-run against the LIVE
`~/.config/herdr/config.toml` (nix symlink to the home-manager file):

- Exit 0; output byte-identical to the committed
  `evidence/config-dump.txt` (diff clean) — see
  `evidence/integration/config-dump-fresh.txt`.
- 22 entries, 1 command bind (the herdr-omni `prefix+g` shell command),
  10 keybind overrides (keys.prefix ctrl+b, goto [], next/previous/
  focus_agent, copy_mode 3-entry array, split_vertical/horizontal,
  reload_config, detach) — matches the live file by inspection.
- The integration session's status frames carry the startup config note
  the client printed from the live default path:
  "config: 10 keybind overrides from /Users…" (the 40-char display cap
  truncates the path; `evidence/integration/frames/integration-02-100x30.txt`
  status line, log `evidence/integration/integration-session.log`). The
  count (10) and source (the live config) match the fresh dump above.

## 4. Known divergences noted during the audit (not preservation issues)

- The rename-commit status note renders truncated
  ("renamed w9:t1A -> venule-integration-ren"): `client/render.blood`
  caps the status-line note at 40 characters for display (same cap
  truncates the config-note path above). The committed label is the full
  "venule-integration-rename" — the rename prompt frames
  (`integration-16..20`) show the complete label with the cursor, and the
  commit uses the same in-memory label. Display truncation only.
- Picker filter is a case-insensitive substring filter, not herdr's
  server-side fuzzy matching (documented row-12 divergence).
- The automatic-rename plugin is server-side herdr policy and was not
  ported (documented row-11 boundary).

## Reproduce

```
cd /Users/lucasfreytorreshanson/Desktop/code/venule
herdr pane list > /tmp/before.json && herdr tab list > /tmp/tabs-before.json
# ... run the integration harness session (see README / PROGRESS.md P4) ...
herdr pane list > /tmp/after.json && herdr tab list > /tmp/tabs-after.json
# compare pane_id sets, counts, focused pane (the check above)
```