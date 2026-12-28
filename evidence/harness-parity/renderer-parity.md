# Harness port parity — renderer (deliverable 2)

P5 ports the two Python harness tools to Blood. This file documents the
renderer parity proof: `harness/render_capture.blood` (+ `harness/vt.blood`,
`harness/pyargs.blood`) vs the deleted `harness/render_capture.py`, on the
two committed evidence streams.

## Result

**Byte-identical frames on both streams.** `diff -r` of the Python and Blood
output trees exits 0 with no output; the per-side sha256 listings match
(6 files/stream for attach, 27 files/stream for integration, manifest
included).

| Stream | Input | Frames | diff -r | sha256 lists |
| --- | --- | --- | --- | --- |
| attach | `evidence/attach-session.raw` (135,101 B) | 5 + manifest | exit 0, no output | identical |
| integration | `evidence/integration/integration-session.raw` (798,074 B) | 26 + manifest | exit 0, no output | identical |

Full command lines and sha256 listings:
`renderer-parity-attach.txt`, `renderer-parity-integration.txt` (same
directory).

Triple-check beyond the required Python↔Blood diff: the Python-side outputs
also match the COMMITTED frames bit-for-bit —
`evidence/frames/attach-01..05` (prefix-normalized) and
`evidence/integration/frames/integration-01..26` + manifest (prefix
`integration` → `frame`). The Blood tool therefore reproduces the committed
P2/P3b/P4 evidence exactly, not just the Python tool.

## Commands (as run)

```
cd harness
python3 render_capture.py --raw ../evidence/attach-session.raw \
  --out /tmp/venule-parity/py-attach
~/.blood/bin/blood run harness.render_capture -- \
  --raw ../evidence/attach-session.raw --out /tmp/venule-parity/blood-attach
diff -r /tmp/venule-parity/py-attach /tmp/venule-parity/blood-attach   # exit 0

python3 render_capture.py --raw ../evidence/integration/integration-session.raw \
  --out /tmp/venule-parity/py-integration
~/.blood/bin/blood run harness.render_capture -- \
  --raw ../evidence/integration/integration-session.raw \
  --out /tmp/venule-parity/blood-integration
diff -r /tmp/venule-parity/py-integration /tmp/venule-parity/blood-integration   # exit 0
```

The Python tools were deleted only after this proof passed (deliverable 5);
the commands above reproduce the Python side from `6590b64`
(`git show 6590b64:harness/render_capture.py`).

## CLI contract (unchanged)

`--raw` required, `--rows` default 40, `--cols` default 120, `--out`
required, `--prefix` default `frame`. `--name value` and `--name=value`
forms, unique-prefix abbreviation, exit 2 on argparse-style errors, exit 0
on success, exit 1 on uncaught IO (as before). Frame emission rules
(home-delimited snapshots, all-blank drop, consecutive dedupe, status-line
WxH size detection + trim, `[i/n]` manifest selection) are transcriptions
of the Python tool and unit-tested in `harness/vt.blood` +
`harness/pyargs.blood` (`blood test` 12/12 at the parity commit).

## Intentional differences (documented, parity-relevant)

None affect the committed streams (both valid UTF-8, ASCII-digit status
lines). Approximations carried in the Blood port:

- `\d` scanners are ASCII-only (CPython `re` also matches other Unicode Nd
  digits; the client emits ASCII digits only).
- The CSI final-byte scan uses `std.text.is_alphabetic` (Unicode Alphabetic
  property) instead of CPython `str.isalpha`; identical on ASCII.
- Invalid UTF-8 in `--raw` decodes via `std.text.from_utf8_lossy`
  (Unicode Table 3-7 replacement) instead of CPython's `errors="replace"`;
  identical on the committed streams (verified valid UTF-8), differing only
  in exotic malformed-sequence replacement counts.
- `rows`/`cols` <= 0 is not refused (the Python tool crashes on its
  `grid[-1]` path instead).

## Runtime

Blood render: ~1.1s for the 135KB stream, ~0.4s for the 798KB stream
(warm toolchain cache; includes the replay). The Python tool was faster on
the large stream (~0.12s) — both far inside any harness budget.