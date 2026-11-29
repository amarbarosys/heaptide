#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# Launcher checks (tests/run.sh sources this file; bash tests/t_cli.sh runs it alone). docs/testing.md rows:
#   killsnap         SIGKILL after a --snapshot-every snapshot: DIR/last-snapshot keeps its leak scan, DIR still reports ENDED, no table left
#   stop_int_ignored a shell's "&" job ignores SIGINT (the control that shows why stop uses SIGTERM)
#   stop_term        heaptide stop: SIGTERM ends the server, its report names the planted leak, no ENDED banner (root shell: sh, then _dash, _bash)
#   stop_deaf        a server that ignores SIGTERM: exit 1, SIGKILL, the snapshot taken at stop is kept (root shell: sh, then _dash, _bash)
#   stop_none        stop on a DIR with no live process exits 2
#   soak_grow        heaptide soak: a growing server gives a GROWN line and exit 1
#   soak_flat        heaptide soak: a flat server gives no line and exit 0
#   flag_depth       --depth N exports HEAPTIDE_DEPTH, rejects 0 and x, cuts the report's stacks
#   flag_snapat      --snapshot-at LIST exports HEAPTIDE_SNAPSHOT_AT, rejects 120
#   split_debug      heaptide split-debug: no .debug_info left, smaller, the report still names the line
if ! declare -F expect >/dev/null; then set -euo pipefail; cd "$(dirname "$0")/.."; here=$PWD; cpu=0; [[ ${1:-} == --cpu ]] && cpu=1; w=.work/tests-cli; rm -rf "$w"; mkdir -p "$w"; ./build.sh >/dev/null; eval "$(sed -n '/^grepq() /p; /^fails=() n=0$/,/^$/p' tests/run.sh)"; alone=1; fi

for t in c_killsnap c_srv; do cc -O0 -g -o "build/$t" "tests/$t.c"; done
cc -O0 -g -o build/demo examples/demo.c
cli_pat="^$PWD/build/c_(srv|killsnap)( |$)"
# cli_clean: no test server outlives its check; the wrapper is reaped and its tables recovered
cli_clean() { local d=${1:-}; pkill -KILL -f -- "$cli_pat" 2>/dev/null || true; [[ -z ${rp:-} ]] || cli_reap
              [[ -z $d ]] || ./heaptide report "$d" >/dev/null 2>&1 || true; }
# cli_srv NAME [ARGS]: c_srv under `run` behind a shell's "&" job; sets rp (the wrapper) and sp (the server)
# rsh is the root shell: sh is dash on Ubuntu and bash on Arch, so the stop checks also name dash and bash
cli_srv() { local t=$1; shift; rm -rf "$w/$t"; sp=
            ./heaptide run --out "$w/$t" -- "${rsh:-sh}" -c "$PWD/build/c_srv $* & wait" > "$w/$t.out" 2> "$w/$t.err" & rp=$!
            waitfor 20 grep -qs ready "$w/$t.out" || true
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

# stop_int_ignored: the control; kill -INT does nothing to a job a shell started with "&"
cli_srv cli_int; d=$w/cli_int
[[ -z $sp ]] || kill -INT "$sp" 2>/dev/null || true
alive=1; [[ -n $sp ]] && waitfor 1 cli_gone "$sp" && alive=0
expect stop_int_ignored alive "$alive" 1
cli_clean "$d"

# stop checks per root shell: dash resets SIGTERM after the shim armed it and leaves by _exit(), so a dash root once wrote no report
cli_stops() { local rsh=$1 sfx=$2 rc d
  # stop_term: SIGTERM, root last, the report names the leak
  cli_srv "cli_term$sfx"; d=$w/cli_term$sfx; rc=0
  ./heaptide stop "$d" > "$w/cli_term$sfx.stop" 2>&1 || rc=$?
  expect "stop_term$sfx" exit "$rc" 0
  expect "stop_term$sfx" server_gone "$(if [[ -n $sp ]] && cli_gone "$sp"; then echo 1; else echo 0; fi)" 1
  cli_reap
  ./heaptide report "$d" > "$w/cli_term$sfx.txt" 2>&1 || true
  # c_srv's 40 KiB leak is under the report's QUIET line while the shell holds the most stacks: the JSON lists every process
  ./heaptide report "$d" --fail-on none --json > "$w/cli_term$sfx.json" 2>/dev/null || true
  expect "stop_term$sfx" lose_srv_direct "$(grep -c '"exe":"[^"]*/c_srv","cmdline":"[^"]*","root":false,"direct":40960,.*lose_srv' "$w/cli_term$sfx.json" || true)" 1
  expect "stop_term$sfx" ended "$(grep -c 'ENDED WITHOUT A REPORT' "$w/cli_term$sfx.txt" || true)" 0
  expect "stop_term$sfx" message "$(grep -c 'heaptide: stopped; report with: heaptide report' "$w/cli_term$sfx.stop" || true)" 1
  cli_clean "$d"

  # stop_deaf: SIGTERM ignored; SIGKILL after the grace, the snapshot taken at stop survives
  cli_srv "cli_deaf$sfx" deaf; d=$w/cli_deaf$sfx; rc=0
  ./heaptide stop "$d" --grace 1 > "$w/cli_deaf$sfx.stop" 2>&1 || rc=$?
  expect "stop_deaf$sfx" exit "$rc" 1
  expect "stop_deaf$sfx" names_last_snapshot "$(( $(grep -cF "$d/last-snapshot" "$w/cli_deaf$sfx.stop" || true) > 0 ))" 1
  expect "stop_deaf$sfx" server_gone "$(if [[ -n $sp ]] && cli_gone "$sp"; then echo 1; else echo 0; fi)" 1
  cli_reap
  ./heaptide report "$d/last-snapshot" > "$w/cli_deaf$sfx.txt" 2>&1 || true
  expect "stop_deaf$sfx" lose_srv_direct "$(grep -cE 'direct 40960,.*lose_srv' "$w/cli_deaf$sfx.txt" || true)" 1
  cli_clean "$d"
}
cli_stops sh ""
if command -v dash >/dev/null; then cli_stops dash _dash; else echo "heaptide-tests: SKIP stop_term_dash stop_deaf_dash: dash is not installed (ci-local runs them in ubuntu:24.04)" >&2; fi
cli_stops bash _bash

# stop_none: nothing alive in DIR
mkdir -p "$w/cli_none"; rc=0
./heaptide stop "$w/cli_none" > "$w/cli_none.stop" 2>&1 || rc=$?
expect stop_none exit "$rc" 2
expect stop_none message "$(grep -c "no live process" "$w/cli_none.stop" || true)" 1

# soak: two labelled snapshots N seconds apart, then a diff
cli_srv cli_sg grow; d=$w/cli_sg; rc=0
./heaptide soak "$d" --secs 1 > "$w/cli_sg.txt" 2>&1 || rc=$?
expect soak_grow exit "$rc" 1
expect soak_grow grown_line "$(grep -cE 'GROWN.*lose_grow|lose_grow.*GROWN' "$w/cli_sg.txt" || true)" 1
./heaptide stop "$d" > /dev/null 2>&1 || true
cli_clean "$d"
cli_srv cli_sf; d=$w/cli_sf; rc=0
./heaptide soak "$d" --secs 1 > "$w/cli_sf.txt" 2>&1 || rc=$?
expect soak_flat exit "$rc" 0
expect soak_flat lines "$(grep -cE 'GROWN|NEW' "$w/cli_sf.txt" || true)" 0
# a labelled snapshot holds every traced process (shell root and c_srv), not only the first to answer
expect soak_label files "$(find "$d/soak-a" -maxdepth 1 -name 'heaptide.*.bin' | wc -l)" 2
./heaptide stop "$d" > /dev/null 2>&1 || true
cli_clean "$d"

# flag_depth: HEAPTIDE_DEPTH from --depth, 1..63, and the stacks of the report are cut to it
d=$w/cli_depth; rc=0
expect flag_depth export "$(./heaptide run --depth 3 --out "$d" -- sh -c 'echo $HEAPTIDE_DEPTH' 2>/dev/null || true)" 3
for v in 0 x 64; do rc=0; ./heaptide run --depth "$v" --out "$d" -- true > /dev/null 2>&1 || rc=$?; expect flag_depth "reject_$v" "$rc" 2; done
frames() { ./heaptide report "$1" --fail-on none --folded leaked 2>/dev/null | awk -F';' '{ if (NF - 2 > m) m = NF - 2 } END { print m + 0 }' || true; }
./heaptide run --depth 2 --out "$d" -- build/demo > /dev/null 2>&1 || true
f2=$(frames "$d")
expect flag_depth frames_le_2 "$(( f2 >= 1 && f2 <= 2 ))" 1
./heaptide run --out "$d" -- build/demo > /dev/null 2>&1 || true
f0=$(frames "$d")
expect flag_depth default_frames_gt_2 "$(( f0 > 2 ))" 1

# flag_snapat: only the export is proved here (the shim's reading of it belongs to the shim checks)
d=$w/cli_snapat
expect flag_snapat export "$(./heaptide run --snapshot-at 50,90 --out "$d" -- sh -c 'echo $HEAPTIDE_SNAPSHOT_AT' 2>/dev/null || true)" 50,90
for v in 120 x 50,; do rc=0; ./heaptide run --snapshot-at "$v" --out "$d" -- true > /dev/null 2>&1 || rc=$?; expect flag_snapat "reject_$v" "$rc" 2; done

# split_debug: the lines move to BIN.debug; the executable shrinks and the report still names the line
sd=$w/cli_sd; mkdir -p "$sd"; cc -O0 -g -o "$sd/c_leak" tests/c_leak.c; before=$(stat -c %s "$sd/c_leak"); rc=0
./heaptide split-debug "$sd/c_leak" > "$w/cli_sd.out" 2>&1 || rc=$?
expect split_debug exit "$rc" 0
expect split_debug debug_info "$(readelf -S "$sd/c_leak" 2>/dev/null | grep -c '\.debug_info' || true)" 0
expect split_debug smaller "$(( $(stat -c %s "$sd/c_leak") < before ))" 1
expect split_debug debuglink "$(readelf -S "$sd/c_leak" 2>/dev/null | grep -c '\.gnu_debuglink' || true)" 1
./heaptide run --out "$sd/out" -- "$sd/c_leak" > /dev/null 2>&1 || true
./heaptide report "$sd/out" > "$sd/report.txt" 2>&1 || true
expect split_debug line "$(( $(grep -c 'lose c_leak.c:3' "$sd/report.txt" || true) > 0 ))" 1

cli_clean
if [[ -n ${alone:-} ]]; then
  if (( ${#fails[@]} )); then echo "FAIL ${#fails[@]}/$n ${fails[*]}"; exit 1; fi
  echo "PASS $n/$n"
fi
