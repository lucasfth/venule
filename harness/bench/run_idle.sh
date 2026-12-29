#!/usr/bin/env bash
# run_idle.sh — METRIC 2: idle CPU/memory.
#
# Each run: pre snapshot -> attach client (30x100, timeout 17, detach at
# 13.0/13.4) -> sleep 2.5 (attach + settle) -> sample the client pid for
# 10s at 0.5s intervals (ps rss + cumulative cpu time; window CPU% =
# cpu-time delta / wall delta) -> wait for the harness -> post snapshot.
# "Idle" = attached and rendering; the live server may push updates from
# other panes (both clients see identical server state). N default 5.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=harness/bench/lib.sh
source "$ROOT/harness/bench/lib.sh"

N="${1:-5}"
CSV="$BENCH/results-idle.csv"
echo "run,client,window_cpu_pct,peak_rss_kb,mean_interval_cpu_pct,max_interval_cpu_pct,n_samples,exit_code" > "$CSV"

for client in herdr venule; do
  dir="$BENCH/runs/$client/idle"
  mkdir -p "$dir"
  for run in $(seq 1 "$N"); do
    log="$dir/run-$run.log"
    raw="$dir/run-$run.raw"
    samples="$dir/run-$run.samples"
    rm -f "$log" "$raw" "$samples"
    pre="$BENCH/preserve/idle-$client-$run-before"
    post="$BENCH/preserve/idle-$client-$run-after"
    pane_snapshot "$pre"

    client_argv "$client"
    "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 17 \
      --log "$log" --raw "$raw" \
      --at 13.0:key:$'\x02' --at 13.4:key:d \
      -- "${CMD[@]}" >/dev/null 2>&1 &
    hp=$!

    sleep 2.5
    pid="$(harness_pid "$log")"
    if [ -z "$pid" ]; then
      echo "idle $client run-$run: NO PID (client failed to start?)" >&2
      wait "$hp" 2>/dev/null
      echo "$run,$client,NO_PID,0,0,0,0,$(harness_exit_code "$log")" >> "$CSV"
      sleep 1
      continue
    fi
    sample_pid "$pid" 10 0.5 "$samples"
    # stats: window_cpu_pct peak_rss_kb mean_interval max_interval n
    set -- $(cpu_stats "$samples")
    wait "$hp" 2>/dev/null
    ec="$(harness_exit_code "$log")"
    echo "$run,$client,$1,$2,$3,$4,$5,$ec" >> "$CSV"
    echo "idle $client run-$run: window_cpu=$1% peak_rss=${2}KB mean_interval=$3% n=$5 exit=${ec:-?}"

    pane_snapshot "$post"
    pane_preserve_check "$pre" "$post" "idle/$client/$run"
    rc=$?
    if [ "$rc" = "1" ]; then
      echo "ABORT: pane-set drift at $client run-$run (see preservation.log)" >&2
      exit 1
    fi
    sleep 1
  done
done
echo "run_idle: done ($N runs x 2 clients) -> $CSV"