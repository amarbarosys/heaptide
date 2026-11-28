// heaptide attach on a program that already holds 8 MiB (1000 blocks of 8192 B): once attached
// (HEAPTIDE_ATTACH appears in its environment) it replaces one block per millisecond for 1.5 s, so
// the heap stays at 8 MiB. The report's live column must say so from its first sample, not ramp up
// from the bytes tracked since attach. Prints its pid, exits 0.
#include <stdio.h>
#include <stdlib.h>
#include <sys/prctl.h>
#include <time.h>
#include <unistd.h>
static void *blk[1000];
int main(void) {
  prctl(PR_SET_PTRACER, PR_SET_PTRACER_ANY);
  for (int i = 0; i < 1000; i++) blk[i] = malloc(8192);
  printf("%d\n", getpid()); fflush(stdout);
  struct timespec ms = {0, 1000000};
  for (int t = 0; t < 20000 && !getenv("HEAPTIDE_ATTACH"); t++) nanosleep(&ms, 0);
  for (int t = 0; t < 1500; t++) { free(blk[t % 1000]); blk[t % 1000] = malloc(8192); nanosleep(&ms, 0); }
  return getenv("HEAPTIDE_ATTACH") ? 0 : 3;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
