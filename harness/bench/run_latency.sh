#!/usr/bin/env bash
# run_latency.sh — METRIC 3: input->response latency.
#
# Each run: pre snapshot -> create a scratch pane (split w9:p12Y down,
# --no-focus) -> focus it -> attach the client (venule also gets the
# scratch pane id as its selection argument; herdr routes bare keys to
# the server-focused pane, venule to its client-side selection — both
# end at pane.send_text on the scratch) -> at t=5.0 inject one printable
# key 'x' through the PTY -> measure from the harness "key 'x'" log line
# to the next rendered PTY chunk -> detach at 8.0/8.4 -> restore focus
# -> close the scratch -> verify pane set + focus.
#
# t=5.0 (not the original t=3.0): venule's startup note (note_ticks=30,
# every 3rd 33ms tick) expires at ~3.0-3.3s — the t=3.0 injection collided
# with that expiry, so the measured "input response" bundled the note-
# expiry frame (footer note->hint + mode bar->surface border, ~280B) on
# top of the echo cell-diff (the 387B artifact; evidence/perf-latency/).
# t=5.0 measures the input-response path alone, for both clients.
#
# The path measured (identical server-side for both clients):
#   PTY write -> client read -> key dispatch -> send_text API -> server
#   -> shell echo -> server push -> client redraw. Client-side deltas
#   are what differs. Venule's redraw poll (33ms idle tick; a 4ms hot
#   window for 200ms after input) may add up to one poll cycle;
#   herdr is push-driven. N default 5.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=harness/bench/lib.sh
source "$ROOT/harness/bench/lib.sh"

N="${1:-5}"
CSV="$BENCH/results-latency.csv"
echo "run,client,latency_ms,exit_code,scratch_pane" > "$CSV"

for client in herdr venule; do
  dir="$BENCH/runs/$client/latency"
  mkdir -p "$dir"
  for run in $(seq 1 "$N"); do
    log="$dir/run-$run.log"
    raw="$dir/run-$run.raw"
    rm -f "$log" "$raw"
    pre="$BENCH/preserve/latency-$client-$run-before"
    post="$BENCH/preserve/latency-$client-$run-after"
    pane_snapshot "$pre"

    scratch="$(scratch_create w9:p12Y)"
    if [ -z "$scratch" ]; then
      echo "latency $client run-$run: scratch create FAILED" >&2
      echo "$run,$client,SCRATCH-FAIL,NOCODE,-" >> "$CSV"
      sleep 1
      continue
    fi
    if ! scratch_focus "$scratch" w9:p12Y; then
      echo "latency $client run-$run: focus FAILED (scratch=$scratch)" >&2
    fi
    sleep 1.0 # let the scratch shell settle before the client attaches

    client_argv "$client" "$scratch"
    "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 12 \
      --log "$log" --raw "$raw" \
      --at 5.0:key:x --at 8.0:key:$'\x02' --at 8.4:key:d \
      -- "${CMD[@]}" >/dev/null 2>&1

    lat="$(key_to_output_ms "$log" "'x'")"
    ec="$(harness_exit_code "$log")"
    echo "$run,$client,${lat:-NONE},${ec:-NOCODE},$scratch" >> "$CSV"
    echo "latency $client run-$run: ${lat:-NONE}ms exit=${ec:-?} scratch=$scratch"

    scratch_restore_and_close "$scratch" w9:p12Y || \
      echo "latency $client run-$run: scratch restore/close FAILED" >&2
    pane_snapshot "$post"
    pane_preserve_check "$pre" "$post" "latency/$client/$run"
    rc=$?
    if [ "$rc" = "1" ]; then
      echo "ABORT: pane-set drift at $client run-$run (see preservation.log)" >&2
      exit 1
    fi
    sleep 1
  done
done
echo "run_latency: done ($N runs x 2 clients) -> $CSV"