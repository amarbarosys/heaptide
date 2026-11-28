#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# Shim checks: the hot path, the host scan, argument registers, attached samples and near-limit
# snapshots. Sourced by tests/run.sh (it keeps the helpers and the counters), or run alone:
#   bash tests/t_shim.sh [--cpu]    # last line PASS n/n or FAIL k/n; --cpu skips the GPU part
# Checks, one docs/testing.md row each:
if ! declare -F expect >/dev/null; then set -euo pipefail; cd "$(dirname "$0")/.."; here=$PWD; cpu=0; [[ ${1:-} == --cpu ]] && cpu=1; w=.work/tests-shim; rm -rf "$w"; mkdir -p "$w"; ./build.sh >/dev/null; eval "$(sed -n '/^grepq() /p; /^fails=() n=0$/,/^$/p' tests/run.sh)"; alone=1; fi

if [[ -n ${alone:-} ]]; then
  scope=""; (( cpu )) && scope=" (cpu only: GPU checks not run)"
  if (( ${#fails[@]} )); then echo "FAIL ${#fails[@]}/$n ${fails[*]}$scope"; exit 1; fi
  echo "PASS $n/$n$scope"
fi
