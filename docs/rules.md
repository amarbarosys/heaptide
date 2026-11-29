# Rules

Each rule comes from a mistake: what broke -> rule.

- Counting `/proc/self/maps` lines hid a 192 MB mapping leak (7 vs 4 lines; the kernel merges adjacent
  anonymous maps) -> measure address-space growth with `VmSize` from `/proc/self/status`, and run the
  test on the old build first so it is seen to fail.
- A new test file had no copyright header; the pre-push hook refused it after the release was tagged ->
  run `tools/publish-check.sh` before `release-note tag`, and copy the first two lines of a sibling file.
- A push line was handed over as `git push`: `publish` tracks `origin/main`, and the hook needs
  `PUBLISH_OK=1` -> before writing a push line, read `git status -sb` and `.githooks/pre-push`; write
  `PUBLISH_OK=1 git push origin HEAD:main` and `PUBLISH_OK=1 git push origin vX.Y.Z`.
- A Brain note path was built as `~/Brain/$(brain-repo-dir ...)` and failed: that tool prints an absolute
  path -> use its output as it is, or write to `~/Brain/tools/heaptide/`.
- `cat >` rewrote `.githooks/pre-push` while a push was running it; bash reads a script by byte offset
  -> change a script that may be running by writing a copy and `mv` over it (new inode).
- A suite test hung for 19 minutes with 8 spinning threads and no test timeout -> every `run()` has
  `TEST_TIMEOUT` (60 s) and the hook caps the suite at 20 minutes.
- A stress run used a guessed `--no-report` flag and exited 2 in 0 s -> read `./heaptide run --help` first.
- A failed `git commit` left files staged, and the next handed-over commit swept them in (hook and
  release note in one commit) -> after a failed commit, `git reset -q` before handing over a commit line,
  and hand over `git add P && git commit P` with the same paths (`git commit P` alone rejects a new file).
- A sampler loop ended at `elapsed + every > secs` and gave 5 samples for 30 s (a dumpsys takes 1 s) -> end on the first sample at or past N, and run the tool once against the real device before the commit.
- A CI failure on Ubuntu was "fixed" by running the test servers under `bash -c`, and the real bug stayed: every
  server started from a `/bin/sh` script on Ubuntu has a dash root, and `heaptide stop` lost its report ->
  when a check fails on another distro, change the tool or prove the tool is right; never change the shell,
  flags or data the check runs under so that it passes. Keep the failing variant in the suite, beside the new one.
- dash is not bash: it sets SIGTERM back to the default at start-up (after the preload's constructor) and leaves
  by `_exit()` (no `atexit`), and on Arch `sh` is bash, so a suite run only here never sees it -> every
  check that launches a process through a shell also runs it under `dash` and `bash` by name, and `ci-local`
  (ubuntu:24.04) is run before a push.
- A flaky CI check was patched with a guess (a stack scrub) and the run's files were gone by the rerun; 24000 runs
  with and 24000 without the scrub, on 4 loaded cores, gave 0 failures each, so the guess proved nothing ->
  a failing CI step uploads `.work/tests*` and the log (`upload-artifact`), and a test change for a flake needs a
  run that fails without it.
- Builders turned off commit signing because "no windows" (Windows the OS) read as "no pinentry window"; 29 commits
  went unsigned -> every commit is signed (`git commit -S`), and the signature column shows only G before a tag.
- The flame page shipped from v1.0.0 in its own palette (amber, rainbow logo, purple frames) -> every page or window
  heaptide draws uses the amarbaro tokens (amarbaroHQ/brand/tokens.css); a screenshot commit names pixel samples
  (background 080B10, olive accent).
- A README screenshot was redone on a small program and drew 5 boxes where the old one drew 936 -> a new screenshot
  matches or beats the old one's drawn count (flame footer: nodes, drawn) before it replaces it.
- `heaptide report --gui` ran the window through gpu-wait, which passes no environment, so IMKIT_SHOT never reached
  it -> imkit's variables are forwarded by name (launcher), and screenshots come from IMKIT_SHOT only.
