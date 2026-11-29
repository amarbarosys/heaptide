# heaptide

<!-- badges -->
[![cpu](https://github.com/amarbarosys/heaptide/actions/workflows/cpu.yml/badge.svg?branch=main)](https://github.com/amarbarosys/heaptide/actions/workflows/cpu.yml) [![release](https://github.com/amarbarosys/heaptide/actions/workflows/release.yml/badge.svg)](https://github.com/amarbarosys/heaptide/actions/workflows/release.yml) [![latest release](https://img.shields.io/github/v/release/amarbarosys/heaptide)](https://github.com/amarbarosys/heaptide/releases/latest) [![license](https://img.shields.io/github/license/amarbarosys/heaptide)](https://github.com/amarbarosys/heaptide/blob/main/LICENSE) [![checks](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/amarbarosys/heaptide/badges/checks.json)](https://github.com/amarbarosys/heaptide/actions/workflows/cpu.yml)
<!-- /badges -->


heaptide finds leaks in CPU, GPU (HIP and Mojo) and Python programs in one pass, without
rebuilding them. On an 8-thread malloc benchmark it runs 12x faster than heaptrack with 6.7x less
added memory. On every planted leak in its test suite, its direct/indirect split matches
LeakSanitizer's. It also sees HIP device and pinned host memory, Mojo's GPU buffers included,
which no other leak tool we know of covers on ROCm.

```
heaptide run [--gpu] [--py] [--py-depth N] [--depth N] [--every MS] [--snapshot-every S] [--snapshot-at LIST]
             [--gpu-timeline PARTS] [--no-children | --only NAME[,NAME]] [--out DIR] -- CMD...
heaptide snapshot DIR [--label NAME]                   every traced process writes its report now (NAME keeps them in DIR/NAME)
heaptide diff BASE NEW [--fail-on new|grown|none] [--json] [--top N]   exit 1 on a new leak site
heaptide attach PID [--out DIR]                        a running process, no restart (gdb; sudo under Yama 1)
heaptide detach DIR                                    a last snapshot, then the process runs on untracked
heaptide stop DIR [--grace S]                          SIGTERM every traced process, root last, then SIGKILL after S s; a snapshot first
heaptide soak DIR --secs N [--fail-on new|grown|none]  two snapshots N s apart, then diff (a verdict for a process that never ends)
heaptide split-debug BIN                               debug info into BIN.debug: BIN at its plain size, the lines stay in the report
heaptide flame DIR [-o OUT.html] [--open]              every call path as an interactive flame graph, one offline page
heaptide report DIR [--json] [--top N] [--per N] [--supp FILE] [--no-default-supp] [--fail-on any|leaks|growth|none]
                    [--growth-limit MIB] [--folded leaked|live|peak|allocated|temporaries] [--kernels KERNEL_TRACE.csv] [--gui]
```

## Capabilities

| Capability | Command | Platform |
|---|---|---|
| Find leaks in a command (malloc family, mmap) | `heaptide run -- ./prog` | x86-64 Linux, glibc 2.34+ |
| Trace only some child processes | `heaptide run --only NAME -- CMD` | x86-64 Linux |
| Read the report (leaks, growth, peak, hotspots, temporaries) | `heaptide report DIR` | x86-64 Linux |
| Machine-readable report, one object per process | `heaptide report DIR --json` | x86-64 Linux |
| Budget gate: exit 1 on growth over a MiB limit | `heaptide report DIR --fail-on growth --growth-limit 16` | x86-64 Linux |
| Compare two runs, exit 1 on a new leak site | `heaptide diff BASE NEW --fail-on new` | x86-64 Linux |
| Leak verdict for a process that never ends (two snapshots, then diff) | `heaptide soak DIR --secs 60` | x86-64 Linux |
| End a server with a leak scan: snapshot, SIGTERM, SIGKILL after a grace | `heaptide stop DIR --grace 30` | x86-64 Linux |
| A leak-scanned snapshot before the OOM killer (85% and 95% of the limit by default) | `heaptide run --snapshot-at 85,95 -- ./prog` | x86-64 Linux, a cgroup v2 memory limit |
| Debug info out of the binary, lines kept in the report | `heaptide split-debug BIN` | ELF, objcopy or llvm-objcopy |
| Folded stacks for speedscope, flamegraph.pl or inferno | `heaptide report DIR --folded leaked` | x86-64 Linux |
| Interactive flame graph in one offline HTML file ([details](#every-call-path-at-once-heaptide-flame)) | `heaptide flame DIR --open` | Any browser; file made on x86-64 Linux |
| GPU memory: HIP, Mojo GPU and pinned host buffers ([details](#gpu-and-python-need-one-flag-each)) | `heaptide run --gpu -- ./prog` | AMD ROCm/HIP, tested on gfx1100 |
| Python allocations by source line ([details](#gpu-and-python-need-one-flag-each)) | `heaptide run --py -- python3 app.py` | CPython, GIL builds, x86-64 Linux |
| Memory of an Android app over time, no root ([details](#an-android-package-no-root)) | `heaptide android PKG --serial S --secs 30` | Android over adb; arm64 phone tested, Fire TV Stick 4K in docs |
| Compare two Android runs ([details](#an-android-package-no-root)) | `heaptide android-diff DIR_A DIR_B` | Android over adb |

## One report answers five questions

[`examples/demo.c`](examples/demo.c) loses one 128 B node, and the 64 B child it points to, on
every 10th of 1000 requests:

```
$ cc -O0 -g -o demo examples/demo.c
$ ./heaptide run --every 50 -- ./demo
heaptide: pid=1377460 direct=12800 indirect=6400 live_cpu=19328 ... threads=1/1
$ ./heaptide report .work/heaptide --top 3
== heaptide pid 1377460  exe .../demo  stacks 3  samples 42 every 50 ms
LEAKS  direct 12.5 KiB  indirect 6.25 KiB
  12.5 KiB (direct 12800, indirect 0, 100 blocks) cpu  handle_request demo.c:9:13
  6.25 KiB (direct 0, indirect 6400, 100 blocks) cpu  handle_request demo.c:10:13
GROWTH  PASS  slope 9.1171 KiB /s  over window 15.063 KiB
PEAK (live at peak)
   12800   cpu    handle_request demo.c:9:13
   6400   cpu    handle_request demo.c:10:13
   128   cpu    main demo.c:15:11
HOTSPOTS (allocations)
   1000   cpu    handle_request demo.c:9:13
   1000   cpu    handle_request demo.c:10:13
   1   cpu    main demo.c:15:11
TEMPORARIES (alloc then free)
   900   cpu    handle_request demo.c:10:13
```

- **LEAKS**: what was never freed, split the way LeakSanitizer splits it. The node held by the
  global `cache` is reachable and not listed. Each lost child is *indirect*: only a lost node
  points to it.
- **GROWTH**: whether live memory keeps rising after setup. It passes here because 19 KiB over
  two seconds is under the 64 KiB threshold.
- **PEAK**: which sites held memory at the moment of the peak, and under each, who holds it now:
  `held by: make_table c_cache.c:7 << global g_cache`, the chain from a global or a thread's
  stack down to the site. Growth that is still reachable (a cache, a queue) gets its owner named.
- **HOTSPOTS**: which sites allocate most often.
- **TEMPORARIES**: which allocations are freed straight after, with nothing in between.

A fifth section, **PYTHON**, appears with `--py`: still-allocated memory by Python source line.
The report exits 1 because there are leaks (`--fail-on` picks what counts).

`--gui` shows the same report in a window, the wheel scrolls. `./build.sh` builds it (`build/heaptide_gui`, imkit) only
when imkit is checked out next to this repo (`../mojo/mojo-libs/libs/imkit`, or the older `../mojo/mojo-imkit`; `IMKIT=` overrides); the CLI never needs it.

![heaptide report --gui on examples/demo.c](docs/img/gui.png)

## Every call path at once: `heaptide flame`

![heaptide flame: a Python program's allocations, Python frames inside CPython's native stacks](docs/img/flame.png)

`heaptide flame DIR --open` turns a report into one HTML file: no network, nothing to install,
safe to attach to a ticket. Width is bytes. Switch between leaked, live, peak, allocated and
temporaries; flip to an inverted view (each allocating function at the root, all its callers
merged); hide libc and runtime frames; search with a regex and see how many bytes match; click to
zoom. Python functions (`py::`), JIT code, GPU and mmap allocations keep their own colors, and the
memory timeline and PYTHON lines sit beside the graph.

It stays fast on large profiles: only boxes at least a third of a pixel wide are drawn, so a
redraw costs about the same at 10,000 and 300,000 nodes (1.4-2.6 ms in headless Chromium). For
speedscope, `flamegraph.pl` or inferno, `heaptide report DIR --folded leaked` prints the same
stacks as folded lines.

## Install

The release tarball needs no Mojo: Linux x86-64, glibc 2.34 or newer, and `libunwind`
(`libunwind8` on Debian/Ubuntu, `libunwind` on Arch/Fedora).

```
curl -LO https://github.com/amarbarosys/heaptide/releases/download/v1.0.1/heaptide-v1.0.1-linux-x86_64.tar.gz
tar xzf heaptide-v1.0.1-linux-x86_64.tar.gz && cd heaptide-v1.0.1-linux-x86_64 && ./heaptide run -- CMD...
```

## Build from source

You need Linux x86-64, a C compiler, `libunwind` and Mojo 1.2 or newer for the report (tested on 1.2.0 and nightly 1.3.0.dev2026102914; in `./.venv`,
on `PATH`, or `MOJO=`; `./.venv` wins over `PATH`). For file:line the report needs `llvm-symbolizer`: it uses
`$HEAPTIDE_SYMBOLIZER`, then the one on `PATH`, then ROCm's. Without any, sites show module names
only.

```
./build.sh          # -> build/libheaptide.so, build/heaptide_report (report built for x86-64-v2, not the build CPU)
```

GPU targets need ROCm/HIP. Python mode hooks CPython's own allocators (no `tracemalloc`).

## GPU and Python need one flag each

- `--gpu` sets `MODULAR_DEVICE_CONTEXT_MEMORY_MANAGER_SIZE=0` and
  `MODULAR_DEVICE_CONTEXT_HOST_MEMORY_MANAGER_SIZE=0`. Mojo normally sub-allocates from a
  ~490 MiB device pool and a pinned host pool it keeps until exit. Without the flag heaptide sees
  one big block, and the host pool shows up as a leak. It also sets `PYTORCH_NO_CUDA_MEMORY_CACHING=1` and
  `PYTORCH_NO_HIP_MEMORY_CACHING=1`, so each tensor is its own device block. Leak findings are the same either way;
  PEAK and peak memory under `--gpu` are those of the unpooled allocator, not of production.
- `--py CMD` takes a python command (`python script.py ...`, `python -m pkg.module ...` or `python -c CODE ...`; interpreter options such as `-u` or `-X dev` before them stay the interpreter's) and charges every Python
  allocation to its line, 1 frame deep (CPython's allocator hooks, as memray does; extensions' own buffers, such as numpy's
  array data, through `PyTraceMalloc_Track`; GIL builds only);
  `--py-depth N` keeps N frames and shows each site as its call chain (on `tests/py_leak.py`:
  0.14 s at 1 frame, 0.15 s at 2, 0.20 s at 8, bare 0.05 s). Native
  stacks are capped at 8 frames (`HEAPTIDE_DEPTH`, default 64), because most Python-mode stacks
  are CPython's own and deeper frames only split them.
  Under `--py` the report also names, in Python, the object that holds each top site's memory and the
  biggest GPU tensors (`bytearray << Box.data[0] << __main__.keep['a']`).
  Tracking costs about 37 B per live Python block (30M blocks: 2.48 GB bare, 3.60 GB traced). The table is capped at
  1/8 of the memory available at start (`HEAPTIDE_PY_MEM` MiB sets it); past the cap, new blocks go untracked and
  PYTHON starts with `WARN untracked: N blocks, B B`, so a big heap is no longer an OOM risk.
- `--every MS` sets the GROWTH sampling period (default 100).
- `--out DIR` (default `.work/heaptide`) is cleared of an earlier run's heaptide files at start; other files stay.
- Child processes are traced too, each with its own report section named by its command. `--no-children`
  traces the command alone; `--only NAME[,NAME]` traces only processes with those names (argv[0] basename).
- Long-running processes: SIGTERM, SIGINT and SIGHUP write the report before the process dies of
  the signal (exit status unchanged), unless the program installed its own handler, which is left
  alone (with `--py`, the PYTHON section is written too). A program that sets one of the three back to
  `SIG_DFL` after start-up keeps heaptide's handler and reads `SIG_DFL` back: dash does that to SIGTERM
  as it starts (its `setinteractive`), which is why a dash root once died of `heaptide stop` with no report.
  A process that leaves through `_exit()` (dash always does) still writes its report first.
  Neither applies to a process after `heaptide attach` (it hooks allocators only), to a statically
  linked program, or to one that ends by a raw `exit_group` syscall; those fall under the next item. `heaptide snapshot DIR` makes a running
  process write its report now and returns once it is written (exit 1 after 60 s without one), and
  `--snapshot-every S` does it on a timer; `heaptide report DIR` then shows the latest one. A
  snapshot pauses the program only to fork it (10M live blocks: 15 ms) and scans the copy, which
  can cost up to the heap's size in memory while the program rewrites its pages; it is skipped if
  a thread cannot be parked.
- A process that ends without its report (SIGKILL, the OOM killer, a raw `exit_group`, an attached dash)
  still gets one. The site tables live in a sparse file in `/dev/shm`, which outlives the process; the wrapper
  turns it into `heaptide.<pid>.bin` after the run, and `heaptide report DIR` does too (systemd stops a whole
  unit on OOM, the wrapper with it). The heap is gone by then, so there is no leak scan: the report says
  `ENDED WITHOUT A REPORT` and PEAK names what the process held (a `--py` job killed at `MemoryMax=300M`:
  `py::grow oomk.py`, 302 MB). Without `/dev/shm` the tables are anonymous memory, as before.
- A crash (SIGSEGV, SIGBUS, SIGFPE, SIGILL, SIGABRT) writes the report, then the process dies of
  the signal; best effort, since the heap may be broken (it gives up after 10 s).
- `report --growth-limit MIB` fails GROWTH on a projected rise above MIB, whatever the mean.
- `report --supp FILE` drops leaks whose site contains any line of FILE (built in: glibc's
  `_dlerror_run` buffer, which libc releases at exit behind malloc's back).
  The default runtime list `report/default.supp` also drops the ROCm runtime's one-time allocations
  (an `AqlQueue` ring, `setenv()` strings from `rocprofiler_register`) and says so in one line,
  `suppressed 119 B in 3 blocks by the default runtime list` (`--json`: `suppressed_bytes`, `suppressed_blocks`);
  `--no-default-supp` shows them again. An entry is a call chain, frames joined by `<-`, leaf first, each a
  substring of a function name in that order, so a program's own `setenv()` or a callback run from a HIP call is
  still reported. The file is found through `HEAPTIDE_DEFAULT_SUPP` (the `heaptide` wrapper sets it) or next to
  the binary at `../report/`; missing, it is a note and the runtime allocations show as leaks. `--json` prints one
  object per process. A damaged `.bin`, a missing option value or an unknown option is exit 2.
- Exit code: 0 clean, 1 leak or growth (per `--fail-on`), 2 tool error.

Child processes are traced too. A helper with a peak under 1 MiB, leaks under 64 KiB and no
growth folds into one QUIET line. The main process never folds.

GROWTH fits live bytes after the first 20% of the run and projects the slope over that span. It
fails when the projected rise is over 64 KiB and over 5% of the mean, or over `--growth-limit MIB`
when you set one. If the first window fails, its start moves later, up to half the run, and the
report says `window from X s`; every window is judged by its slope over the same span, so only a
slope that really flattened passes. A run that is mostly loading still fails: run more iterations.

The 5% rule alone is lenient on big processes. A 20-request run of a 9B-parameter Mojo inference
engine (12 GB live) passes with a 527 MiB projected rise, which is 4% of the mean. With
`--growth-limit 16` the window moves to 2.0 s and the rise there is 0: setup ends at 2 s and the
engine is flat after that. For large processes, set a limit.

Build targets with `-g` (Mojo: `-g1`, since full `-g` can fail on large parameterized kernels)
to get file:line in the report.

## An Android package, no root

`heaptide android PKG --serial S --secs 30` samples `dumpsys meminfo` of a package over time through adb and prints
first, last, peak and growth per metric; `heaptide android-diff A B` compares two runs. It shows which share grows, not
the call site: `docs/android.md`.

## Aggregating in process is what makes it fast

```
heaptide run ── LD_PRELOAD ──► libheaptide.so (C, one file, inside the target)
                                │ hooks: malloc family · anonymous mmap/munmap/mremap
                                │        hipMalloc/HostMalloc/frees · dlsym (Mojo's HIP path)
                                │ per allocation: unwind → stack id → 16 B live-table entry
                                │ sampler thread: live bytes every --every ms
                                ▼ at exit
                       reachability scan (LeakSanitizer design)
                         roots: globals · other threads' stacks + registers · linker blocks
                         → each unfreed block is direct, indirect or reachable
                                ▼
                       heaptide.<pid>.bin (maps inside)
                                ▼
heaptide report (Mojo) ── one llvm-symbolizer batch ──► LEAKS · GROWTH · PEAK · HOTSPOTS
                                                        · TEMPORARIES · PYTHON
```

heaptrack streams every event to a second process; heaptide keeps one counter row per call stack
and one 16 B entry per live block, and writes a single file at exit. Threads never share a hot
counter or lock: live totals are per thread, each thread batches its updates to a call site's row,
and each thread remembers its last 64 call stacks' ids, so a known site skips the shared table.
`bench/alloc_bench.c` (8 threads × 1M malloc/free, 16..4096 B), `/usr/bin/time -f "%e s %M KB"`,
Ryzen 7 7800X3D, arms interleaved over 8 rounds:

| arm | wall | peak RSS | RSS over bare |
|---|---|---|---|
| bare | 0.02 s | 3.2 MB | |
| heaptrack 1.5.0 `--record-only` | 1.60-1.82 s (median 1.65) | 65.3 MB | +62.1 MB |
| heaptide | 0.12-0.14 s (median 0.13) | 12.5 MB | +9.3 MB |
| Valgrind 3.25.1 massif | 1.97-1.99 s | 31.5-35.8 MB | +29-33 MB |
| Valgrind 3.25.1 memcheck `--leak-check=full` | 5.55-5.68 s | 84-88 MB | +81-85 MB |

On an allocation-bound loop that is about 16x faster than massif and 48x faster than memcheck
(Valgrind runs every instruction on its own software CPU, one thread at a time; heaptide only
intercepts the allocation calls). On `examples/demo.c`, which mostly waits: bare 2.05 s, heaptide
2.05 s, massif 2.13 s, memcheck 2.35 s, and memcheck and heaptide report the same leaks (12,800 B
direct, 6,400 B indirect). Memcheck also catches invalid reads and writes, which heaptide does not
look for. Reproduce with `bench/vs_valgrind.sh` (2026-10-12, load 1.4, 3 runs each).

That is still about 6x slower than no tool on an allocation-bound loop (load average 3 during the
runs). The cost per call is spread out: unwinding about 37%, the live table about 15%, the per-site
counters about 20%, the hook itself the rest (measured with the `HT_NO_UNWIND` build knob; keeping a
thread's newest block out of the table gained 7% and was not kept). On a deep stack the unwind was not
the main cost: at 48 frames the pairwise repeated-address check took 52% of the time and the unwind
33% (`perf`). The check is now one pass, and a thread's repeat of its last stack skips it and the
hash: `bench/deep.sh`, 2M malloc/free of 64 B under 48 frames, 1.43 s -> 0.57 s at one site and
1.45 s -> 0.85 s with two sites alternating. Python mode, on `bench/py_bench.py` (8M live objects, 17M allocations, bare 0.9 s / 569 MB):
2.9 s / 849 MB, against memray `--trace-python-allocators` at 2.8 s / 617 MB (memray streams to a
file, heaptide keeps a table). Before v0.1.5 it ran under `tracemalloc`: 30 s / 3.86 GB.

Internals: [docs/how-it-works.md](docs/how-it-works.md). Design and what was rejected:
[docs/design.md](docs/design.md). File format: [docs/file-format.md](docs/file-format.md).
Every subcommand and flag: [docs/api.md](docs/api.md).

## Every claim above has a check

`tests/run.sh` runs 300 checks on a machine without a GPU, and 309 with the GPU ones on ROCm, against planted bugs, with heaptrack and LeakSanitizer as oracles:
exact leak bytes, file:line, the direct/indirect split, mmap regions, blocks held only by a
thread's stack or register, interior pointers, fork, reserve-then-commit mappings, growth after a
long setup, Python lines, HIP and Mojo GPU leaks, Mojo's CPU heap, who holds reachable memory, ASan
programs, attaching to a running process, `diff`, the GPU timeline and Python frames in native
stacks, the Android sampler against a replayed `dumpsys` capture, `stop`, `soak`, the near-limit
snapshot and names without a symbolizer. `tests/run.sh --cpu` runs the 300 that need no GPU; CI runs those on Ubuntu 24.04 for every push.
[docs/testing.md](docs/testing.md) lists them.

## For coding agents

Skill folder: [`skills/heaptide/`](skills/heaptide/). CLI reference: [`docs/api.md`](docs/api.md).
Design: [`docs/design.md`](docs/design.md).

[`skills/heaptide/SKILL.md`](skills/heaptide/SKILL.md) teaches an agent the loop: reproduce small,
run under a memory cap, read `report --json`, fix the top direct leak, re-run to prove it. It routes
by question (leak, growth, holders, VRAM, Python, attach, CI) to short files in `references/`, loaded
only when needed. `scripts/ht.sh` does the loop in three commands (`run`, `summary`, `prove`) with one
line per finding, warnings first. Copy or symlink the folder into the agent's skills directory (for
Claude Code: `~/.claude/skills/heaptide` or a project's `.claude/skills/heaptide`); it needs `jq`.

## Where it is wrong

- A pointer into a block's middle keeps it alive, as in LeakSanitizer, so a stray word that
  happens to fall inside a leaked block hides it. The HIP runtime's one-time setup (216 B direct, 48 B
  indirect, and 376 B under Mojo) is in the default suppression list; a leaked Mojo GPU buffer also
  shows its HIP bookkeeping as 792 B indirect, which goes when the buffer is freed. The ~170 KiB CPython used to show
  at exit was reached through interior pointers (an object pointer sits past its GC header) and
  is gone.
- GPU memory is never read for pointers, and the HIP runtime's own tables point at every device and
  pinned host block, so a device block counts as held only when memory outside the runtime points
  at it (a lost one is a direct leak, a held one is not). Pinned host blocks are read like CPU
  blocks: what a reached one points at is no leak, and what only a lost one points at is an indirect
  leak (checked against a mock runtime and the real one: `tests/c_hostscan.c`, `tests/hip_host.hip`).
- A `PROT_NONE` reservation counts only the parts `mprotect` commits, each as a block at the
  `mprotect` call; `mprotect(PROT_NONE)` decommits. After `madvise(MADV_DONTNEED|MADV_FREE)`
  only the pages resident at report time count. A reservation moved with `mremap` is followed.
- After SIGKILL or the OOM killer the report has no leak scan (see above); `--snapshot-every` still
  gives full snapshots before the end, and the last one is kept in `DIR/last-snapshot` with its leak scan
  (`heaptide report DIR/last-snapshot`; `DIR` itself still reports the process as ended without one).
  Without `--snapshot-every` the shim takes a snapshot itself when memory use first crosses 85% and 95%
  of the limit (the tightest cgroup v2 `memory.max`, or `HEAPTIDE_MEM_LIMIT` bytes; `--snapshot-at LIST`
  changes the percents, `0` turns it off), and the snapshot child is the OOM killer's first pick: under
  `MemoryMax=256M` a growing `tests/c_oom.c` was killed (exit 137) and `DIR/last-snapshot` named its leak.
  A stack overflow writes a report in any thread: each gets a 64 KiB
  signal stack when it starts (mapped but untouched until a crash), unmapped when it exits.
- A forked child treats the parent's blocks as reachable roots, so it reports only its own leaks
  (LeakSanitizer reports the parent's again in the child). Stack ids are a 64-bit hash plus a
  32-bit check: two sites merge only if all 96 bits collide.
- Mojo allocates through a tcmalloc bundled in its runtime, which no malloc hook sees. heaptide
  flips the runtime's own sanitizer switch at start, so a Mojo program under heaptide allocates
  from libc instead: its blocks are tracked like C ones (a grammar test: 2.1 s bare, 1.9 s with
  the switch alone, 4.0 s profiled), and the tcmalloc arena is never mapped. On deep stacks the
  profiled run costs more: `bench/mojo_alloc.mojo` (40 distinct frames, 1M List and 1M String
  allocations) takes 0.05 s bare and 0.77 s profiled (1.16 s before the stack cut became one pass),
  max RSS 10.4 MB bare and 12.6 MB profiled.
- A snapshot never signals a thread that is asleep in a system call (a signal would end its
  `nanosleep`/`poll` early): its stack and its six argument registers (`rdi`, `rsi`, `rdx`, `r10`,
  `r8`, `r9`, read from `/proc/<tid>/syscall`) are scanned, but its callee-saved registers are not,
  so a block held only in one of those shows as leaked in that snapshot (never at exit).
- Under `--py` with Python 3.12 or newer, native and GPU sites name the Python function that
  made them (`... <- ffi_call_int <- py::load_weights train.py`): heaptide starts Python with
  `-X perf`, whose per-function stubs are ordinary native frames, and names them from
  `/tmp/perf-<pid>.map`, copied into the report dir as `perf.<pid>.map` (the report reads on any machine). Function names only: the
  PYTHON section keeps the line numbers. A HIP library loaded `RTLD_LOCAL` (ctypes) is tracked too.
- Private writable memfd mappings (Qt's JavaScript heap, other VM and JIT heaps) are scanned as
  roots. Before v0.1.5 a QML program holding 2,000 strings showed 968,572 B of false leaks in a
  snapshot; now 192 B. A stack frame in JIT code (in a memfd) reads `[jit QtQml]`, named by its
  runtime, unless the JIT writes a perf map: then the frame gets the map's own function name (read from
  `DIR/perf.<pid>.map`, which `--py` writes, or from the live `/tmp/perf-<pid>.map` on the same machine; anonymous
  and memfd pages alike). Proven with a hand-made JIT page (`tests/c_jitmap.c`), not with V8 or LuaJIT themselves.
- Servers such as an image-generation server: start from launch with `run --gpu --py --gpu-timeline all`, take
  `heaptide snapshot DIR --label NAME` around a job, compare with `heaptide diff`, and end with
  `heaptide stop DIR`: it snapshots, sends SIGTERM (the root last) and falls back to SIGKILL after `--grace`
  seconds (30). A shell script's `&` starts its job with SIGINT ignored, so `kill -INT` does nothing; a process
  that ignores SIGTERM too gets SIGKILL, and `stop` then exits 1 with no leak scan at the end (the snapshot
  taken at stop is in `DIR/last-snapshot`). `--gpu` turns off torch's cache, so timings under it are not the
  plain run's.
- `heaptide attach` under `sudo` hands the `--out` directory to the target's owner, so the process
  can write its report and you can request snapshots.
- `heaptide attach PID` loads heaptide into a running process through gdb (`dlopen`), then points
  every already-bound GOT slot of a hooked function at heaptide's. It sees only what is allocated
  after attach. Memory from before attach is scanned as a root (minus the blocks tracked since),
  so nothing from before shows as a leak, but a stale pointer there can hide a newer one: an
  attached report can under-report, never over-report. It says by how much at most: `before attach:
  N in use in the glibc heap, not tracked` (glibc 2.33+, `mallinfo2`; JSON `before_attach_bytes`).
  Mojo's heap stays invisible when attached
  (its allocator switch only works before the first allocation). Under Yama `ptrace_scope` 1 it
  needs `sudo`, or a process that called `prctl(PR_SET_PTRACER, ...)`; `heaptide snapshot DIR`
  then works as for `run`. Bytes tracked since attach start at 0 and climb as the program replaces
  older objects, a ramp that read as FAIL on an idle plasmashell, so when the program's `malloc` is
  glibc's the samples hold glibc's whole heap (`mallinfo2`) plus the tracked mmap and host bytes, and
  GROWTH is judged on that (`GROWTH  PASS ... (attached: whole glibc heap, mallinfo2)`, JSON
  `"growth_basis":"mallinfo2"`): a program holding 8 MiB from before attach that only replaces blocks
  reads PASS (`tests/c_attheap.c`). On its own allocator there is no verdict (`GROWTH n/a`, JSON
  `"growth":"attached"`): `heaptide soak DIR --secs N` takes two snapshots N seconds apart and diffs
  them, exit 1 on a GROWN site.
  Chromium-based browsers export their own `malloc` (PartitionAlloc), which heaptide forwards to,
  but their own C++ calls it directly, so only shared libraries' allocations are seen. Before
  v0.1.5 an attached Vivaldi could hang minutes later: a thread's first stack capture inside the
  mmap hook allocated through PartitionAlloc while that thread held its lock. Fixed and proven on
  a stand-in (`tests/c_ownlock.c`), not yet on a Chromium browser itself.
- `heaptide detach DIR` ends it without a restart: a last snapshot, then the hooks pass through,
  every GOT slot attach wrote gets its old value back (full RELRO stays read-only), heaptide's
  signal handlers and sampler go, and its tables go back to the kernel (1M tracked blocks:
  98.5 MB resident attached, 59.8 MB after detach, the program's own 58 MB). No report at exit.
  The library stays loaded, inert: code may still hold `&free` from while it was attached.
- `heaptide diff BASE NEW` compares two report dirs site by site, matched by their function chain
  without line numbers (a change that only moves code keeps its sites): NEW leak sites, GROWN
  (direct or peak up by more than 64 KiB and 10%, a new big peak site included), GONE, SHRUNK.
  Without llvm-symbolizer the report names frames through GNU `addr2line` (`report/addr2sym.sh`); with neither, from the
  ELF symbol tables (mangled names, no lines), so `diff` works with no LLVM and no binutils. A stripped static function has
  no name anywhere: its frame stays `[module+offset]`, which moves with every build, and `diff` warns while such a frame is in NEW. It fails (exit 1) on NEW by default, on NEW or GROWN with `--fail-on grown`: a CI gate. Only the
  sites compared are every leak and every site whose peak passed 64 KiB, whatever `--top` is.
- Mojo programs: a GPU or host block's site names the Mojo function that made it, with or without debug info. The report asks
  `llvm-symbolizer --inlines` and shows the outermost frame that sits in your own source file, and the helpers inlined into it
  as `(inlined: ...)`. A build without `-g` carries function names but no lines (`__init__.mojo:0:0`), so the site is the function
  alone (`gpu_alloc_pixel_buffers`); with `mojo build -g1` it also has the line (`scene.mojo:1719:25 (inlined: dev_buf dev_buf.mojo:9:44)`).
  Gonzales bathroom, the 7 largest GPU blocks: before, `libKGENCompilerRTShared <- main`; now each block names its call site, e.g.
  the 2.75 GB pixel buffer at `scene.mojo:1719`, no size matching. `-g1` makes the executable 207 MB instead of 76 MB; `heaptide split-debug BIN` moves the debug info into `BIN.debug` next to it, so `BIN` keeps its plain size and the report keeps the lines (measured on `tests/mojo_heap.mojo`, a small program: 193128 B built with `-g1`, 20968 B and a 186168 B `BIN.debug` after, 21040 B built without `-g`; not measured on the 207 MB build).
- `--gpu-timeline` (off by default) draws VRAM per site over the run: `sites`, `streams`
  (`hipMallocAsync` split by stream) and `frag` (device memory in use beyond the live blocks:
  pooling, alignment, fragments, from `hipMemGetInfo` against its value before the first
  allocation, so another process allocating on the same GPU shows up there too; plus the async
  pool's reserved-but-unused bytes). `all` turns on the three.
- A run with a GPU timeline also prints **GPU SCRATCH**: the AMDGPU code objects embedded in the program (ELF machine 224,
  read with `llvm-readobj --notes`, so LLVM must be installed) as `kernel | private bytes per thread | bytes one queue
  reserves`. ROCr sizes a queue's scratch by its *largest* kernel (alignment, slots and source in `docs/scratch.md`), so the first
  row is the figure to hold against "device: held beyond live blocks"; the line below the table prints both and the
  difference (`--json`: `gpu_scratch`). A program carries kernels it never launches (Gonzales: every integrator), which makes the
  first row an upper bound: pass `--kernels FILE`, a `rocprofv3 --kernel-trace -f csv` file of the same program, to keep only the
  dispatched kernels. Measured on the Gonzales bathroom (PT): largest dispatched kernel 2,651,848,704 B = 26,976 x 98,304, the
  size of the largest scratch allocation `rocprofv3 --scratch-memory-trace` saw, and 77.8 MiB short of the 2.5457 GiB held. Inside a
  `gpu-wait` job call ROCm tools by full path (`/opt/rocm/bin/rocprofv3`): `/opt/rocm/bin` is not on the job's PATH.
- An ASan build works when ASan's runtime is shared (gcc's default, clang `-shared-libsan`): both
  run, heaptide sees every block. clang's default links ASan into the program, whose own `malloc`
  then wins over any preload: heaptide warns and sees nothing.
- Stripped system libraries: their exported functions are named from `.dynsym`, with or without a symbolizer (`tests/c_dynsym.c`).
  Their other functions show as `[module+0xoffset]` frames (the offset inside the library, stable per build) unless their debug file is in elfutils'
  cache or `DEBUGINFOD_URLS` is set (then fetched once by build-id; libpython is 33 MB).
- Linux x86-64 only. GPU paths tested on one machine (Arch Linux, kernel 7.2, glibc 2.44,
  ROCm 7.2, RX 7900 XTX); CPU paths also on Ubuntu 24.04 (glibc 2.39), an older Intel laptop
  (Skylake, Arch) and Ubuntu 24.04 under WSL2 on Windows 11. Other GPUs untried.
- Windows: no native support (no `LD_PRELOAD`; the report is Mojo, which runs on Linux and
  macOS only). Linux programs under WSL2 work with the Linux release; GPU under WSL is untried.

## License

Apache-2.0, see [LICENSE](LICENSE) and [NOTICE](NOTICE). Copyright 2026 AMARBARO · amarbaro.org
labs.
