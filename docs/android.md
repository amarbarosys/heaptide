# Android mode

`heaptide android PKG` shows how one package's memory grows over time and which share grows (Java heap, native heap,
stack, code), through adb alone. It needs no root, no rebuild and no debuggable app. It cannot name a call site: on an
app you cannot instrument, the system's own report is all there is.

```
heaptide android PKG [--serial S] [--secs N] [--every S] [--out DIR]   # default 30 s, every 5 s, DIR .work/heaptide-android
heaptide android-diff DIR_A DIR_B                                      # last value and growth of each metric, two runs
```

With more than one device attached, `--serial S` (or `ANDROID_SERIAL`) is required: a guess could land on the wrong one.

## Why `dumpsys meminfo` and nothing else

On a Fire TV Stick 4K (Fire OS 8, Android 11, no root) it is the only source the shell user can read:

| source | result |
|---|---|
| `dumpsys meminfo PKG` | works: App Summary (Java heap, native heap, code, stack, graphics, private other, system) with PSS and RSS, plus TOTAL PSS, RSS and swap |
| `/proc/PID/smaps_rollup` of another app | permission denied |
| heapprofd | the shell cannot read the app's heap: it needs a debuggable app or root |

`DIR/samples.tsv` has `t_s, pid, metric, pss_kb, rss_kb` per metric and sample; `DIR/meta.txt` has the package, serial,
device model and date. The summary at the end gives first, last, peak and growth of the PSS per metric.

If the package restarts during the run, the pid changes and the summary says so: growth then spans two processes and
shows nothing about a leak (the Java heap of a restarted app drops from megabytes to a fraction of that).

## Limits

- The App Summary columns (label ends at 22, PSS at 32, RSS at 63) are Android 11's. Another layout fails with
  `FAIL heaptide android: no TOTAL PSS ...` instead of printing zeros. Other Android versions are untested.
- A `dumpsys meminfo` takes about one second, so a run ends at the first sample past `--secs`, and each sample costs
  the device some work. On a shared device keep `--every` at 5 or more.
- A native leak site needs `heaptide run` on a build you can start under the preload; this mode does not replace it.

Check: `tests/run.sh` replays a dumpsys capture of the Fire TV launcher through a stub `adb` and compares the parsed PSS
and RSS with the capture (`tests/android_meminfo.txt`).
