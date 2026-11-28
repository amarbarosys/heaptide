// A server stand-in: 10 x 4096 B lost at lose_srv(), then "ready" and a pause for ever (the test stops it).
// Argument "deaf": ignores SIGTERM after "ready". Argument "grow": also loses 1 MiB every 100 ms at lose_grow().
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
__attribute__((noinline)) static void lose_srv(void) { for (int i = 0; i < 10; i++) { void *volatile p = malloc(4096); (void)p; } }
__attribute__((noinline)) static void lose_grow(void) { void *volatile p = malloc(1 << 20); (void)p; }
int main(int argc, char **argv) {
  int deaf = 0, grow = 0;
  for (int i = 1; i < argc; i++) { deaf |= !strcmp(argv[i], "deaf"); grow |= !strcmp(argv[i], "grow"); }
  lose_srv();
  if (deaf) signal(SIGTERM, SIG_IGN);
  printf("ready\n"); fflush(stdout);
  struct timespec ms = {0, 100000000};
  for (;;) { if (grow) lose_grow(); nanosleep(&ms, 0); }
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
