#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# Shim checks: the hot path, the host scan, argument registers, attached samples and near-limit
# snapshots. Sourced by tests/run.sh (it keeps the helpers and the counters), or run alone:
#   bash tests/t_shim.sh [--cpu]    # last line PASS n/n or FAIL k/n; --cpu skips the GPU part
# Checks, one docs/testing.md row each:
# | stack_same | `c_deep` (a 50-frame chain, a 20-deep self-recursion, leaks of 100, 200, 300 and 1000 B): the report's sites and folded stacks are byte-identical under the shim and one built with `-DHT_OLD_STACK` |
if ! declare -F expect >/dev/null; then set -euo pipefail; cd "$(dirname "$0")/.."; here=$PWD; cpu=0; [[ ${1:-} == --cpu ]] && cpu=1; w=.work/tests-shim; rm -rf "$w"; mkdir -p "$w"; ./build.sh >/dev/null; eval "$(sed -n '/^grepq() /p; /^fails=() n=0$/,/^$/p' tests/run.sh)"; alone=1; fi

# stack_same: the O(d) repeat cut and the per-thread memo give the sites the nested loop gave
cc -O1 -g -o build/c_deep tests/c_deep.c
cc -O2 -g -fPIC -shared -fvisibility=hidden -DHT_OLD_STACK -o build/libheaptide_old.so shim/heaptide.c -lunwind -ldl -lpthread 2>/dev/null
for v in new old; do
  so=$here/build/libheaptide.so; [[ $v == old ]] && so=$here/build/libheaptide_old.so
  rm -rf "$w/deep_$v"; mkdir -p "$w/deep_$v"
  LD_PRELOAD=$so HEAPTIDE_OUT=$here/$w/deep_$v build/c_deep 2>/dev/null || true
  ./build/heaptide_report "$w/deep_$v" --fail-on none --sites "$w/deep_$v.sites" > /dev/null 2>&1 || true
  for m in leaked allocated; do { ./build/heaptide_report "$w/deep_$v" --fail-on none --folded $m 2>&1 || true; } | sed 's/ ([0-9]*);/;/' > "$w/deep_$v.$m"; done
done
same=same
for f in sites leaked allocated; do cmp -s "$w/deep_new.$f" "$w/deep_old.$f" || same=differ; done
(( $(wc -l < "$w/deep_new.leaked") == 4 )) || same=no-leaks  # the four planted leaks, so the files are not both empty
expect deep stack_same "$same" same

if [[ -n ${alone:-} ]]; then
  scope=""; (( cpu )) && scope=" (cpu only: GPU checks not run)"
  if (( ${#fails[@]} )); then echo "FAIL ${#fails[@]}/$n ${fails[*]}$scope"; exit 1; fi
  echo "PASS $n/$n$scope"
fi
