#!/usr/bin/env python3
"""Staged PTY harness for venule acceptance runs (PROGRESS.md pattern).

Feeds keys AFTER render starts, alarm-guards every run, and drives resize
with TIOCSWINSZ + SIGWINCH. Captures all PTY output to a log with relative
timestamps so grid renders, navigation, resize and quit are auditable.

Usage:
  pty_harness.py [--rows R] [--cols C] [--timeout S] [--log PATH]
                 -- cmd arg ...
                 [--at SECS key BYTES] [--at SECS resize COLS ROWS]
                 [--at SECS sigwinch]

Repeat --at in any order; each is scheduled at an absolute delay from start.
Exits with the child's exit code, or 124 on alarm timeout.
"""
import os
import sys
import pty
import time
import signal
import struct
import fcntl
import termios
import select
import argparse


def now_rel(t0):
    return time.monotonic() - t0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--rows", type=int, default=24)
    ap.add_argument("--cols", type=int, default=80)
    ap.add_argument("--timeout", type=float, default=20.0)
    ap.add_argument("--log", default="/dev/stderr")
    ap.add_argument("--raw", default="", help="also write raw PTY bytes here")
    ap.add_argument("--at", action="append", default=[],
                    help="SECS:kind:args  kind=key|resize|sigwinch")
    ap.add_argument("cmd", nargs=argparse.REMAINDER)
    args = ap.parse_args()

    if args.cmd and args.cmd[0] == "--":
        args.cmd = args.cmd[1:]
    if not args.cmd:
        ap.error("no command")

    # Parse --at specs into (delay, kind, payload).
    events = []
    for spec in args.at:
        parts = spec.split(":", 2)
        if len(parts) < 2:
            ap.error(f"bad --at spec: {spec}")
        delay = float(parts[0])
        kind = parts[1]
        payload = parts[2] if len(parts) > 2 else ""
        events.append((delay, kind, payload))
    events.sort(key=lambda e: e[0])

    logf = open(args.log, "a")
    rawf = open(args.raw, "wb") if args.raw else None

    def log(msg):
        line = f"[{now_rel(t0):7.3f}] {msg}"
        logf.write(line + "\n")
        logf.flush()
        sys.stderr.write(line + "\n")

    pid, master = pty.fork()
    if pid == 0:
        # Child: become the command; stdin/stdout/stderr are the PTY.
        os.execvp(args.cmd[0], args.cmd)
        os._exit(127)

    t0 = time.monotonic()

    # Set the initial window size on the master; propagates to the slave.
    fcntl.ioctl(master, termios.TIOCSWINSZ,
                struct.pack("HHHH", args.rows, args.cols, 0, 0))
    log(f"start {args.cmd!r} at {args.cols}x{args.rows}")

    timed_out = False

    def on_alarm(signum, frame):
        nonlocal timed_out
        timed_out = True
        log("ALARM timeout")
        try:
            os.kill(pid, signal.SIGKILL)
        except ProcessLookupError:
            pass

    signal.signal(signal.SIGALRM, on_alarm)
    signal.setitimer(signal.ITIMER_REAL, args.timeout)

    ev_idx = 0
    buf = b""
    exit_code = None

    def drain(deadline):
        """Read whatever is available until deadline; echo to log."""
        nonlocal buf, ev_idx
        while True:
            timeout = max(0.0, deadline - time.monotonic())
            r, _, _ = select.select([master], [], [], timeout)
            if not r:
                break
            try:
                data = os.read(master, 65536)
            except OSError:
                break
            if not data:
                break
            # Log printable chunks; keep raw for the record.
            buf += data
            if rawf is not None:
                rawf.write(data)
            try:
                text = data.decode("utf-8", "replace")
            except Exception:
                text = repr(data)
            log(f"pty<{len(data)}B> {text!r}")

    # Feed events and drain between them.
    while True:
        # Next event deadline (or timeout).
        if ev_idx < len(events):
            deadline = min(t0 + events[ev_idx][0], t0 + args.timeout)
        else:
            deadline = t0 + args.timeout

        drain(deadline)

        # Fire any events whose delay has passed.
        while ev_idx < len(events) and now_rel(t0) >= events[ev_idx][0]:
            delay, kind, payload = events[ev_idx]
            ev_idx += 1
            if kind == "key":
                os.write(master, payload.encode("utf-8"))
                log(f"key {payload!r}")
            elif kind == "resize":
                cols_s, rows_s = payload.split("x")
                cols, rows = int(cols_s), int(rows_s)
                fcntl.ioctl(master, termios.TIOCSWINSZ,
                            struct.pack("HHHH", rows, cols, 0, 0))
                try:
                    os.kill(pid, signal.SIGWINCH)
                except ProcessLookupError:
                    pass
                log(f"resize {cols}x{rows} + SIGWINCH")
            elif kind == "sigwinch":
                try:
                    os.kill(pid, signal.SIGWINCH)
                except ProcessLookupError:
                    pass
                log("sigwinch")

        # Reap the child.
        done_pid, status = os.waitpid(pid, os.WNOHANG)
        if done_pid == pid:
            if os.WIFEXITED(status):
                exit_code = os.WEXITSTATUS(status)
            elif os.WIFSIGNALED(status):
                exit_code = 128 + os.WTERMSIG(status)
            log(f"child exited code={exit_code}")
            break

        if time.monotonic() >= t0 + args.timeout:
            break

    # Final drain.
    drain(time.monotonic() + 0.3)

    signal.setitimer(signal.ITIMER_REAL, 0)

    if exit_code is None:
        # Child may have exited right as we broke out; try once more.
        try:
            done_pid, status = os.waitpid(pid, 0)
            if os.WIFEXITED(status):
                exit_code = os.WEXITSTATUS(status)
            elif os.WIFSIGNALED(status):
                exit_code = 128 + os.WTERMSIG(status)
        except ChildProcessError:
            exit_code = 0
        log(f"child exited code={exit_code}")

    if timed_out:
        exit_code = 124

    log(f"harness done exit={exit_code}")
    logf.close()
    if rawf is not None:
        rawf.close()
    sys.exit(exit_code if exit_code is not None else 124)


if __name__ == "__main__":
    main()