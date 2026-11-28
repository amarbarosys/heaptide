#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# bench/deep.sh: stack_raw() on a 48-frame stack. The normal shim against one built with
# -DHT_OLD_STACK (the nested repeat check, no per-thread memo), 7 interleaved rounds on bench/deep_bench.c:
# "same" (one leaf site) and "mix" (two alternate: the memo never hits). Prints the medians in seconds
# and new/old; exit 1 when same is above 0.85 or mix above 1.00. DEEP_CPU=N pins every run to core N.
set -euo pipefail
cd "$(dirname "$0")/.."
b=.work/bench; mkdir -p "$b"; export TMPDIR=$PWD/$b
cc -O1 -g -o "$b/deep_bench" bench/deep_bench.c || { echo "FAIL build: deep_bench" >&2; exit 1; }
for v in new old; do
  cc -O2 -g -fPIC -shared -fvisibility=hidden $([[ $v == old ]] && echo -DHT_OLD_STACK) -o "$b/lib_$v.so" shim/heaptide.c -lunwind -ldl -lpthread ||
    { echo "FAIL build: $b/lib_$v.so" >&2; exit 1; }
done
pin=(); [[ -n ${DEEP_CPU:-} ]] && pin=(taskset -c "$DEEP_CPU")
for arm in same mix; do for v in new old; do : > "$b/t_${v}_$arm"; done; done
for r in 1 2 3 4 5 6 7; do for arm in same mix; do for v in new old; do
  "${pin[@]}" bench/arm.sh "$b/lib_$v.so" "$b/deep_bench" $([[ $arm == mix ]] && echo mix) | awk '$1 == "wall" { print $2 }' >> "$b/t_${v}_$arm"
done; done; done
rc=0
for arm in same mix; do
  n=$(sort -n "$b/t_new_$arm" | sed -n 4p); o=$(sort -n "$b/t_old_$arm" | sed -n 4p)
  lim=$([[ $arm == same ]] && echo 0.85 || echo 1.00)
  ratio=$(awk -v n="$n" -v o="$o" 'BEGIN { printf "%.2f", n / o }')
  printf "%-4s old %5.2f s  new %5.2f s  new/old %s (limit %s)\n" "$arm" "$o" "$n" "$ratio" "$lim"
  awk -v r="$ratio" -v l="$lim" 'BEGIN { exit !(r > l) }' && { echo "FAIL deep $arm: new/old $ratio above $lim" >&2; rc=1; }
done
exit $rc
