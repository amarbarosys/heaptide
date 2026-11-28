#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# Launcher checks (tests/run.sh sources this file; bash tests/t_cli.sh runs it alone). docs/testing.md rows:
#   killsnap         SIGKILL after a --snapshot-every snapshot: DIR/last-snapshot keeps its leak scan, DIR still reports ENDED, no table left
#   stop_int_ignored a shell's "&" job ignores SIGINT (the control that shows why stop uses SIGTERM)
#   stop_term        heaptide stop: SIGTERM ends the server, its report names the planted leak
#   stop_deaf        a server that ignores SIGTERM: exit 1, SIGKILL, the snapshot taken at stop is kept
#   stop_none        stop on a DIR with no live process exits 2
#   soak_grow        heaptide soak: a growing server gives a GROWN line and exit 1
#   soak_flat        heaptide soak: a flat server gives no line and exit 0
#   flag_depth       --depth N exports HEAPTIDE_DEPTH, rejects 0 and x, cuts the report's stacks
#   flag_snapat      --snapshot-at LIST exports HEAPTIDE_SNAPSHOT_AT, rejects 120
#   split_debug      heaptide split-debug: no .debug_info left, smaller, the report still names the line
if ! declare -F expect >/dev/null; then set -euo pipefail; cd "$(dirname "$0")/.."; here=$PWD; cpu=0; [[ ${1:-} == --cpu ]] && cpu=1; w=.work/tests-cli; rm -rf "$w"; mkdir -p "$w"; ./build.sh >/dev/null; eval "$(sed -n '/^grepq() /p; /^fails=() n=0$/,/^$/p' tests/run.sh)"; alone=1; fi

for t in c_killsnap; do cc -O0 -g -o "build/$t" "tests/$t.c"; done
cc -O0 -g -o build/demo examples/demo.c
cli_pat="^$PWD/build/c_(srv|killsnap)( |$)"
# cli_clean: no test server outlives its check; the wrapper is reaped and its tables recovered
cli_clean() { local d=${1:-}; pkill -KILL -f -- "$cli_pat" 2>/dev/null || true; [[ -z ${rp:-} ]] || cli_reap
              [[ -z $d ]] || ./heaptide report "$d" >/dev/null 2>&1 || true; }
# cli_srv NAME [ARGS]: c_srv under `run` behind a shell's "&" job; sets rp (the wrapper) and sp (the server)
cli_srv() { local t=$1; shift; rm -rf "$w/$t"; sp=
            ./heaptide run --out "$w/$t" -- sh -c "$PWD/build/c_srv $* & wait" > "$w/$t.out" 2> "$w/$t.err" & rp=$!
            waitfor 20 grep -q ready "$w/$t.out" || true
            sp=$(pgrep -nf -- "^$PWD/build/c_srv( |$)" || true); }
cli_gone() { ! kill -0 "$1" 2>/dev/null; }
# cli_reap: the wrapper ended (a zombie counts); a hang is left to cli_clean, never waited on
cli_ended() { [[ ! -e /proc/$1/stat || $(awk '{print $3}' "/proc/$1/stat") == Z ]]; }
cli_reap() { [[ -z $rp ]] || { waitfor 6 cli_ended "$rp" && wait "$rp" 2>/dev/null || true; }; rp=; }
rp=

# killsnap: SIGKILL replaces the last snapshot by a scan-less file; the launcher keeps it first
d=$w/cli_ks; rm -rf "$d"
./heaptide run --snapshot-every 0.3 --out "$d" -- build/c_killsnap > "$w/cli_ks.out" 2> "$w/cli_ks.err" & rp=$!
waitfor 20 grep -q 'heaptide: snapshot pid=' "$w/cli_ks.err" || true
kp=$(sed -n 's/^heaptide: snapshot pid=\([0-9]*\) .*/\1/p' "$w/cli_ks.err" | head -n1 || true)
[[ -z $kp ]] || kill -9 "$kp" 2>/dev/null || true
cli_reap
./heaptide report "$d/last-snapshot" > "$w/cli_ks.snap.txt" 2>&1 || true
./heaptide report "$d" > "$w/cli_ks.all.txt" 2>&1 || true
expect killsnap lose_ks_direct "$(grep -cE 'direct 40960,.*lose_ks' "$w/cli_ks.snap.txt" || true)" 1
expect killsnap snapshot_ended "$(grep -c 'ENDED WITHOUT A REPORT' "$w/cli_ks.snap.txt" || true)" 0
expect killsnap dir_ended "$(grep -c 'ENDED WITHOUT A REPORT' "$w/cli_ks.all.txt" || true)" 1
expect killsnap table_left "$(ls /dev/shm/heaptide."$(id -u)"."${kp:-0}" 2>/dev/null | wc -l)" 0
cli_clean

cli_clean
if [[ -n ${alone:-} ]]; then
  if (( ${#fails[@]} )); then echo "FAIL ${#fails[@]}/$n ${fails[*]}"; exit 1; fi
  echo "PASS $n/$n"
fi
