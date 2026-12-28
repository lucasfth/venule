# Harness port parity — staged PTY harness (deliverable 4)

P5 ported `harness/pty_harness.py` to Blood: `harness/pty_harness.blood`
(the CLI + event loop), `harness/ptyrun.blood` (scheduling/logging/raw
helpers + the `PtyShim` extern service) and `harness/pty_shim.c` (the
forkpty/poll/TIOCSWINSZ primitives Blood 0.0.25's stdlib lacks — the
client `host_term.c` / terminal-probe `pty_probe.c` shim pattern). This
file documents the parity proof against the Python original.

## Result — parity PASS on every compared dimension

Both harnesses ran the SAME `--at` sequence against the same built client
(`./client`, live herdr server 0.9.5, read-only):

```
--at 1.5:key:n --at 2.5:key:p --at 3.5:resize:100x30 --at 4.5:sigwinch
     --at 5.5:key:s --at 6.0:key:q        (--timeout 12, default 24x80 start)
```

| Dimension | Python | Blood | Verdict |
| --- | --- | --- | --- |
| Exit code | 0 | 0 | identical |
| Structural log lines (start/key/resize/sigwinch/child exited/harness done, timestamps normalized) | 8 lines | 8 lines | **identical** (diff exit 0) |
| Raw PTY capture | 162,977 B | 162,977 B | **byte-identical** (`cmp` exit 0) |
| Replayed frame manifests (7 frames) | manifest.txt | manifest.txt | **identical** |
| Replayed frames (all 7, .txt) | — | — | **byte-identical** (`diff -r` exit 0) |
| Timeout path (`--timeout 2 -- /bin/cat`): ALARM → SIGKILL → 137 → exit 124 | exit 124 | exit 124 | identical normalized lines |
| Bad resize payload (`--at 0.5:resize:bad`) | exit 1 (ValueError) | exit 1 (error message) | identical exit codes |
| SIGWINCH delivery to a trapping shell child | GOT-WINCH + DONE | GOT-WINCH + DONE | identical |

Evidence files (same directory):
- `harness-parity-structural.txt` — both normalized structural logs, the
  diff result, and the timeout-path comparison.
- `harness-parity-raw-frames.txt` — raw sha256s + `cmp`, both manifests,
  frames `diff -r`, edge-case exit codes.

The Python-side outputs were produced from `harness/pty_harness.py` +
`harness/render_capture.py` @ `6590b64` before deletion; the commands
reproduce them from git history.

## CLI contract (unchanged)

`--rows 24`, `--cols 80`, `--timeout 20`, `--log /dev/stderr`, `--raw
PATH`, repeatable `--at SECS:kind:args` (kinds key/resize/sigwinch,
`split(":", 2)` semantics), `REMAINDER cmd` with the leading `--` stripped.
Exit codes: the child's code; 124 on alarm timeout; 2 on argparse-style
errors; 1 on uncaught IO/value errors. Log format `[ ts ] msg` with
CPython `repr()` escaping of payloads (harness/pyargs.blood mirrors
CPython's str/list repr for the stream's character repertoire).

## Two macOS quirks found and fixed during the port (documented)

1. **TIOCSWINSZ on the ptmx master is rejected (ENOTTY) until the slave
   has been opened once.** The Python tool wins this race in practice
   (its post-fork ioctl lands after CPython's child opens the slave); the
   Blood shim therefore sets the size post-fork from Blood as well
   (`pty_harness.blood` main, right after spawn), matching the Python
   ordering. The shim's pre-fork ioctl is kept as best-effort.
2. **`sigfillset` + `sigprocmask(SIG_SETMASK)` BLOCKS every signal** (mask
   bits are the blocked set). The shim's child normalization uses
   `sigfillset` + `SIG_UNBLOCK` (verified empirically: with SIG_SETMASK the
   client never saw SIGWINCH; resize events were silently lost).

## Intentional differences (documented, parity-irrelevant)

- Timestamps: the Blood log rounds elapsed nanoseconds to milliseconds;
  CPython prints the full-precision float (≤ 1ms display drift —
  normalized away in the comparison above).
- Alarm mechanics: CPython fires SIGALRM asynchronously at the timeout;
  the Blood loop checks the deadline deterministically after the drain.
  The observable log sequence (ALARM → kill → 137 → 124) matches.
- `--timeout 0`/negative and NaN timeouts: CPython disables the itimer
  (wait-for-child); the Blood clamping treats them as immediate/0 — an
  edge case outside the committed evidence's usage.
- Error message text on malformed input differs (CPython tracebacks vs
  single-line messages); exit codes match.
- The child's signal state is normalized before exec (unblock all; default
  dispositions for HUP/INT/QUIT/PIPE/ALRM/TERM/CHLD) so the Blood runtime's
  inherited state cannot leak into the client — CPython's child inherits
  CPython's near-default state instead. Observed behavior identical.

## Runtime

~6.0s for the 12s-bounded client session on both harnesses (the schedule,
not the harness, dominates). The Blood harness binary is tracked like
`client/client`.