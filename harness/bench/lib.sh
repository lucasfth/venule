#!/usr/bin/env bash
# lib.sh — shared helpers for the herdr-vs-venule client benchmark.
#
# Both clients attach to the SAME live herdr server (never restarted);
# only the client differs. Bash + standard tools only (ps/awk/grep/sed/jq).
#
# Conventions:
#   - Harness logs carry relative timestamps "[  T.TTT] ..." (t=0 at
#     forkpty/execvp); pid is logged on the "start" line (pty_harness
#     patch: pid=${pid}).
#   - First TUI frame marker: the first log chunk containing the literal
#     repr sequence \x1b[?2026h (synchronized-output begin, emitted at
#     the start of every full frame by BOTH clients — verified in the
#     smoke runs). Cross-check: first chunk >= 400B (setup chunks are
#     < 150B; content frames are >= 500B).
#   - CPU sampling: ps -o rss=,time= deltas over a fixed window (ps %cpu
#     is a lifetime average and would dilute the signal).
#   - Preservation: pane list + layout before/after every run; pane set
#     + focused pane must be unchanged. Focus-only drift (Lucas touching
#     the keyboard mid-run) is logged and tolerated; pane-set drift
#     aborts.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
BENCH="$ROOT/evidence/benchmark"
HARNESS="$ROOT/harness/pty_harness"
VENV="$ROOT/client/client"
HERDR_BIN="$HOME/.local/libexec/herdr-patched"
ROWS=30
COLS=100

# Live-server env scrub: the benchmark shells inherit HERDR_* from the
# pi pane, and a bare `herdr-patched` refuses to run nested ("recursive
# descent denied"). Scrub all HERDR_* + TERM_PROGRAM so both clients see
# a clean-terminal environment.
HERDR_CLEAN=(env -u HERDR_ENV -u HERDR_TAB_ID -u HERDR_WORKSPACE_ID \
  -u HERDR_PANE_ID -u TERM_PROGRAM -u HERDR_SOCKET_PATH -u HERDR_BIN_PATH)

mkdir -p "$BENCH/runs" "$BENCH/preserve"

# --- client launch commands -------------------------------------------------

# Usage: client_argv <client> [pane_arg]  -> prints nothing; sets CMD array.
client_argv() {
  local client="$1" pane_arg="${2:-}"
  CMD=("${HERDR_CLEAN[@]}")
  case "$client" in
    herdr) CMD+=("$HERDR_BIN") ;;
    venule)
      CMD+=("$VENV")
      [ -n "$pane_arg" ] && CMD+=("$pane_arg")
      ;;
    *) echo "lib: unknown client '$client'" >&2; return 1 ;;
  esac
}

# --- preservation ------------------------------------------------------------

pane_snapshot() { # $1 = file prefix
  herdr pane list > "$1-list.json" 2>/dev/null
  herdr pane layout > "$1-layout.json" 2>/dev/null
}

pane_ids_of() { # $1 = list.json -> sorted pane ids, one per line
  jq -r '.result.panes[].pane_id' "$1" | sort
}

focused_of() { # $1 = list.json -> focused pane id ("" if none)
  jq -r '[.result.panes[] | select(.focused) | .pane_id][0] // ""' "$1"
}

# pane_preserve_check <before-prefix> <after-prefix> <tag>
# Appends one line to preservation.log; returns 0 ok / 1 pane-set drift /
# 2 unreadable.
pane_preserve_check() {
  local b="$1" a="$2" tag="$3"
  local bi ai bf af
  if [ ! -s "$b-list.json" ] || [ ! -s "$a-list.json" ]; then
    echo "$tag MISSING snapshot files" >> "$BENCH/preservation.log"
    return 2
  fi
  bi="$(pane_ids_of "$b-list.json")"
  ai="$(pane_ids_of "$a-list.json")"
  bf="$(focused_of "$b-list.json")"
  af="$(focused_of "$a-list.json")"
  if [ "$bi" != "$ai" ]; then
    echo "$tag PANESET-DRIFT before=[$(echo $bi | tr '\n' ' ')] after=[$(echo $ai | tr '\n' ' ')]" >> "$BENCH/preservation.log"
    return 1
  fi
  if [ "$bf" != "$af" ]; then
    echo "$tag focus-drift $bf -> $af (pane set ok)" >> "$BENCH/preservation.log"
    return 0 # tolerated: Lucas may have touched focus mid-run
  fi
  echo "$tag ok panes=$(echo $ai | wc -w | tr -d ' ') focus=$af" >> "$BENCH/preservation.log"
  return 0
}

# --- scratch pane lifecycle ---------------------------------------------------

# scratch_create <parent_pane> -> echoes new pane id (one retry on failure;
# the live-API scratch tests are known-flaky per the task brief).
scratch_create() {
  local parent="$1" out pid try
  for try in 1 2; do
    out="$(herdr pane split "$parent" --direction down --no-focus 2>/dev/null)"
    pid="$(printf '%s' "$out" | jq -r '.result.pane.pane_id // empty' 2>/dev/null)"
    if [ -n "$pid" ]; then
      echo "$pid"
      return 0
    fi
    sleep 1
  done
  return 1
}

# scratch_focus <scratch> <parent> -> focuses scratch; verifies; 1 retry.
scratch_focus() {
  local s="$1" p="$2" try got
  for try in 1 2; do
    herdr pane focus --direction down --pane "$p" >/dev/null 2>&1
    sleep 0.3
    herdr pane list > "$BENCH/preserve/.focus-probe.json" 2>/dev/null
    got="$(focused_of "$BENCH/preserve/.focus-probe.json")"
    if [ "$got" = "$s" ]; then
      return 0
    fi
    sleep 0.7
  done
  return 1
}

# scratch_restore_and_close <scratch> <parent> -> focus back to parent,
# close scratch, verify gone + pane count restored. Returns 0 ok.
scratch_restore_and_close() {
  local s="$1" p="$2" try n
  for try in 1 2; do
    herdr pane focus --direction up --pane "$s" >/dev/null 2>&1
    sleep 0.3
    herdr pane close "$s" >/dev/null 2>&1
    sleep 0.5
    if ! herdr pane list 2>/dev/null | jq -e ".result.panes[] | select(.pane_id==\"$s\")" >/dev/null 2>&1; then
      n="$(herdr pane list 2>/dev/null | jq '.result.panes | length')"
      [ "$n" = "8" ] && return 0
    fi
    sleep 1
  done
  return 1
}

# --- harness run helpers ------------------------------------------------------

# extract pid from a harness log ("start ... pid=N at ...").
harness_pid() {
  sed -n 's/.* pid=\([0-9]*\) at.*/\1/p' "$1" | head -1
}

# harness_exit_code <log>
harness_exit_code() {
  grep "child exited code=" "$1" 2>/dev/null | tail -1 | sed 's/.*code=//' | tr -d ' ]'
}

# first_frame_ms <log> -> ms of first \x1b[?2026h chunk ("" if none).
first_frame_ms() {
  grep -F '\x1b[?2026h' "$1" 2>/dev/null | head -1 | awk '{ t=$2; gsub(/\]/,"",t); print t }'
}

# first_big_chunk_ms <log> -> ms of first chunk >= 400B ("" if none).
first_big_chunk_ms() {
  awk '/^\[ *[0-9.]+\] pty</ { s=$3; gsub(/pty<|B>/,"",s); if (s+0>=400) { t=$2; gsub(/\]/,"",t); print t; exit } }' "$1" 2>/dev/null
}

# key_to_output_ms <log> <key-repr> -> ms from the "key <repr>" log line
# to the next pty chunk. <repr> is the python-style repr AS LOGGED,
# including its quotes: "'x'" or "'\x02'". NOKEY/NORES on miss.
key_to_output_ms() {
  local log="$1" krepr="$2"
  awk -v kr="$krepr" '
    /^\[/ && index($0, "] key " kr) > 0 { kt=$2; gsub(/\]/,"",kt); seen=1; next }
    seen && /^\[/ && index($0, "] pty<") > 0 { t=$2; gsub(/\]/,"",t); printf "%.1f\n", (t-kt)*1000; fin=1; exit }
    END { if (!seen) print "NOKEY"; else if (!fin) print "NORES" }
  ' "$log" 2>/dev/null | head -1
}

# --- CPU/RSS sampling ---------------------------------------------------------

# sample_pid <pid> <duration_s> <interval_s> <outfile>
# Lines: "<wall_s> <rss_kb> <ps_time>". Breaks early if the pid is gone.
sample_pid() {
  local pid="$1" dur="$2" int="$3" out="$4"
  local n i=0 t=0 line
  n="$(awk -v d="$dur" -v x="$int" 'BEGIN{ printf "%d", d/x }')"
  : > "$out"
  [ -z "$pid" ] && return 1
  while [ "$i" -lt "$n" ]; do
    line="$(ps -o rss=,time= -p "$pid" 2>/dev/null)"
    [ -z "$line" ] && break
    # shellcheck disable=SC2086
    echo "$t $(echo $line | awk '{print $1, $2}')" >> "$out"
    i=$((i+1))
    sleep "$int"
    t="$(awk -v t="$t" -v d="$int" 'BEGIN{ printf "%.2f", t+d }')"
  done
  [ "$i" -gt 0 ]
}

# cpu_stats <samples-file> -> "window_cpu_pct peak_rss_kb mean_interval_pct
# max_interval_pct n_samples". ps time formats handled: M:SS.xx / H:MM:SS.xx.
cpu_stats() {
  awk '
    function pts(s,  a,n) { n=split(s,a,":"); if (n==2) return a[1]*60+a[2]; if (n==3) return a[1]*3600+a[2]*60+a[3]; return -1 }
    {
      t=$1+0; rss=$2+0; c=pts($3)
      if (c < 0) next
      if (first == "") { first=1; ft=t; fc=c }
      lt=t; lc=c
      if (rss > peak) peak=rss
      if (pt != "") {
        dt=t-pt; dc=c-pc
        if (dt > 0) { pct=dc/dt*100; if (pct<0) pct=0; sum+=pct; cnt++; if (pct>maxp) maxp=pct }
      }
      pt=t; pc=c
    }
    END {
      if (!cnt || lt<=ft) { printf "0.00 %.0f 0.00 0.00 %d\n", peak, cnt }
      else printf "%.2f %.0f %.2f %.2f %d\n", (lc-fc)/(lt-ft)*100, peak, sum/cnt, maxp, cnt+1
    }
  ' "$1" 2>/dev/null
}

# --- churn window frame accounting (metrics 4/5) ------------------------------

# window_frames_bytes <log> <t0> <t1> -> "frames bytes": log chunks within
# [t0,t1] (harness-relative seconds); frames = chunks containing the
# literal \x1b[?2026h frame-begin marker; bytes = sum of chunk sizes.
window_frames_bytes() {
  awk -v t0="$2" -v t1="$3" '
    /^\[ *[0-9.]+\] pty</ {
      t=$2+0; gsub(/\]/,"",$2)
      if (t < t0 || t > t1) next
      s=$3; gsub(/pty<|B>/,"",s); bytes += s+0
      if (index($0, "\\x1b[?2026h") > 0) frames++
    }
    END { printf "%d %d\n", frames, bytes }
  ' "$1" 2>/dev/null
}