---
name: heaptide
description: Find, explain and prove fixes for memory leaks and memory growth in CPU, GPU (HIP, Mojo) and Python programs on Linux with heaptide, a preload profiler that needs no rebuild. Use when a process's memory or VRAM keeps growing, when a run must be shown leak-free, when asked who holds memory, when a running service must be profiled without a restart, when a Python job's RSS balloons, or when a change must be gated against its base in CI.
---

# heaptide

Preloaded into an unmodified program; one file per process at exit; `heaptide report --json` is
the stable interface. `scripts/ht.sh` wraps the loop below and prints one line per finding.

## When to use, and not

Use for leaks, unexplained growth, "who holds this memory", VRAM that is not given back, and a
leak gate in CI. Also an Android package's memory over time, through adb with no root (`heaptide android`,
below). Not for invalid reads or writes (use Valgrind memcheck or ASan), not for CPU time
(use a profiler), not for non-Linux or non-glibc systems.

## Install from a clone

```
./build.sh                                  # build/libheaptide.so + build/heaptide_report (C compiler, libunwind, Mojo 1.2+)
mkdir -p .claude/skills && ln -s "$PWD/skills/heaptide" .claude/skills/heaptide   # or copy it; ht.sh needs jq
```

`scripts/ht.sh` finds `heaptide` on `PATH`, else in the clone's root (`../../../heaptide` from the
script). Set `HEAPTIDE=` to point elsewhere. Full flag list: [docs/api.md](../../docs/api.md).

## Route by the question

| The user asks | Do | Read |
|---|---|---|
| "does it leak?" / "is it clean?" | `ht.sh run .work/ht -- CMD`, fix the top direct leak, `ht.sh prove` | [triage](references/triage.md) |
| "memory keeps growing" (no leak shown) | a longer steady run, then `held` chains; for a service, two snapshots + `diff` | [triage](references/triage.md) § growth |
| "who holds this memory?" | `held` (native) and `py_held` (`--py`, Python names) | [json](references/json.md) |
| "VRAM is not given back" | `--gpu --gpu-timeline all` | [runtimes](references/runtimes.md) § GPU |
| "VRAM held beyond live blocks" (AMD) | the `GPU SCRATCH` block of the report; add `--kernels` with a `rocprofv3 --kernel-trace -f csv` of the same run to keep the dispatched kernels | [scratch](../../docs/scratch.md) |
| deeper or shorter native stacks, or a warning snapshot near the memory limit | `run --depth N` (1..63; default 64) / `run --snapshot-at 85,95` (percents, 0 off; exported as `HEAPTIDE_SNAPSHOT_AT`) | [api](../../docs/api.md) § run |
| a Python job | `--py`, add `--py-depth 4` for shared helpers | [runtimes](references/runtimes.md) § Python |
| a long run that must show its own growth | `run --snapshot-every S` writes a full report every S seconds | [triage](references/triage.md) § growth |
| a command that starts many processes | `run --no-children` (the command alone) or `--only NAME[,NAME]` (those process names) | [api](../../docs/api.md) § run |
| a running process, no restart | `attach PID [--out DIR]` / `snapshot DIR [--label NAME]` (`NAME` keeps that state in `DIR/NAME`) / `detach DIR` | [runtimes](references/runtimes.md) § attach |
| a server that must end with a report | `heaptide stop DIR [--grace S]`: snapshot, SIGTERM (root last), grace, then SIGKILL; `kill -INT` does nothing to a shell's `&` job; after a SIGKILL the snapshot is in `DIR/last-snapshot` | [runtimes](references/runtimes.md) § stop |
| a leak verdict for a process that never ends | `heaptide soak DIR --secs N [--fail-on new\|grown\|none]` (two labelled snapshots, then diff) | [runtimes](references/runtimes.md) § stop |
| `-g1` makes the binary huge | `heaptide split-debug BIN`: the lines move to `BIN.debug` next to it, the report keeps them | [runtimes](references/runtimes.md) § split-debug |
| noise in the report (runtime one-time allocations, known leaks) | `report DIR --supp FILE` (a line per site substring); the ROCm default list is on, `--no-default-supp` turns it off; `--top N` sets rows per section | [api](../../docs/api.md) § report |
| the report as a window, or as folded stacks | `report DIR --gui` (window), `report DIR --folded leaked\|live\|peak\|allocated\|temporaries` (for speedscope or flamegraph.pl) | [api](../../docs/api.md) § report |
| an Android package's memory over time (no root, no rebuild) | `heaptide android PKG [--serial S] [--secs N] [--every S] [--out DIR]`; with several devices `--serial` is required; `heaptide android-diff DIR_A DIR_B` compares two runs. It shows which share grows (Java heap, native heap, code, stack), not the call site, and was checked on Android 11 only | [android](../../docs/android.md) |
| "gate this PR on leaks" | two runs + `heaptide diff --fail-on new` | [ci](references/ci.md) |
| "show me where the memory goes" | `heaptide flame DIR -o OUT.html --open` (interactive flame graph) | [triage](references/triage.md) |

## The loop

1. **Reproduce small.** The shortest run that shows the symptom; for growth, loop the suspect
   operation so setup is under half the run.
2. **Run capped.** `scripts/ht.sh run .work/ht [--gpu] [--py] -- CMD ARGS`. It runs under a systemd
   memory cap (`HT_MEM`, default half of free memory): a blowup kills the job, not the session.
   Without the script: `systemd-run --user --scope -p MemoryMax=8G heaptide run --out .work/ht -- CMD`.
3. **Read** the summary (or `report.json`). Check the warnings first: `WARN stack table full`
   and `--py WARN untracked` mean the numbers are a lower bound.
4. **Fix the top direct leak** (`site` = `function file:line`, the user's frame included).
   Indirect leaks usually go with their owner: re-run before touching them.
5. **Prove it.** Same command again, then `scripts/ht.sh prove .work/ht .work/ht-fixed`: each
   site's direct bytes before -> after, plus `heaptide diff`. No second run, no fix.

## Rules that cost a turn when skipped

- Build C/C++ with `-g`, Mojo with `-g1`; without symbols, sites stop at `[module+0xoffset]`.
- `--gpu` for every Mojo GPU program (Mojo pools buffers otherwise: one block).
- Short runs: `--every 20` under a few seconds, or GROWTH says `too short`.
- SIGKILL, the OOM killer and `_exit()` still give a report (`ENDED WITHOUT A REPORT`: no leak scan,
  PEAK names what it held). If the kill took the wrapper too, `heaptide report DIR` writes it.
- heaptide does not queue GPU jobs: do not start a second one on a busy GPU.
- Never attach to a browser in use; attached runs under-report by at most the `before attach:` bytes.
- A torch server under `--py` (an image-generation server): the tables and `/dev/shm` count against a cgroup cap, and a run at `--mem 36` was OOM-killed
  right after prompt 1 (RssAnon 31.8 GB, 2.0M stacks, 288 MB bin); a higher cap is untested, so size it above the RssAnon peak plus the tables and read the first snapshot. On that run the biggest sites printed as
  `[python3.13+0xADDR]` although the addresses lie inside mapped `libc10.so` and `libc10_hip` (a small torch toy resolved the same library to
  `c10::alloc_cpu`), and `py_held` named only module state (under 20 MB): tensor holders were not named. Cause of the unresolved addresses: open.

## In a Mojo inference engine

Any engine, server or tool change that can hold memory longer (KV pool, checkpoints, packs, expert tier, MCP, front)
gets one `heaptide run --gpu -- <engine or server command>` on the smallest real request, `heaptide report` for
host RSS and HIP device/pinned bytes by call site, and `heaptide diff BASE NEW --fail-on new` against the parent
commit's run. Numbers go in the commit body (memory-optimization contract). The engine pools Mojo buffers: without
`--gpu` the report shows one block.

## Gate

`tests/run.sh --cpu` runs the checks that need no GPU (needs the build above). Exit 0 means all pass.

## Reporting back

The command, the before numbers (`direct`, `indirect`, `growth`, `growth_window_bytes`), the
warnings, the site fixed, the after numbers from the re-run, and every suppression with its reason.
