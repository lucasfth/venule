# Copy-mode parity proof — R5 + search/highlight/live-update

Run: `bash evidence/copymode-parity/proof.sh` (seed file + `cat`, no
heredoc; live herdr server, never restarted; scratch tab created and
closed; prior focus/tab restored — `pre-focus.txt` vs
`panes-after.json` focused pane).

Branch: pi-subagents/task-2-c34acb0-7f8a-s0-t0 @ 51a197d + this evidence
commit. Client rebuilt from this tree (`blood build`).

## Verdict (proof.sh verify step)

```
run-a harness=0 run-b harness=0
ok — run-a search frame exists (R5CJK 1/2)            frames-a/frame-11-80x24.txt
ok — run-a palette NON-CURRENT highlight in frame
ok — run-a palette CURRENT highlight in frame
ok — run-a no legacy yellow in frame
ok — run-a harness exit 0
ok — run-a pbpaste = linewise CJK line                'R5CJK-1 漢字テスト 🚀 alpha'
ok — run-b search frame exists (öl 1/3 — Unicode fold) frames-b/frame-10-80x24.txt
ok — run-b palette highlights in frame
ok — run-b n advanced to öl 2/3
ok — run-b live append visible in copy mode (G)
ok — run-b re-search frame exists (R5CJK 1/2)         frames-b/frame-20-80x24.txt
ok — run-b harness exit 0
ok — run-b pbpaste = charwise CJK selection           'R5CJK-1 漢字テ'
ok — pane inventory preserved                         8 vs 8 panes
verify=0
```

## What each run proves

Run A — R5 width + K5 highlighting:
- `/R5CJK` search over the seeded scrollback: status `R5CJK 1/2`, both
  matches carry herdr's PALETTE highlight shapes
  (composition.rs:740-800): current `fg(panel_bg)/bg(accent)` BOLD
  `\x1b[0;1;38;2;24;24;37;48;2;137;180;250m`, non-current
  `fg(text)/bg(surface1)` `\x1b[0;38;2;205;214;244;48;2;69;71;90m`.
  No legacy `\x1b[43m` yellow remains.
- `V` linewise + `y`: clipboard = the whole CJK line
  `R5CJK-1 漢字テスト 🚀 alpha` — wide CJK/emoji cells select and copy
  with the grid-cell width model (client/unicode.col_to_cp).

Run B — Unicode fold + n/N + live update + charwise CJK:
- `/öl` (no uppercase in the query) is case-INSENSITIVE with Unicode
  folding: `öl 1/3` — Öl/ÖL/öl all match (herdr rule
  query.chars().any(is_uppercase), app/api/panes.rs:452). Pre-fix
  ASCII-only folding matched only the literal `öl` (1).
- `n` advances `öl 2/3` (frames-b/frame-11), `N` flips back `öl 1/3`
  (frame-12) — herdr repeat_copy_search semantics.
- LIVE append (`LIVE-APPEND-R5-XYZ`, sent while copy mode is active):
  the pinned view stands (frames 10-12 carry no appended line), the
  search window is KEPT (matches_valid — counter unchanged), and `G`
  reveals the new bottom line in copy mode (frame-13 onward).
- `v` + 10×`l` charwise + `y`: clipboard = `R5CJK-1 漢字テ` — a
  characterwise selection across wide CJK cells (codepoint indices 0..=10).

## Ignored duplicates (see .gitignore)

- run-*.stdout — byte-identical to run-*.log (harness mirrors its log).

The run-*.raw VT streams are KEPT (same pattern as evidence/p6j):
render_capture replays them into the committed frames-a/frames-b.

## Residuals (documented, unchanged from the code commits)

- Snapshot lines are right-trimmed by pane.read, so `$` targets the last
  visible character, not herdr's last padding cell (unicode.blood note).
- Simple (1:1) case folding vs herdr's regex FULL folding: ß↔ss, ﬁ
  ligatures, final sigma differ (search.blood header).
- Kitty Release events are dropped (venule's NDJSON token path carries
  no kind — DESIGN-p6j §1.5, pre-existing).