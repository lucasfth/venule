# P6d SEARCH parity — proof under the Blood PTY harness

Mission: venule P6d — SEARCH parity. Design + grounding:
`DESIGN-p6d-search.md` (repo root). Live server herdr 0.9.5, protocol 22,
NEVER restarted (herdr-core pid 1672 up 48 days at proof time). Client:
`client/client` built from main + P6d changes (blood 0.0.25).

## Result — copy-mode search is proven end to end

One harness run, exit 0, against scripted scratch only. herdr's search is
COPY MODE ONLY (no live/Terminal-mode search exists in herdr — grounding
DESIGN §1.1); venule matches that scope. Proven in one run:

1. **Search prompt** — `/` opens the forward prompt, `?` the backward one;
   the status line shows `[COPY] /_  enter search · esc cancel` (frame-06)
   and the typed query `[COPY] /SNIPER_  enter search · esc cancel`
   (frame-07). herdr's footer text verbatim (render.rs:136).
2. **Match found + cursor jump + reveal** — `/SNIPER<enter>` from the top
   lands on the first match: the cursor gutter `│▸` sits on the match row
   (frame-08, the echoed command line carrying the first SNIPER-ALPHA at
   codepoint col 65) and the status shows `SNIPER 1/6` with herdr's
   dynamic `esc:clear q:exit` hint (search state present).
3. **n/N cycling** — `n` → `2/6` (frame-09), `n` → `3/6` (frame-10),
   `N` (flipped repeat) → back to `2/6` (frame-11). Phase B repeats the
   full cycle across DIFFERENT rows: `4/6` jumps the view to row 122
   (`│▸SNIPER-ALPHA marker one`, frame-21), `5/6` to row 183, `6/6` to
   row 184 (frame-23), then `n` WRAPS to `1/6` at row 0 (frame-24 —
   forward wrap).
4. **Backward search + wrap** — `?SNIPER<enter>` (frames 25-26 show the
   `?` prompt marker) from the first match wraps BACKWARD to the last
   match: `6/6` with the cursor on row 184 (frame-27).
5. **Not found** — `/NOMATCHXYZ<enter>` → status `NOMATCHXYZ not found`
   (frame-30); the cursor does NOT move on a miss (still r185 — herdr
   applies a zero-match result without a cursor jump).
6. **Esc clears search, stays in copy mode** — after the miss, `esc`
   removes the search segment from the status (frame-31: back to
   `q:exit esc:back`) and copy mode stays active (herdr's
   should_clear chain, copy_mode.rs:113-138).
7. **y copies the current match** (herdr's exit_copy_mode(true) fallback,
   copy_mode.rs:818-831) — phase A ends with `N` on match 2 then `y`:
   frame-12 shows the grid view with the note `yanked search match`, and
   `pbpaste` equals `SNIPER-ALPHA\n` (the match text + the documented
   trailing-newline convention).
8. **Fresh state on re-entry** — phase B re-enters copy mode after the
   `y` exit: frame-14 shows the pristine `[COPY] r187/187 · q:exit
   esc:back` status with NO search segment (herdr's enter_copy_mode
   builds fresh state).
9. **Highlighting** — the harness vt model is codepoint-only (skips SGR),
   so the highlight lives in the raw capture: `search-session.raw`
   carries 246 `\x1b[43m…\x1b[49m` (non-current match) and 291
   `\x1b[1;43m…\x1b[22;49m` (current match, bold) segments, every one
   wrapping the matched `SNIPER` text (537 SNIPER-anchored highlight
   openers; byte-verified). The status line + cursor gutter position carry
   the match evidence in the replayed frames (the P6b proof pattern).

The search term `SNIPER` has 6 matches in the seeded snapshot (3 on the
echoed command line at cols 65/133/158, then rows 122/183/184) — the
exact `total` in every status (`x/6`) proves the whole-buffer count, and
the centered window never bound (6 ≤ 1024).

### Harness run

```
harness/pty_harness --rows 24 --cols 80 --timeout 36 \
  --log   evidence/search/search-session.log \
  --raw   evidence/search/search-session.raw \
  --at 0.3:resize:80x24 --at 0.6:sigwinch \
  --at 2.0:key:$'\x02' --at 2.4:key:$'\x5b' \          # prefix+[ -> copy mode
  --at 4.0:key:g \                                     # g -> top
  --at 5.0:key:/ --at 5.4:key:SNIPER --at 6.2:key:$'\r' \  # /SNIPER<enter>
  --at 7.5:key:n --at 8.5:key:n --at 9.5:key:N \      # n n N
  --at 10.5:key:y \                                    # y -> copy match + exit
  --at 12.5:key:$'\x02' --at 12.9:key:$'\x5b' \        # re-enter copy mode
  --at 14.5:key:g \
  --at 15.5:key:/ --at 15.9:key:SNIPER --at 16.7:key:$'\r' \
  --at 17.7:key:n --at 18.7:key:n --at 19.7:key:n \    # n x3 (rows 122...)
  --at 20.7:key:n --at 21.7:key:n --at 22.7:key:n \    # n x3 (6/6, wrap 1/6)
  --at 23.7:key:? --at 24.1:key:SNIPER --at 24.9:key:$'\r' \  # ? backward wrap
  --at 25.9:key:/ --at 26.3:key:NOMATCHXYZ --at 27.1:key:$'\r' \
  --at 28.1:key:$'\x1b' \                              # esc -> clear search
  --at 29.1:key:q \                                    # q -> exit copy mode
  --at 30.6:key:$'\x02' --at 31.0:key:d \              # prefix+d -> detach
  -- client/client w9:p7J
```

Exit 0 (`child exited code=0`, `harness done exit=0` in the log). 33
distinct frames replayed by `harness/render_capture --rows 24 --cols 80`
into `frames/` (+ `manifest.txt`).

### Frame map (33 distinct frames, 80x24)

| frames | content |
|---|---|
| 01-03 | initial grid render of w9:p7J, `[9/9]` |
| 04 | COPY mode entry, cursor at bottom r187/187 |
| 05 | `g` -> top r1/187 |
| 06-07 | `/` prompt: empty, then `/SNIPER_  enter search · esc cancel` |
| 08 | first hit: gutter on the command-echo match row, `SNIPER 1/6 · esc:clear` |
| 09-11 | `n` 2/6, `n` 3/6, `N` 2/6 (flipped repeat) |
| 12 | grid after `y`: note `yanked search match` (pbpaste = SNIPER-ALPHA\n) |
| 13 | grid (prefix indicator) |
| 14 | COPY re-entry: FRESH state (no search segment) |
| 15-17 | `g` -> top; `/SNIPER_` prompt again |
| 18-23 | `n` cycle 1/6..3/6 (row 0), 4/6 (row 122, view jump), 5/6 (row 183), 6/6 (row 184) |
| 24 | `n` WRAPS forward to 1/6 (row 0) |
| 25-26 | `?` prompt: `?_`, `?SNIPER_` (backward marker) |
| 27 | backward search WRAPS to the last match: 6/6, cursor row 184 |
| 28-29 | `/NOMATCHXYZ_` prompt |
| 30 | `NOMATCHXYZ not found`; cursor unmoved (r185) |
| 31 | `esc` clears the search state; copy mode stays (status back to q:exit esc:back) |
| 32-33 | grid after `q` exit; prefix+d detach (exit 0) |

### Key frames

```
frame-08 (first hit)                   frame-21 (n cycle across rows)
┌─ venule · COPY · w9:p7J ─────────┐  ┌─ venule · COPY · w9:p7J ─────────┐
│▸➜ config   main ⇡12  { seq 1 120 │  │ VLINE-100                        │
│   | sed ... echo "SNIPER-ALPHA   │  │  ...                             │
│ E absent here"; }                │  │▸SNIPER-ALPHA marker one          │
│ VLINE-1 ...                      │  └─ [COPY] r123/187 · SNIPER 4/6 ───┘
└─ [COPY] r1/187 · SNIPER 1/6 ─────┘
```

### Scratch + seeding

`herdr tab create --no-focus --label venule-p6d-search` -> tab `w9:t3Y`,
pane `w9:p7J` (server focus untouched at w9:p1Q throughout). Scrollback
seeded over the NDJSON socket (the P6b/P6c delivery pattern,
`pane.send_text` + `pane.send_keys ["enter"]`) with:

```
{ seq 1 120 | sed s/^/VLINE-/; echo "SNIPER-ALPHA marker one";
  seq 121 180 | sed s/^/VLINE-/; echo "tail SNIPER-ALPHA two";
  echo "SNIPER-ALPHA three end"; echo "ZZZNOPE absent here"; }
```

then `pane.read` polled until the last line was visible. The snapshot is
188 lines (under the 1000-line cap). SNIPER-ALPHA matches (codepoint
cols, end inclusive): (0,65-76), (0,133-144), (0,158-169), (122,0-11),
(183,5-16), (184,0-11) — 6 total, matching every `x/6` status.
`NOMATCHXYZ` appears nowhere (the not-found term); `ZZZNOPE` DOES appear
(row 185 + split across the wrapped command line), which is why the run
uses NOMATCHXYZ for the miss.

### Preservation audit

`pane-list-before.json` / `pane-list-after.json`: 8 panes before and
after, identical pane_id sets, focus w9:p1Q throughout, scratch tab
w9:t3Y closed and verified gone (`herdr tab list`: w6:t1, w9:t1 only),
zero leaks. The server was never restarted (pid 1672, up 48 days). Every
API call in the run carries an explicit pane_id (the P6a/P6c pattern), so
the preservation rule holds structurally.

### Clipboard verification

`pbpaste` after the run: `SNIPER-ALPHA\n` — the `y` at 10.5s copied the
CURRENT match (match 2 of the SNIPER search, herdr's
exit_copy_mode(true) fallback) via pbcopy. (P6b precedent: the run
overwrites the system clipboard; not restored.)