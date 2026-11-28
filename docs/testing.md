# Testing

`tests/run.sh` builds everything and runs 300 CPU checks (and 9 GPU checks on a ROCm machine) against programs with planted bugs. Where a
standard tool can answer the same question, its answer is the oracle: heaptrack for leaked
allocation counts, LeakSanitizer (`clang -fsanitize=leak`) for the direct/indirect split and
reachability. The script prints `PASS N/N`, or `FAIL k/N <names>` and exits non-zero.

Last CPU pass: 300/300 on Mojo `1.2.0` (v1.5.0). Last pass with the GPU checks: 309/309 on Mojo `1.2.0`,
ROCm 7.2, RX 7900 XTX (v1.5.0, 2026-11-28); before that 239/239 (2026-11-03) with max `26.7.0`; earlier 218/218 on Mojo `1.3.0.dev2026102914` with max `26.8.0.dev2026102914`
(keep both on one nightly date). Mojo 1.2.0 stable builds a report that loses `py::` frames at
`-O3` unless the source avoids `for ... else` (it does since `0ccce85`).

```
tests/run.sh                    # everything, GPU included: PASS N/N
tests/run.sh --cpu              # CPU checks only: PASS 300/300 (cpu only: GPU checks not run)
HEAPTIDE_NO_GPU=1 tests/run.sh  # GPU checks skipped and counted as FAIL
taskset -c 0 tests/run.sh --cpu # one CPU: the signal and snapshot checks poll, never sleep-guess
tools/ci-local.sh               # .github/workflows/cpu.yml's steps in ubuntu:24.04, on HEAD: run before a push
bash tools/skylake-check.sh     # as root on an old CPU without llvm-symbolizer, next to the release tarball and src.tgz
tools/flame-shot.sh DIR [FRAME] # a flame page in headless Chromium: screenshots, no script error, search, inverted total, zoom
GPU_ARCH=gfx90a tests/run.sh    # override the GPU target (default: first gfx* from rocminfo)
```

The suite needs heaptrack, clang with its sanitizer runtime, LLVM (`llvm-symbolizer`), numpy and
Mojo; the GPU part also needs ROCm (`hipcc`). When `gpu-wait` is installed, GPU checks queue
through it.

`.github/workflows/cpu.yml` runs `tests/run.sh --cpu` on ubuntu-24.04 for every push and pull
request. The same steps pass in an `ubuntu:24.04` container (69/69: the debuginfod check runs only
when `DEBUGINFOD_URLS` is set). Container runs found the Ubuntu-only stale-slot bug in the exiting
thread's stack scan and a GCC 13 build break. Before a release, the tarball also runs on a second,
older CPU (it caught a report built for the build machine's CPU) and under WSL2 on Windows.

| program | planted bug | checks |
|---|---|---|
| `c_leak.c` | 100 × 1000 B + 5 B lost | direct = 100005; heaptrack counts 101 leaked allocations; site `lose c_leak.c:3` |
| `c_reach.c` | global → A → A1 reachable; lost B → C | direct 128, indirect 256, equal to LeakSanitizer |
| `c_churn.c` | 1000 temporaries, 100 MiB burst, 50000-allocation loop | temporaries 1001, `temp_site` is the top temporary, `burst_site` the peak, `hot_site` the hotspot |
| `c_grow.c` | 1 KiB lost per ms for 2 s | GROWTH FAIL |
| `c_flat.c` | pool filled, then flat churn | GROWTH PASS, direct 0 |
| `c_steady.c` | 1000 live blocks, one replaced per iteration for 3 s; prints its own RSS and VmSize growth from 1 s to 3 s | heaptide's own memory: both under 1 MiB (normal <= 128 KiB; a shim leaking 64 B per 1024 mallocs grows ~21 MiB) |
| `c_setup.c` | 64 MiB setup over a third of the run, then flat churn | GROWTH PASS (the growth window skips the setup) |
| `c_slow.c` | 64 MiB held, 1 KiB lost per ms (a 3% rise) | GROWTH PASS by default, FAIL with `--growth-limit 1`; `c_setup` still PASSes with that limit |
| `c_mmap.c` | anonymous mappings: lost, partly unmapped, mremapped, reachable; a 1 MiB malloc | direct 1097728, live mmap 57344, the split mapping reported as 2 blocks at `c_mmap.c:12` |
| `c_tls.c` | workers hold the only pointer in a stack slot, in a callee-saved register, and in a thread that blocks every signal | direct 0; LeakSanitizer reports 0 leaks |
| `examples/demo.c` | the README example | direct 12800, indirect 6400, the exact LEAKS lines the README shows |
| `examples/demo.c`, report only | no symbolizer (`HEAPTIDE_SYMBOLIZER=/nonexistent`); a `strip -s` copy `demo_s`; a wrapper `llvm-symbolizer` on `PATH` | `nosym_names`: the note says "functions named from the ELF symbol tables, no lines" and the report names `handle_request`, JSON parses; `nosym_offset`: the stripped copy keeps `[demo_s+0x...]` and `llvm-symbolizer --obj=build/demo OFFSET` answers `handle_request`; the `PATH` copy is the one used |
| `c_dynsym.c` | a `strip -s` shared library whose exported `dyn_lose` loses 10 x 2000 B | `nosym_dynsym`: with no symbolizer the leaked stack ends in `dyn_lose`, named from `.dynsym` (before: `[libdynsym.so+0x1124]`) |
| `c_interior.c` | a block held only by a pointer 16 B in; a leaked block whose child is held at +8 | direct 32, indirect 64, same as LSan |
| `c_realloc.c` | a realloc that fails, then the block is lost | direct 12345 at `c_realloc.c:3` |
| `c_peak.c` | one allocation still in its thread's batch at exit | PEAK 12345 at `c_peak.c:3` |
| `c_dlhang.c` | a thread inside `dl_iterate_phdr` at exit | run exits 0 (deadlocked before) |
| generated `many.c` | 1001 leaking sites | report direct 1001 (1000 before) |
| `c_reserve.c` | 16 MiB PROT_NONE reservation: one chunk committed and kept, one committed then decommitted, one committed and lost, one committed then returned with `madvise`, one returned then reused by a write | live mmap 2097152, direct 1052672 (1 MiB + the reused page) at `c_reserve.c:3` |
| `c_next.c` | `dlsym(RTLD_NEXT, "malloc")` from the program, 4096 B lost through it | direct 4096 (0 when the hook is not a tail call) |
| `c_signal.c` | a lost block, then SIGTERM / SIGINT; once with its own SIGTERM handler; once after `signal(SIGTERM, SIG_DFL)` and `sigaction(SIGTERM, SIG_DFL)` as dash does | report written, exit 143 / 130, direct 4096; own handler: exit 7; reset to default: exit 143, direct 4096, and the program reads `SIG_DFL` back |
| `c_crash.c` | a lost block, then a NULL write / `abort()` / a stack overflow in a second thread; once with its own SIGSEGV handler | report written, exit 139 / 134 / 139, direct 4096; own handler: exit 9 |
| `c_edge.c` | `realloc(p, 0)` (small and mmap-backed), `reallocarray` overflow, `dlsym("hipMalloc")` without HIP, 1 of 2 blocks lost, a reservation's middle page moved and grown, `mremap` over another mapping, a thread's pending updates at the peak, `ulimit -v 1G`, a path with a space | direct 0 / 0, errno 12, NULL, 1 leaked block, live_mmap 8192 / 8192, worker's 258048 B in PEAK, exit 0 with direct 64, source line shown |
| `c_full.c` | 300 call sites under `HEAPTIDE_MAXSTACKS=100`: the stack table fills | stacks 99 (the counter stops at the limit), a `WARN ... stack table full` line from the shim and in the report, JSON `dropped_allocations` 201 |
| `hip_mock.c` | fake `libamdhip64` whose `hipFree` fails | the block stays live (live_gpu 4096) |
| report inputs | truncated `.bin`, impossible counts, `--top` without value, unknown flag, negative `--growth-limit`, a module path with `\\` and `"` | exit 2 each; `--json` parses |
| `c_snapshot.c` | loses 1 KiB every 50 ms for 2 s | `heaptide snapshot` at 1 s exits 0 and the report is read at once (no wait): 0 < direct < 40960; final 40960; the snapshot's block count = direct / 1024 (batched counters flushed); `--snapshot-every` writes >= 2; with `prlimit --nproc=1` (no fork) the in-place snapshot still works and final stays 40960 |
| `c_rtsig.c` | installs its own `SIGRTMAX-2` handler, one idle thread, prints `held`, raises the signal after 3 s | a snapshot in between leaves the program's handler in place (exit 0) and is not skipped |
| `c_sleep.c` | holds 1 MiB from `keep()` in a local, sleeps 2 s, exits 1 if the sleep was cut short | a snapshot during the sleep leaves it intact (exit 0; the v0.1.3 shim: exit 1) and shows `held by: a thread's stack` |
| `hip_tl.c` | mock `libamdhip64` (each allocation keeps 1 MiB more on the device); a site grows 4, 8, 12 MiB 300 ms apart, two streams, one freed | `--gpu-timeline all`: the three steps, two `[stream` rows, the device line ends at 7 MiB; `sites` alone has no stream or device row; off: no section; a bad part exits 2. On the GPU, `hip_leak` with `all` shows the section |
| `c_diff.c` | base: 10 x 1000 B lost at `lose_a`, a 1 MiB peak at `buffer`; `-DEXTRA`: also 10 x 500 B at `lose_b`, a 4 MiB peak, `lose_a` one line lower | `heaptide diff`: NEW `lose_b`, GROWN `buffer` 1.0 -> 4.0 MiB, `lose_a` not listed, exit 1; a run against itself prints nothing, exit 0; `--fail-on none` exit 0; `--json` groups; with no symbolizer (`diff_nosym_names`): NEW `lose_b`, no `lose_a`, exit 1; `diff_nosym_warn`: the unnamed-frames warning is printed exactly when the NEW dir's `--sites` file still holds a `+0x` frame; `diff_stripped_warns`: the same diff on `strip -s` copies of both binaries still warns |
| `cpp_rocr.cpp` | three blocks shaped like the ROCm runtime's one-time allocations (an `AqlQueue` ring, two lost in `__add_to_environ` under `rocprofiler_register`), plus a malloc in a callback run by a function named `hipLaunchHostFunc` and a program-side `__add_to_environ` | the default list drops the 3 (`suppressed ... in 3 blocks`, JSON `suppressed_blocks` 3), the 2 stay; `--no-default-supp` or a missing list file brings all 5 back |
| symbolizer env | a stand-in `llvm-symbolizer` that records its environment, run with `DEBUGINFOD_URLS` set | it never sees the variable (the report fetched debug files itself; with it set a ROCm report waited 90 s) |
| `c_attach.c` | started without heaptide, allows ptrace (`PR_SET_PTRACER_ANY`); once attached: 20 x 256 B into a table reachable only through a block from before attach, 20 x 1000 B lost at `lose_after` | `heaptide attach` exits 0, the program exits 0; leaks at `lose_after`; a GROWTH verdict ending `(attached: whole glibc heap, mallinfo2)` and JSON `growth` a verdict (PASS, FAIL or too short), the table entries `held by: memory from before attach` and not in LEAKS (without the pre-attach roots: 24120 B direct); attach to a process that does not allow ptrace: exit 2 with the Yama hint; built `-z relro,-z now`: the page holding `malloc`'s GOT slot is `r--p` again after attach |
| `c_detach.c` | started without heaptide; once its own `malloc` GOT slot is heaptide's: 20 x 1000 B lost at `lose_before`; once the slot holds libc's `malloc` again: 20 x 1000 B lost at `lose_after`. Built `-z relro,-z now` | `heaptide detach` exits 0, the program exits 0 (it saw its slot return to libc); the GOT page is `r--p` after detach; `lose_before` in LEAKS, `lose_after` nowhere; no report at its exit |
| `c_ownmalloc.c` | exports its own `malloc`/`free` (tagged header over libc; `free` aborts on an untagged block), as Chromium and jemalloc builds do; 200 blocks from before attach freed after it, 200 `strdup` calls after it | attached, the program exits 0 (before the fix: `BAD FREE`, abort); `strdup` sites reported |
| `c_ownlock.c` | exports malloc/free under one error-checking lock and maps large blocks with `mmap` + `madvise` while holding it (as PartitionAlloc does); 64 TLS keys; threads started after heaptide arrives | attached and under `run`, the program exits 0 (before the fix: exit 7, malloc re-entered under its own lock: a thread's first unwind allocated through it) |
| `demo.c` (flame) | the demo's report as `--folded` and as `heaptide flame` | folded leaked bytes = 19,200 and live = 19,328, the shim's own totals; the page holds its data; `tests/flame_check.mjs` runs the page's tree code in node: all four views (normal, inverted, system hidden, both) keep every metric's total, the root's children are kinds, `handle_request` is a frame. The same on `py_mixed` with `py::leak_in_native` |
| `py_mixed.py`, `py_gpu.py` | Python functions that lose a `ctypes` `malloc` (10 x 4 KiB) and a `hipMalloc` (1 MiB, mock library loaded `RTLD_LOCAL`) | under `--py`: the native and the GPU site end in `py::leak_in_native py_mixed.py` / `py::load_weights py_gpu.py`; the GPU block is tracked (1 MiB) |
| `qml_hold.qml` | Qt 6 QML (`qml6 -a core`): 2000 strings held by a JavaScript array for 3 s | a snapshot each second: direct < 4 KiB (192 B; without memfd roots 968,572 B false leaks); runs where `qml6` is installed |
| `c_remap.c` | a reservation grown and moved with `mremap`, then committed | live mmap 2097152, direct 1048576 |
| generated `c20.c` | 20 leaking sites under a shim with a 4-bit stack hash | same site count as the normal shim (19; 8 without the check hash) |
| `c_fork.c` | parent and child each lose a block; the child links a block only from a parent block | child direct 32, parent direct 64 (LSan reports 96 in the child: deliberate) |
| `c_leak.c` under ASan | gcc `-fsanitize=address` (shared runtime); clang's static runtime | gcc build: exact 100005 B and `lose c_leak.c:3`, ASan's own leak report still printed; clang build: the static-ASan warning |
| `c_forkmt.c` | 8 threads swap blocks in shared slots while main forks 200 times; each child leaks 200000 B at `lose_child` (a fresh mapping: a 40 B chunk could reuse an address a dead worker still held) and frees every slot | every child reports exactly 200000 B direct; no site with negative peak bytes |
| `c_cache.c` | global `g_cache` -> table (`make_table`, or `alt_table` with an argument) -> 2000 x 4 KiB entries, nothing freed | no leak; PEAK `add_entry` held by `make_table c_cache.c:7 << global g_cache` (text and `--json` "held"); with the argument the chain names `alt_table` |
| `mojo_heap.mojo` | Mojo: 1000 x Int (8000 B) from `alloc` in `lose()`, never freed (only a scrambled copy of its address escapes) | 8000 B direct at `mojo_heap::lose`; no tcmalloc arena mapped (`live_mmap` 0); the previous shim saw 0 B |
| `py_leak.py` | Python objects and numpy buffers kept alive | PYTHON lines 6 and 7, one row each (two bytecode offsets on line 6 merge); line 7 holds >= 4,096,000 B (numpy's data, via `PyTraceMalloc_Track`); numpy's native frames; output file < 8 MB |
| `py_hold.py` | holds 8 MiB at line 2, prints `held` (tests wait on it, not on the SIGTERM handler), sleeps | `heaptide snapshot`: PYTHON section written while running; SIGTERM: exit 143 and `py_hold.py:2`; SIGTERM during startup: exit 143 and a PYTHON section |
| `self.supp` | suppresses `libAsyncRTRuntimeGlobals.so` (Mojo runtime pool, 2 MiB on large dumps) | `self`: heaptide on its own `heaptide_report` (reporting `demo`), `--fail-on leaks` exits 0 |
| `py_deep.py` | a leak two Python calls deep, `--py-depth 2` | PYTHON site `py_deep.py:4 <- py_deep.py:6` |
| `python -c` under `HEAPTIDE_PY_MEM=1` | 200,000 live tuples, the `--py` live table capped at 1 MiB | exit 0; PYTHON starts with `WARN untracked:` and names the cap (`capped at 1 MiB`) |
| `skills/heaptide/scripts/ht.sh` | `run` on `c_leak`, `prove` against `/usr/bin/true`, `run` into a directory holding another file | the leak line `leak 100000 B cpu lose c_leak.c`; `100005 -> 0 B  lose c_leak.c`; the other file kept |
| `c_kill.c` | 64 MiB at `big_alloc`, then `kill -9`; with an argument it leaves through `_exit()` | `kill -9`: `ENDED WITHOUT A REPORT`, PEAK `67108864 cpu big_alloc c_kill.c`; `_exit()`: a report with a summary line and no ENDED banner (the shim's `_exit` hook); no `/dev/shm/heaptide.*` left |
| `c_kill.c`, report only | the c_kill dir plus a hand-made `last-snapshot/heaptide.<pid>.bin` | `ended_last_snapshot`: the banner shows `its last snapshot, with a leak scan, is kept: heaptide report DIR/last-snapshot` and JSON `"last_snapshot"`; without the dir neither is printed |
| `c_attach.c` (bound) | the same attach run | `before attach:` line; JSON `before_attach_bytes` >= 520 (its holder and table) |
| `hip_leak.hip` | 5 MiB of `hipMalloc` never freed | live GPU 5242880 at `hip_leak.hip:4` |
| `mojo_leak.mojo` | a 4 MiB device buffer leaked | live GPU 4194304 at `mojo_leak.mojo:8` |
| `c_jitmap.c` (anon, memfd) | a page holding `sub rsp,8; movabs rax,malloc; call rax; add rsp,8; ret`, listed as `jit_alloc_fn` in `DIR/perf.<pid>.map`, called 10 times (4096 B lost each) | `jit_anon`, `jit_memfd`: the leaked site reads `jit_alloc_fn` (no `py::` prefix, no `[jit jitpage]`) |
| `c_grow.c`, `c_flat.c` run dirs, report only | copies with header flags |= 16\|512\|1024 and the bytes-before-attach u64 appended (what an attached run with mallinfo2 samples holds) | `attached_growth_fail`: `GROWTH  FAIL ... (attached: whole glibc heap, mallinfo2)`, exit 1 under `--fail-on growth`, JSON `growth_basis` `mallinfo2`; `attached_growth_pass`: PASS, exit 0; `attached_growth_na`: flags 16\|512 only keeps `GROWTH  n/a (attached` |

## Checks that use a negative control

Two paths were also tested by removing them, to show the check can fail:

- Linker-allocated blocks as roots: without the rule, `c_tls` reports 912 B direct (each
  thread's DTV, 304 B per thread).
- The `/proc` stack-pointer fallback for threads that block every signal: without it, `c_tls`
  reports 1024 B direct and scans 3 of 4 threads.
- Pinned host blocks read in the scan: with that part of the shim reverted, `c_hostscan` reports
  38364 B direct and 0 indirect (the 1000 B a held host buffer points at and the 500 B behind a lost
  one count as direct); with it, 36864 and 500.

## Shim and launcher checks (`tests/t_shim.sh`, `tests/t_cli.sh`)

`tests/run.sh` sources every `tests/t_*.sh` at its end; each also runs alone (`bash tests/t_shim.sh
[--cpu]`, `bash tests/t_cli.sh`) with its own `PASS n/n` line.

| check | what it proves |
|---|---|
| `stack_same` | `c_deep.c` (a 50-frame chain, a 20-deep self-recursion, leaks of 100, 200, 300 and 1000 B): sites and folded stacks are byte-identical under the shim and one built with `-DHT_OLD_STACK` |
| `c_hostscan direct` | a fake `libamdhip64` (`hostmock.c`): a reached pinned host buffer is read, an unreached host buffer and a lost device block are direct leaks: 4096 + 32768 B |
| `c_hostscan indirect` | the block only a lost host buffer points at is an indirect leak: 500 B |
| `hip_host` | `hip_host.hip` on the real runtime, the same plant: LEAKS name the lost pinned buffer (4096 B, line 13), the lost device block (32768 B, line 17) and the 500 B behind the buffer as indirect (line 14), not the held ones |
| `c_argsleep direct` | a thread asleep in a raw `read` holds the only pointer to 1 MiB in rsi: the snapshot scans the six argument registers from `/proc/self/task/TID/syscall`: 0 B |
| `c_argsleep slept` | that snapshot did not end the sleep early (exit 0) |
| `c_attheap bit10` | an attached `.bin` header has flag bit 10 (1024) |
| `c_attheap first_sample` | `c_attheap` held 8 MiB before attach: the first sample is at least 8000000 B |
| `c_attheap flat` | it replaced blocks for 1.5 s: max - min of the live column is under 1 MiB |
| `c_attheap growth_pass` | the report judges that attached run: `GROWTH  PASS ... (attached: whole glibc heap, mallinfo2)`, exit 0 under `--fail-on growth` |
| `c_oom snapshot` | `c_oom` at 90% of `HEAPTIDE_MEM_LIMIT=268435456`: a `snapshot pid=` line within 10 s, no `--snapshot-every` |
| `c_oom lose` | a copy of that directory reports `lose` with direct 655360 |
| `c_oom child_oom_adj` | the snapshot child's `oom_score_adj` reads 1000 |
| `c_oom off` | `HEAPTIDE_SNAPSHOT_AT=0`: no snapshot in 4 s |
| `killsnap` | SIGKILL after a `--snapshot-every` snapshot: `DIR/last-snapshot` keeps its leak scan (`lose_ks` 40960 B direct), `DIR` still reports ENDED, no table left |
| `stop_int_ignored` | the control: a shell's `&` job ignores SIGINT |
| `stop_term` | `heaptide stop`: SIGTERM ends the server, exit 0, its report names `lose_srv` 40960 B and no process ENDED WITHOUT A REPORT; run under `sh` (dash on Ubuntu, bash on Arch), then as `stop_term_dash` and `stop_term_bash` |
| `stop_deaf` | a server that ignores SIGTERM: exit 1, SIGKILL after `--grace 1`, `DIR/last-snapshot` names `lose_srv` 40960 B; same three root shells (`stop_deaf_dash`, `stop_deaf_bash`) |

The `_dash` rows need `dash` on the machine: without it `t_cli.sh` prints a SKIP line and does not count them
(Arch has no dash by default). The CI runner has it, and `tools/ci-local.sh` / the `ci-local` iTool run them in
`ubuntu:24.04`. Before the shim fix, `sh` and `dash` failed there (`ended`, and `lose_srv_direct` in `stop_deaf`:
the dash root died with no report, its snapshot went into `last-snapshot` and its stacks hid the server under
QUIET); `bash` passed.
| `stop_none` | `stop` on a DIR with no live process exits 2 |
| `soak_grow` | `heaptide soak DIR --secs 1` on a growing server: a GROWN line naming `lose_grow`, exit 1 |
| `soak_flat` | the same on a flat server: no line, exit 0 |
| `flag_depth` | `--depth N` exports `HEAPTIDE_DEPTH`, rejects 0, 64 and `x`; `--depth 2` cuts the folded stacks to 2 frames |
| `flag_snapat` | `--snapshot-at LIST` exports `HEAPTIDE_SNAPSHOT_AT`, rejects 120, `x` and `50,` |
| `split_debug` | `heaptide split-debug`: no `.debug_info` left, a `.gnu_debuglink`, smaller, and the report still names `lose c_leak.c:3` |

Outside the suite, on the merged tree: `systemd-run --user --scope -p MemoryMax=256M -p MemorySwapMax=0
./heaptide run --out .work/oom -- build/c_oom grow` was OOM-killed (exit 137) after the 85% and 95%
snapshots; `heaptide report .work/oom/last-snapshot` named `lose c_oom.c:10` with 655360 B direct.

## Benchmark

`bench/alloc_bench.c` (8 threads × 1M malloc/free) measures overhead; see the README.
`bench/scan_bench.c` is the exit scan's worst case (1M blocks, every word an interior pointer).
`bench/snap_pause.c` holds 1M live blocks (argument: count) and prints the longest stall it saw; run it under `heaptide run`, call `heaptide snapshot` meanwhile.
`bench/reserve_bench.c` commits and decommits 64 KiB of a 1 GiB reservation 16k times. Measure
the arms interleaved in one sitting at low load. Numbers taken at different load levels do not
compare.
