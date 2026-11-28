#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# Shim checks: the hot path, the host scan, argument registers, attached samples and near-limit
# snapshots. Sourced by tests/run.sh (it keeps the helpers and the counters), or run alone:
#   bash tests/t_shim.sh [--cpu]    # last line PASS n/n or FAIL k/n; --cpu skips the GPU part
# Checks, one docs/testing.md row each:
# | stack_same | `c_deep` (a 50-frame chain, a 20-deep self-recursion, leaks of 100, 200, 300 and 1000 B): the report's sites and folded stacks are byte-identical under the shim and one built with `-DHT_OLD_STACK` |
# | c_hostscan direct | a fake `libamdhip64` (`hostmock.c`) and `c_hostscan`: a reached pinned host buffer is read (the block behind its first word is no leak), an unreached host buffer and a lost device block are direct leaks: 4096 + 32768 B |
# | c_hostscan indirect | the block only a lost host buffer points at is an indirect leak: 500 B |
# | hip_host | `hip_host.hip` on the real runtime, the same plant: the report's LEAKS name the lost pinned buffer (4096 B direct, line 13), the lost device block (32768 B, line 17) and the 500 B behind the buffer as indirect (line 14), and not the 1000 B behind the held buffer nor the held device block |
# | c_argsleep direct | a thread asleep in a raw `read` holds the only pointer to 1 MiB in rsi: the snapshot scans the six argument registers from `/proc/self/task/TID/syscall`, so the block is no leak: 0 B |
# | c_argsleep slept | the snapshot did not end that sleep early (exit 0) |
# | c_attheap bit10 | an attached `.bin` header has flag bit 10 (1024): the samples' live column is the whole heap |
# | c_attheap first_sample | `c_attheap` held 8 MiB before attach: the first sample is at least 8000000 B |
# | c_attheap flat | it replaced blocks for 1.5 s: max - min of the live column is under 1 MiB |
# | c_attheap growth_pass | the report judges that attached run: `GROWTH  PASS ... (attached: whole glibc heap, mallinfo2)`, exit 0 under `--fail-on growth` |
# | c_oom snapshot | `c_oom` at 90% of `HEAPTIDE_MEM_LIMIT=268435456`: a `snapshot pid=` line within 10 s, no `--snapshot-every` |
# | c_oom lose | a copy of that directory reports `lose` with direct 655360 |
# | c_oom child_oom_adj | the snapshot child's `oom_score_adj` reads 1000 (held with `HEAPTIDE_TEST_SNAPHOLD_MS`) |
# | c_oom off | `HEAPTIDE_SNAPSHOT_AT=0`: no snapshot in 4 s |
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

# c_hostscan: a reached host block is read, an unreached one in the INDIRECT pass, a device block never
mkdir -p build/hm && cc -shared -fPIC -o build/hm/libamdhip64.so tests/hostmock.c &&
  cc -O0 -g -o build/c_hostscan tests/c_hostscan.c -Lbuild/hm -lamdhip64 -Wl,-rpath,"$here/build/hm"
run c_hostscan -- build/c_hostscan
expect c_hostscan direct "$(sum c_hostscan direct)" 36864
expect c_hostscan indirect "$(sum c_hostscan indirect)" 500

# hip_host: the same plant against real HIP (queued through gpu-wait when it is installed)
if (( cpu )); then
  :
elif [[ ${HEAPTIDE_NO_GPU:-} == 1 ]]; then
  bad hip_host "skipped (HEAPTIDE_NO_GPU=1)"
else
  arch=${GPU_ARCH:-$(rocminfo 2>/dev/null | grep -om1 'gfx[0-9a-f]*' || true)}
  queue=(); command -v gpu-wait >/dev/null && queue=(gpu-wait run --priority 90 --vram 1 --timeout 120 --label heaptide-tests --)
  GPU_BARE_ALLOW=1 timeout 120 /opt/rocm/bin/hipcc -g --offload-arch="$arch" -o build/hip_host tests/hip_host.hip 2> "$w/hipcc_host.err" ||
    bad hip_host "build failed ($w/hipcc_host.err)"
  rm -rf "$w/hip_host"
  "${queue[@]}" bash -c "cd '$here' && ./heaptide run --out $w/hip_host -- build/hip_host 2> $w/hip_host.err" >/dev/null 2>&1 || true
  ./build/heaptide_report "$w/hip_host" --fail-on none --top 5 > "$w/hip_host.txt" 2>&1 || true
  lk=$(sed -n '/^LEAKS/,/^GROWTH/p' "$w/hip_host.txt")
  hh=ok
  for pat in "(direct 32768, indirect 0, 1 blocks) gpu  plant() hip_host.hip:17" "(direct 4096, indirect 0, 1 blocks) host  plant() hip_host.hip:13" \
             "(direct 0, indirect 500, 1 blocks) cpu  plant() hip_host.hip:14"; do
    grep -qF -- "$pat" <<<"$lk" || hh="missing '$pat'"
  done
  grep -qE 'hip_host\.hip:(10|11|15):' <<<"$lk" && hh="a held block is listed as a leak"
  expect hip_host leaks "$hh" ok
fi

# c_argsleep: a sleeping thread's six argument registers are roots (no ptrace, no signal)
cc -O2 -g -pthread -o build/c_argsleep tests/c_argsleep.c
rm -rf "$w/c_argsleep"; ./heaptide run --out "$w/c_argsleep" -- build/c_argsleep > "$w/c_argsleep.out" 2> "$w/c_argsleep.err" & p=$!
waitfor 20 grep -qs held "$w/c_argsleep.out" || true; ./heaptide snapshot "$w/c_argsleep" >/dev/null 2>&1
waitfor 20 grep -qs "heaptide: snapshot pid" "$w/c_argsleep.err" || true
rc=0; wait $p || rc=$?
expect c_argsleep direct "$(sum c_argsleep direct)" 0
expect c_argsleep slept "$rc" 0

# c_attheap: attached samples are the whole heap (mallinfo2 plus tracked host and mmap bytes)
cc -O0 -g -o build/c_attheap tests/c_attheap.c
rm -rf "$w/c_attheap"; build/c_attheap > "$w/c_attheap.pid" 2> "$w/c_attheap.err" & p=$!
waitfor 20 test -s "$w/c_attheap.pid" || true
./heaptide attach "$(head -1 "$w/c_attheap.pid")" --out "$w/c_attheap" 2> "$w/c_attheap.attach" || true
wait $p || true
bin=$(ls "$w"/c_attheap/heaptide.*.bin 2>/dev/null | head -1 || true)
expect c_attheap bit10 "$(( $(od -An -tu8 -j48 -N8 "${bin:-/dev/null}" 2>/dev/null || echo 0) & 1024 ))" 1024
lv=$(./build/heaptide_report "$w/c_attheap" --flame-data --fail-on none 2>/dev/null | jq -r '.[0].samples.cpu | "\(.[0]) \(max - min)"' || true)
lv=${lv:-0 99999999999}  # no samples: both fail
(( ${lv%% *} >= 8000000 )) && ok "c_attheap first_sample=${lv%% *}" || bad c_attheap "first_sample '${lv%% *}', want >= 8000000 ($w/c_attheap)"
(( ${lv##* } < 1048576 )) && ok "c_attheap flat=${lv##* }" || bad c_attheap "flat: live column moved ${lv##* } B, want < 1 MiB ($w/c_attheap)"
rc=0; ./build/heaptide_report "$w/c_attheap" --fail-on growth > "$w/c_attheap.txt" 2>&1 || rc=$?
grep -qE "^GROWTH  PASS .*\(attached: whole glibc heap, mallinfo2\)$" "$w/c_attheap.txt" && (( rc == 0 )) && ok "c_attheap growth_pass" || bad c_attheap "growth_pass: rc=$rc ($w/c_attheap.txt)"

# c_oom: a snapshot when the process nears its memory limit; the child dies first in an OOM kill
cc -O0 -g -o build/c_oom tests/c_oom.c
rm -rf "$w/c_oom"; HEAPTIDE_MEM_LIMIT=268435456 HEAPTIDE_TEST_SNAPHOLD_MS=20000 ./heaptide run --out "$w/c_oom" -- build/c_oom > "$w/c_oom.out" 2> "$w/c_oom.err" & p=$!
waitfor 30 grep -qs full "$w/c_oom.out" || true
waitfor 10 grep -qs "snapshot pid=" "$w/c_oom.err" || true
snap=no; grep -qs "snapshot pid=" "$w/c_oom.err" && snap=yes
expect c_oom snapshot "$snap" yes
rm -rf "$w/c_oom_copy"; cp -r "$w/c_oom" "$w/c_oom_copy"
expect c_oom lose "$(./build/heaptide_report "$w/c_oom_copy" --fail-on none 2>/dev/null | grep -F 'lose c_oom.c' | grep -cF 'direct 655360,' || true)" 1
op=$(head -1 "$w/c_oom.out"); kid=$(pgrep -P "$op" | head -1 || true)
expect c_oom child_oom_adj "$(cat "/proc/${kid:-0}/oom_score_adj" 2>/dev/null || echo none)" 1000
pkill -KILL -P "$op" 2>/dev/null || true; kill -TERM "$op" 2>/dev/null || true; wait $p 2>/dev/null || true
rm -rf "$w/c_oom_off"; HEAPTIDE_MEM_LIMIT=268435456 HEAPTIDE_SNAPSHOT_AT=0 ./heaptide run --out "$w/c_oom_off" -- build/c_oom > "$w/c_oom_off.out" 2> "$w/c_oom_off.err" & p=$!
waitfor 30 grep -qs full "$w/c_oom_off.out" || true; sleep 4
expect c_oom off "$(grep -c 'snapshot pid=' "$w/c_oom_off.err" || true)" 0
kill -TERM "$(head -1 "$w/c_oom_off.out")" 2>/dev/null || true; wait $p 2>/dev/null || true

if [[ -n ${alone:-} ]]; then
  scope=""; (( cpu )) && scope=" (cpu only: GPU checks not run)"
  if (( ${#fails[@]} )); then echo "FAIL ${#fails[@]}/$n ${fails[*]}$scope"; exit 1; fi
  echo "PASS $n/$n$scope"
fi
