#!/usr/bin/env bash
# run_startup.sh — METRIC 1: startup/attach time-to-first-frame.
#
# Each run: pre-preservation snapshot -> attach the client in a PTY
# (30x100) -> first \x1b[?2026h frame (cross-checked with the first
# >=400B chunk) -> detach via prefix+d -> post snapshot + pane check.
# t=0 is forkpty/execvp (harness Timer.start); identical semantics for
# both clients. N runs per client, default 7.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=harness/bench/lib.sh
source "$ROOT/harness/bench/lib.sh"

N="${1:-7}"
CSV="$BENCH/results-startup.csv"
echo "run,client,t_first_frame_ms,t_first_big_chunk_ms,exit_code" > "$CSV"

for client in herdr venule; do
  dir="$BENCH/runs/$client/startup"
  mkdir -p "$dir"
  for run in $(seq 1 "$N"); do
    log="$dir/run-$run.log"
    raw="$dir/run-$run.raw"
    rm -f "$log" "$raw"
    pre="$BENCH/preserve/startup-$client-$run-before"
    post="$BENCH/preserve/startup-$client-$run-after"
    pane_snapshot "$pre"

    client_argv "$client"
    "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 10 \
      --log "$log" --raw "$raw" \
      --at 7.0:key:$'\x02' --at 7.4:key:d \
      -- "${CMD[@]}" >/dev/null 2>&1

    ff="$(first_frame_ms "$log")"
    fb="$(first_big_chunk_ms "$log")"
    ec="$(harness_exit_code "$log")"
    ff_ms="$(awk -v t="$ff" 'BEGIN{ if (t=="") print "NONE"; else printf "%.1f", t*1000 }')"
    fb_ms="$(awk -v t="$fb" 'BEGIN{ if (t=="") print "NONE"; else printf "%.1f", t*1000 }')"
    echo "$run,$client,${ff_ms},${fb_ms},${ec:-NOCODE}" >> "$CSV"
    echo "startup $client run-$run: first_frame=${ff_ms:-NONE}ms big_chunk=${fb_ms:-NONE}ms exit=${ec:-?}"

    pane_snapshot "$post"
    pane_preserve_check "$pre" "$post" "startup/$client/$run"
    rc=$?
    if [ "$rc" = "1" ]; then
      echo "ABORT: pane-set drift at $client run-$run (see preservation.log)" >&2
      exit 1
    fi
    sleep 1
  done
done
echo "run_startup: done ($N runs x 2 clients) -> $CSV"