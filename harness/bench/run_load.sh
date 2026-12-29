#!/usr/bin/env bash
# run_load.sh — METRICS 4+5: load CPU/memory + frame-redraw throughput.
#
# Each run: pre snapshot -> scratch pane (split w9:p12Y down --no-focus)
# -> focus it -> attach client (venule selects the scratch via argument)
# -> sleep 3.0 (settle) -> start a controlled server-state workload:
# one `herdr pane run` on the scratch executing 32 x (echo + sleep 0.25)
# ~= 8s of continuous pane output -> sample the client pid for 8s at
# 0.5s intervals (window CPU% + peak RSS) -> frame accounting on the
# harness log within the churn window [3.4, 11.4] harness-relative s:
# frames = chunks with the \x1b[?2026h frame-begin marker, bytes = sum
# of chunk sizes; bytes_per_frame = redraw cost proxy -> detach at
# 16.0/16.4 -> restore focus, close scratch, verify.
#
# Window alignment is approximate (churn starts ~0.2-0.4s after the
# sleep ends; the CLI round trip is not logged in harness time). Both
# clients get the identical workload, so the comparison holds.
# N default 5.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
# shellcheck source=harness/bench/lib.sh
source "$ROOT/harness/bench/lib.sh"

N="${1:-5}"
CSV="$BENCH/results-load.csv"
echo "run,client,window_cpu_pct,peak_rss_kb,mean_interval_cpu_pct,max_interval_cpu_pct,n_samples,frames,bytes,bytes_per_frame,exit_code,scratch_pane" > "$CSV"

CHURN_WINDOW_T0=3.4
CHURN_WINDOW_T1=11.4

for client in herdr venule; do
  dir="$BENCH/runs/$client/load"
  mkdir -p "$dir"
  for run in $(seq 1 "$N"); do
    log="$dir/run-$run.log"
    raw="$dir/run-$run.raw"
    samples="$dir/run-$run.samples"
    rm -f "$log" "$raw" "$samples"
    pre="$BENCH/preserve/load-$client-$run-before"
    post="$BENCH/preserve/load-$client-$run-after"
    pane_snapshot "$pre"

    scratch="$(scratch_create w9:p12Y)"
    if [ -z "$scratch" ]; then
      echo "load $client run-$run: scratch create FAILED" >&2
      echo "$run,$client,SCRATCH-FAIL,0,0,0,0,0,0,0,NOCODE,-" >> "$CSV"
      sleep 1
      continue
    fi
    scratch_focus "$scratch" w9:p12Y || \
      echo "load $client run-$run: focus FAILED (scratch=$scratch)" >&2
    sleep 1.0

    client_argv "$client" "$scratch"
    "$HARNESS" --rows "$ROWS" --cols "$COLS" --timeout 22 \
      --log "$log" --raw "$raw" \
      --at 16.0:key:$'\x02' --at 16.4:key:d \
      -- "${CMD[@]}" >/dev/null 2>&1 &
    hp=$!

    sleep 3.0
    pid="$(harness_pid "$log")"
    if [ -z "$pid" ]; then
      echo "load $client run-$run: NO PID" >&2
      wait "$hp" 2>/dev/null
      echo "$run,$client,NO_PID,0,0,0,0,0,0,0,$(harness_exit_code "$log"),$scratch" >> "$CSV"
      scratch_restore_and_close "$scratch" w9:p12Y
      sleep 1
      continue
    fi

    # Controlled server-state workload: ~8s of continuous pane output.
    herdr pane run "$scratch" "sh -c 'for i in \$(seq 1 32); do echo CHURN\${i}----------------------------------------; sleep 0.25; done'" >/dev/null 2>&1

    sample_pid "$pid" 8 0.5 "$samples"
    set -- $(cpu_stats "$samples")
    win_cpu="$1" peak_rss="$2" mean_int="$3" max_int="$4" nsamp="$5"

    fb="$(window_frames_bytes "$log" "$CHURN_WINDOW_T0" "$CHURN_WINDOW_T1")"
    frames="$(echo "$fb" | awk '{print $1}')"
    bytes="$(echo "$fb" | awk '{print $2}')"
    bpf="$(awk -v b="$bytes" -v f="$frames" 'BEGIN{ if (f+0==0) print "0.0"; else printf "%.1f", b/f }')"

    wait "$hp" 2>/dev/null
    ec="$(harness_exit_code "$log")"
    echo "$run,$client,$win_cpu,$peak_rss,$mean_int,$max_int,$nsamp,$frames,$bytes,$bpf,$ec,$scratch" >> "$CSV"
    echo "load $client run-$run: cpu=$win_cpu% rss=${peak_rss}KB frames=$frames bytes=$bytes bpf=$bpf exit=${ec:-?}"

    scratch_restore_and_close "$scratch" w9:p12Y || \
      echo "load $client run-$run: scratch restore/close FAILED" >&2
    pane_snapshot "$post"
    pane_preserve_check "$pre" "$post" "load/$client/$run"
    rc=$?
    if [ "$rc" = "1" ]; then
      echo "ABORT: pane-set drift at $client run-$run (see preservation.log)" >&2
      exit 1
    fi
    sleep 1
  done
done
echo "run_load: done ($N runs x 2 clients) -> $CSV"