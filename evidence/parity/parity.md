# P6a interactive INPUT parity — proof under the Blood PTY harness

Mission: venule P6a — interactive INPUT parity (key -> pane -> rendered echo).
Design and grounding: `DESIGN-p6a-input-parity.md` (repo root). Live server
herdr 0.9.5, protocol 22, NEVER restarted. Client: `client/client` built from
main + P6a changes (blood 0.0.25).

## Result — the full loop is proven for text, special keys and enter

Two harness runs, both exit 0, both against scripted scratch only:

### Run 1 — input parity (`parity-session.log` / `.raw`)

```
harness/pty_harness --rows 40 --cols 100 --timeout 15 \
  --log evidence/parity/parity-session.log \
  --raw evidence/parity/parity-session.raw \
  --at 2.0:key:$'echo hello-1798450017\r' \
  --at 4.5:key:abc \
  --at 4.9:key:$'\x1b[D' \
  --at 5.2:key:$'\x1b[D' \
  --at 5.5:key:X \
  --at 5.8:key:$'\r' \
  --at 8.5:key:q \
  -- client/client w9:p5Z
```

Scratch: `herdr tab create --no-focus --label venule-p6a-parity` -> tab
`w9:t2B`, pane `w9:p5Z` (server focus untouched at w9:p1Q throughout).

The rendered frame (replayed from the raw capture; `frames/frame-11-80x24.txt`,
identical in frames 09/10/11) shows the complete loop — key -> send_text /
send_keys -> pane PTY -> shell -> pane.read -> render:

```
┌─ venule · w9:p5Z · [9/9] · lucasfreytorreshanson@lucas-ma ───────────────────┐
│ ➜ config    main ⇡12  echo hello-1798450017                            │
│ hello-1798450017                                                             │
│ ➜ config    main ⇡12  aXbc                                             │
│ zsh: command not found: aXbc                                                 │
│ ➜ config    main ⇡12 ✘                                                   │
```

What each line proves:

1. `echo hello-1798450017` + `\r`: every printable character crossed as
   `pane.send_text {pane_id, text}` and the CR as `pane.send_keys
   {pane_id, ["enter"]}`; the shell executed it and the OUTPUT
   `hello-1798450017` appears in venule's render. Full loop proven.
2. `abc` + left + left + `X` + `\r`: the two ESC [ D arrows crossed as
   `pane.send_keys {pane_id, ["left"]}` and reached zle — the cursor moved
   between `a` and `b`, so the executed line is `aXbc`, NOT `abcX` (which is
   what no-arrow input would produce). `zsh: command not found: aXbc`
   confirms enter executed the edited line. Special-key delivery proven.

API-level double-check (`api-verification.txt`, `herdr pane read w9:p5Z
--source visible --lines 14` — the pane's real terminal state, independent
of venule's render):

```
➜ config    main ⇡12  echo hello-1798450017
hello-1798450017
➜ config    main ⇡12  aXbc
zsh: command not found: aXbc
```

The client logged zero `ERR pane.*` and zero `no pane input` notes during the
run (grep counts: 0/0) — every forwarded key was accepted by the server.

Marker note: the proof marker avoids `n/p/s/q` because the legacy P2 direct
aliases consume those before pass-through (documented P2 behavior, preserved
per the task guardrail; herdr itself has no bare q/n/p/s bindings, so this is
a documented venule deviation — DESIGN §4).

### Run 2 — alias regression (`alias-session.log` / `.raw`)

```
harness/pty_harness --rows 24 --cols 80 --timeout 10 \
  --log evidence/parity/alias-session.log \
  --raw evidence/parity/alias-session.raw \
  --at 1.5:key:n --at 2.5:key:p --at 3.5:key:q \
  -- client/client
```

Exit 0. Observed selection transitions in the render: `[1/9] w6:p1` ->
`[2/9] w6:pG` (n cycles next, 29 frames) -> `[1/9] w6:p1` (p cycles back,
72 frames) -> q quits cleanly. The legacy aliases and the status line are
unaffected by pass-through.

### 30Hz redraw

Frame cadence in `parity-session.log`: consecutive renders at 2.742/2.776/
2.810/2.845/2.879/2.914/2.983/3.017... — ~34ms apart (~29-30Hz), versus the
pre-P6a 100ms tick. Refresh-on-input: the loop re-reads the selected pane at
the end of every iteration, so a forwarded key's echo lands within one tick
(≤33ms + pane.read round-trip).

### Preservation audit

`preservation-before.txt` vs `preservation-after.txt` (and the tab pairs):
**byte-identical** — 8 panes, identical pane_id sets, focus w9:p1Q, 2 tabs
(EcoRay + Personal), scratch tab `w9:t2B` closed and verified gone, zero
scratch leaks, server never restarted, no pane killed/resized/refocused.
(The `blood test` live tests' own scratch tabs were likewise closed and
verified by their identity-based assertions.)

## Known harness/client size quirk (pre-existing, not a P6a regression)

The client rendered at its 24x80 fallback instead of the harness's 40x100:
the client's startup size query races the harness's post-fork TIOCSWINSZ, and
on macOS the slave reports 0x0 until a resize lands (documented quirk #1 in
`evidence/harness-parity/harness-parity.md`; verified directly:
`pty_harness --rows 40 --cols 100 -- sh -c 'stty size'` prints `0 0`). The
Python original behaved identically (P5 parity was byte-identical); P5 used
24x80 defaults, which masked the discrepancy. The input loop proof is
size-independent — the frames above are the client's actual output.

## Evidence files

- `parity-session.log` / `parity-session.raw` — run 1 harness log + raw PTY
  capture (the log and the harness stderr echo are byte-identical; the
  redundant `2>` captures were removed).
- `frames/frame-NN-80x24.txt` — run 1 replayed frames (render_capture);
  frames 09-11 carry the proof content, frame-11 is the quoted frame.
- `api-verification.txt` — API-level pane.read double-check.
- `alias-session.log` / `alias-session.raw` — run 2 alias regression.
- `preservation-before.txt`, `preservation-after.txt`,
  `preservation-before-tabs.txt`, `preservation-after-tabs.txt` — audit.