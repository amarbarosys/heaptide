#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
static volatile int got;
static void own(int s) { (void)s; got = 1; }
int main(int argc, char **argv) {
  void *volatile p = malloc(4096); p = 0;  // lost
  if (argc > 1 && !strcmp(argv[1], "own")) signal(SIGTERM, own);  // a program with its own handler keeps it
  if (argc > 1 && !strcmp(argv[1], "dfl")) {  // what dash does at start-up: the default again, and the program reads the default back
    struct sigaction a = {.sa_handler = SIG_DFL}, o;
    int r1 = signal(SIGTERM, SIG_DFL) == SIG_DFL;
    sigaction(SIGTERM, &a, &o);
    int r2 = o.sa_handler == SIG_DFL, r3 = !sigaction(SIGTERM, 0, &o) && o.sa_handler == SIG_DFL;
    fprintf(stderr, "dfl_readback=%d\n", r1 && r2 && r3);
  }
  while (!got) pause();
  return 7;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs (header at the end: the tests check line numbers)
