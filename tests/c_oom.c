// A program that nears its memory limit: lose() drops 10 x 64 KiB (655360 B), then it touches 230 MiB
// (90% of a 256 MiB limit), prints "full" and sleeps. With "grow" it then touches 4 MiB more every
// 100 ms until it is killed (a real OOM kill under a cgroup limit). The near-limit snapshot must name
// lose() as the leak. Prints its pid first.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
__attribute__((noinline)) static void lose(void) {
  for (int i = 0; i < 10; i++) { void *volatile p = malloc(65536); (void)p; }
}
static char *big, *more;
int main(int argc, char **argv) {
  printf("%d\n", getpid()); fflush(stdout);
  lose();
  big = malloc(230 << 20);
  memset(big, 1, 230 << 20);
  puts("full"); fflush(stdout);
  if (argc > 1 && !strcmp(argv[1], "grow"))
    for (;;) { more = malloc(4 << 20); memset(more, 1, 4 << 20); usleep(100000); }
  sleep(20);
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
