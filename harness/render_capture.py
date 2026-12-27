#!/usr/bin/env python3
"""Replay a raw PTY capture into cell grids and emit each distinct frame.

Minimal xterm-model VT handling: \\x1b[H home, \\x1b[2J clear, CR, LF,
deferred auto-wrap, printable codepoints; other escapes skipped. Each
render_once writes home + one full-screen frame, so \\x1b[H delimits frames:
the grid is snapshotted at every \\x1b[H (holding the previous frame) and at
EOF. Consecutive identical frames are deduped and all-blank frames dropped.

Each frame's size is detected from its bottom-border status line ("WxH") and
the grid trimmed to it, so frames captured at a generous replay size come out
at their true dimensions. Selection ("[i/n]") is read for the manifest.

Usage:
  render_capture.py --raw CAPTURE --rows R --cols C --out DIR [--prefix P]
"""
import argparse
import os
import re
import sys

STATUS_RE = re.compile(r"(\d+)x(\d+)")
SEL_RE = re.compile(r"\[(\d+)/(\d+)\]")


def replay(stream, rows, cols, snapshots):
    grid = [[" "] * cols for _ in range(rows)]
    x = y = 0
    pending = False
    i = 0
    n = len(stream)

    def snap():
        snapshots.append([row[:] for row in grid])

    while i < n:
        ch = stream[i]
        if ch == "\x1b":
            i += 1
            if i < n and stream[i] == "[":
                i += 1
                j = i
                while j < n and not (stream[j].isalpha() or stream[j] == "~"):
                    j += 1
                params = stream[i:j]
                seq = stream[j] if j < n else ""
                i = j + 1
                if seq in ("H", "f"):
                    if params in ("", "1;1", ";1"):
                        snap()
                    x = y = 0
                    pending = False
                elif seq == "J":
                    grid = [[" "] * cols for _ in range(rows)]
                # other CSI sequences: ignored
            elif i < n and stream[i] == "]":
                # OSC ... terminated by BEL or ESC \
                i += 1
                while i < n and stream[i] not in ("\x07", "\x1b"):
                    i += 1
                if i < n and stream[i] == "\x1b":
                    i += 2
            else:
                i += 1
            continue
        if ch == "\r":
            x = 0
            pending = False
            i += 1
            continue
        if ch == "\n":
            y += 1
            if y >= rows:
                y = rows - 1
            pending = False
            i += 1
            continue
        # printable codepoint
        if pending:
            y += 1
            if y >= rows:
                y = rows - 1
            x = 0
            pending = False
        if x < cols:
            grid[y][x] = ch
        if x == cols - 1:
            pending = True
        else:
            x += 1
        i += 1
    snap()


def frame_size(grid):
    """Detect (rows, cols) from the bottom-border status line; else used region."""
    # Find a line starting with the bottom-border corner.
    for row in grid:
        line = "".join(row)
        if line.startswith("└"):
            m = STATUS_RE.search(line)
            if m:
                return int(m.group(2)), int(m.group(1))  # (rows, cols) from WxH
    # Fallback: trim to the used region.
    last_row = -1
    last_col = -1
    for ri, row in enumerate(grid):
        for ci, ch in enumerate(row):
            if ch != " ":
                last_row = max(last_row, ri)
                last_col = max(last_col, ci)
    if last_row < 0:
        return 0, 0
    return last_row + 1, last_col + 1


def trim(grid, rows, cols):
    return [row[:cols] + [" "] * max(0, cols - len(row)) for row in grid[:rows]]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--raw", required=True)
    ap.add_argument("--rows", type=int, default=40, help="replay height (generous)")
    ap.add_argument("--cols", type=int, default=120, help="replay width (generous)")
    ap.add_argument("--out", required=True)
    ap.add_argument("--prefix", default="frame")
    args = ap.parse_args()

    with open(args.raw, "rb") as f:
        stream = f.read().decode("utf-8", "replace")

    snapshots = []
    replay(stream, args.rows, args.cols, snapshots)

    os.makedirs(args.out, exist_ok=True)
    manifest = []
    prev = None
    idx = 0
    for grid in snapshots:
        # Drop all-blank frames.
        if all(ch == " " for row in grid for ch in row):
            continue
        rows, cols = frame_size(grid)
        if rows == 0 or cols == 0:
            continue
        grid = trim(grid, rows, cols)
        key = tuple(tuple(row) for row in grid)
        if key == prev:
            continue  # dedupe consecutive identical frames
        prev = key
        idx += 1
        text = "\n".join("".join(row) for row in grid)
        sel = SEL_RE.search(text)
        sel_str = f" sel={sel.group(0)}" if sel else ""
        fname = f"{args.prefix}-{idx:02d}-{cols}x{rows}.txt"
        with open(os.path.join(args.out, fname), "w") as f:
            f.write(text + "\n")
        manifest.append(f"{fname}{sel_str} size={cols}x{rows}")

    with open(os.path.join(args.out, "manifest.txt"), "w") as f:
        f.write("\n".join(manifest) + "\n")
    print(f"emitted {idx} distinct frame(s) to {args.out}")
    for line in manifest:
        print("  " + line)


if __name__ == "__main__":
    main()