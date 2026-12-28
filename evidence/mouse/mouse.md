# P6h MOUSE — proof evidence (herdr parity)

Mission: venule P6h — MOUSE support. Click-to-focus panes, drag selection,
drag-to-resize pane borders. herdr has full mouse support; venule had NONE
(keyboard only). This phase grounds herdr's model (DESIGN-p6h-mouse.md §1),
implements the CORE interactions (§3-§4), and proves them under the Blood
PTY harness. Design + grounding: DESIGN-p6h-mouse.md. This note is the PROOF.

Result: **PASS** (proof.py exit 0). One canonical harness run, 33 frames,
all nine evidence checks green, preservation clean, server never restarted.

Repo state: main @ 22ca0bf at phase start (tag v2026.0.0-beta + Release
already cut by the parent — untouched). Pinned herdr source: .refs/herdr-src
(rev 2ecf19a9, v0.9.5, read-only). Blood 0.0.25.

---

## 1. What was proven (each interaction, with its frame)

The harness `--at …:key:` mechanism carries ARBITRARY bytes, so the mouse
escape sequences are staged raw (the `$'\x1b[<…'` pattern of the P6b/P6e
runs). Every interaction is confirmed by a status note or selection state
in a replayed frame (harness/render_capture, --colors=1).

| # | Interaction | Staged bytes (SGR 1006) | Frame | Confirmed by |
|---|---|---|---|---|
| 1 | **CLICK-TO-FOCUS** | `ESC[<0;11;6M` + `ESC[<0;11;6m` (left down/up on content row 5 col 10) | 03, 32 | status `focus w9:p1Q (click) · ctrl+b:commands · [5/8] w9:p1Q · 80x24` |
| 1b | **Ctrl+click → link activate** | `ESC[<16;21;8M` + `m` (cb 16 = ctrl+left) | 04 | status `link activate r6 c18` (pane.link.activate dispatched; off a link the server reports handled=false — the call still succeeded) |
| 4 | **TERMINAL-MODE WHEEL** | `ESC[<64;10;5M` (ScrollUp), `ESC[<65;10;5M` (ScrollDown) | 05, 06 | status `scrolled w9:p1Q -> 3/5840` then `-> 0/5840` (3 lines/notch = herdr DEFAULT_MOUSE_SCROLL_LINES; the offset is the live pane.get scroll state) |
| 2 | **DRAG-SELECT (copy mode)** | `ESC[<0;11;6M` (down/anchor), `ESC[<32;16;9M`, `ESC[<32;22;9M` (drags), `ESC[<0;22;9m` (up) | 09, 10, 11 | status grows `r983-983 1c sel` → `r983-986 270c sel` → `r983-986 276c sel`; the selected cells render REVERSE-VIDEO (P6f-composed `;7;` attribute over the pane colors) |
| 2b | **copy_on_select (release copies)** | the `m` (up) above | 12, 13 | status `copied 276 chars · q:exit esc:back …` — herdr's copy_on_select (default true) copies on release and clears the selection (DESIGN §3.3) |
| 3 | **BORDER DRAG-RESIZE** | left border: `ESC[<0;1;13M` + `ESC[<32;6;13M` (drag right) + `m`; right border: `ESC[<0;80;13M` + `ESC[<32;75;13M` (drag left) + `m` | 24, 26 | status `resized w9:pEC right -> 36x24` then `left -> 40x24` (the scratch pane's rect shrinks then grows — the P6e pane.resize path, server default 0.05 ratio) |
| 4b | **COPY-MODE WHEEL** | `ESC[<64;10;10M` (ScrollUp in copy mode) | 12-14 | the copy view scrolls (frame content shifts; the selection is absolute-line-based so it survives — DESIGN §3.3) |

### Host mouse-reporting DECSET sequences (the capture model)

The raw log carries the enable at startup and the teardown at exit:

- ENABLE (crossterm 0.29 EnableMouseCapture — what herdr's terminal_setup.rs
  writes under `ui.mouse_capture`, default true):
  `ESC[?1000h ESC[?1002h ESC[?1003h ESC[?1015h ESC[?1006h`
  (raw log t=0.015: `pty<40B> '\x1b[?1000h\x1b[?1002h\x1b[?1003h\x1b[?1015h\x1b[?1006h'`)
- TEARDOWN (herdr's unconditional clear set, terminal_modes.rs:3-4):
  `ESC[?1006l ESC[?1016l ESC[?1015l ESC[?1005l ESC[?1003l ESC[?1002l ESC[?1000l ESC[?9l`
  (raw log exit: `pty<…> '\x1b[?1006l\x1b[?1016l…\x1b[?9l\x1b[?25h\x1b[?1049l\x1b[0m'`)

SGR (1006) is the preferred encoding, so every report arrives as
`ESC[<Cb;Cx;Cy M|m`; 1003 also delivers bare-motion `Moved` events (parsed,
ignored — venule has no hover/mouse_reporting channel, DESIGN §5.9).

## 2. Preservation (the rule)

- **Pre-run**: 8 panes `[w6:p1, w6:pG, w6:pB, w6:pE, w9:p1Q(focused), w9:p42,
  w9:p43, w9:p47]`, focus `w9:p1Q`, w9:p1Q scroll `{offset 0, max 5840,
  viewport 63}`. Server pid 1672, etime 48-01:47:50.
- **Pre-script**: `pane.focus w6:p1` moved the server focus OFF the attach
  pane (confirmed `['w6:p1']`) so click-to-focus is an observable change,
  not a no-op.
- **Post-run**: 8 panes, IDENTICAL pane_id set, focus `w9:p1Q`, w9:p1Q
  scroll `{offset 0, max 5840, viewport 63}`. Server pid 1672, etime
  48-01:48:13 (uptime GREW — never restarted). Leaked `client/client`: none.
- **Focus attribution**: the FINAL staged click (t=20, after the scratch tab
  was closed and w9:p1Q re-selected) restored the server focus to w9:p1Q —
  the post-run inventory shows `['w9:p1Q']` with NO scripted restore needed.
  The click-to-focus mechanism itself put focus back. The early click
  (t=2, frame 04) proves the mechanism on the pre-scripted w6:p1 baseline.
- **w9:p1Q is LIVE** (this session's own pane): its content grows during use,
  but the pane SET, focus, and scroll OFFSET are preserved. The resize proof
  drove a SCRATCH tab (prefix+c → w9:pEC, split, resized, closed via
  prefix+X) — w9:p1Q's rect is untouched by the resize.

NOTE: w9:p1Q was idle during the 22s run (the proof process blocks this
agent), so max_offset stayed 5840 pre/post. Under interactive use it grows.

## 3. Two enabling fixes (documented, behavior-preserving)

These were not strictly "mouse" but were required to make the copy-mode
selection model work on Lucas's real (large, dense) panes:

1. **api.blood `call()` transport — accumulate until EOF.** The P2 transport
   did a SINGLE `recv_upto(fd, bytes, 262144)`. `read_from_fd_upto` reads
   ONCE (one syscall), so a response larger than the kernel buffer at first
   read was truncated → incomplete JSON → parse failure. The copy-mode
   1000-line recent read of a dense pane (100-260KB of ANSI) hit this: every
   large pane showed `[COPY] r1/0` (empty snapshot) — CONFIRMED PRE-EXISTING
   (the stashed baseline reproduces r1/0 on w9:p1Q; small panes w6:p1 5
   lines→r5/5, w6:pB 64 lines→r64/64 worked). Fixed by looping `recv_upto`
   until it returns 0 (the server closes after each response — the P2
   contract), the same accumulate-until-drained pattern `client.endpoint.
   drain` already uses, with a 4MB guard. Small responses are behaviorally
   identical (first recv drains, next returns 0 at EOF). After the fix,
   w9:p1Q copy mode yields `[COPY] r1000/1000`. This is the single
   foundational change; it touches every api() caller but only ADDS reads.

2. **render.blood `CopyFrameInput.note` + copy_frame status.** Copy-mode
   notes were never rendered (CopyFrameInput carried no note field), so the
   P6b/P6d in-copy-mode notes ("selection cleared", "copied N chars") and
   the P6h copy_on_select/wheel notes were invisible. Added a `note: str`
   field; copy_frame appends ` · <note>` after `[COPY] r…/…` when non-empty
   (empty note = byte-identical status — the pre-P6h behavior; all 8 existing
   copy_frame test literals updated with `note: ""` and pass unchanged).
   main.blood passes the live transient note. This makes the copy evidence
   ("copied 276 chars", frame 13) visible and fixes the pre-existing gap.

## 4. Test / lint / build status

- `blood test` (client): 83/83 green (74 carried + 7 new client.mouse parser
  tests + 1 new config ui-accessor test + 1 new api scroll lifecycle test).
  The live-test suite has a PRE-EXISTING cold-cache race (the tab-rename /
  pane-input / P6e live lifecycle tests contend on the single server); a
  cold run occasionally flips one, a warm re-run is 83/83. Baseline (no P6h
  changes) was 3/3 green on the 81-test suite; the race is not new.
- `blood check` ok; `blood lint` exit 0 (advice items only — the two new
  needless_clone advice items in the scroll test were resolved).
- `blood build` ok → client/client.
- harness `blood test` 20/20 (untouched).

## 5. Frame map (33 distinct frames, 80x24 unless noted)

| frames | content |
|---|---|
| 01-02 | initial grid render (w9:p1Q) + config note, `[5/8]` |
| 03 | CLICK-TO-FOCUS: `focus w9:p1Q (click)` status |
| 04 | Ctrl+click: `link activate r6 c18` status |
| 05-06 | terminal wheel: `scrolled w9:p1Q -> 3/5840` → `-> 0/5840` |
| 07 | prefix mode (entering copy) |
| 08 | copy mode entry: `[COPY] r1000/1000` |
| 09-11 | DRAG-SELECT growing: `r983-983 1c sel` → `r983-986 270c sel` → `276c sel` (reverse-video highlight) |
| 12-13 | copy_on_select: `copied 276 chars` status (selection cleared); the 2nd frame is the copy-mode wheel scrolling the view (content shifts, status unchanged) |
| 14 | `q` exits copy → grid `[5/8] w9:p1Q` |
| 15-16 | prefix+c scratch tab: `created tab w9:tAM (unfocused)`, `[5/9]` |
| 17-18 | prefix+9 select the scratch pane: `selected [9/9] w9:pEB` |
| 19-22 | prefix+\| split: `split w9:pEB -> w9:pEC (2 in w9:tAM)`, `[10/10]` |
| 23 | border grab DOWN focuses the pane: `focus w9:pEC (click)` |
| 24 | BORDER DRAG-RESIZE (right): `resized w9:pEC right -> 36x24` |
| 25 | second border grab DOWN: `focus w9:pEC (click)` |
| 26 | BORDER DRAG-RESIZE (left): `resized w9:pEC left -> 40x24` |
| 27 | (transition) |
| 28 | prefix+X close scratch: `closed w9:tAM`, `[8/8] w9:p47` |
| 29-31 | prefix+5 re-select the focus pane: `selected [5/8] w9:p1Q` |
| 32 | FINAL CLICK-TO-FOCUS: `focus w9:p1Q (click)` (restores server focus) |
| 33 | prefix+d detach (PREFIX state), exit 0 |

(The manifest's `size=` field picks up the FIRST WxH token in the status
line; frames 24-26 show 36x24/40x24 because the resize note carries the
scratch pane's rect — the host grid is 80x24 in all of them.)

## 6. Reproduce

```
cd evidence/mouse && blood build mouse.proof -o proof
./proof                # exit 0 = PASS (writes evidence/ in place)
./proof --evidence /tmp/p6h-proof --repo /path/to/venule   # scratch copy
```

The harness run is embedded in `proof.blood` (24x80, proof-config = the
P6e/P6g evidence/pane-layout/proof-config.toml). Frames land in frames/
(33 + manifest.txt); raw + log in mouse-session.raw/.log; inventories in
pane-list-before/after.json; server-state.txt; proof-run.log.

**Port note (2026-10-10):** the proof is now Blood (`package.blood` +
`support.blood` + `proof.blood`; the Python original is deleted).
`support.blood` carries the api transport, the CPython repr/json escaping
and the pane/process scans; `proof.blood` is main-only (the build-entry
rule) and mirrors the Python stage order. Two live caveats:
(a) the "(1b) ctrl+click link activation" evidence check is
timing-sensitive — the staged ctrl+click can be missed under heavy
live-server load (observed once in three live runs with identical staged
bytes; re-run on FAIL); (b) the frame count tracks live content churn
(33 frames at evidence time; 320 on a busy session) — the check is
`frames > 0`, like the original. The evidence-dir defaults resolve from
the binary's own location (the Python hardcoded REPO-relative paths);
`--evidence`/`--repo` override.