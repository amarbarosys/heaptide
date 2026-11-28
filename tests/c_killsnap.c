// Planted: 10 x 4096 B lost at lose_ks(), then "ready" and a long sleep. The test kills it with SIGKILL
// after a --snapshot-every snapshot: the snapshot (with its leak scan) must be kept in DIR/last-snapshot.
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
__attribute__((noinline)) static void lose_ks(void) { for (int i = 0; i < 10; i++) { void *volatile p = malloc(4096); (void)p; } }
int main(void) {
  lose_ks();
  printf("ready\n"); fflush(stdout);
  sleep(120);
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
