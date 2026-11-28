// A thread blocks in a raw `syscall` instruction (read on an empty pipe) and the only pointer to a
// 1 MiB block is its buffer argument, in rsi: a system call's argument registers live in the kernel
// while it sleeps, and /proc/self/task/TID/syscall shows them. Compile with -O2: the pointer must
// not also sit in a stack slot. A snapshot taken during the sleep must not call the block lost, and
// must not end the sleep: exit 1 if the read returned early.
#define _GNU_SOURCE
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <time.h>
#include <unistd.h>
static int fds[2];
static volatile int ready, early;
static void *sleeper(void *x) {
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  long ret = 0;
  void *p = malloc(1 << 20);
  ready = 1;
  __asm__ volatile("syscall" : "+a"(ret) : "D"((long)fds[0]), "S"(p), "d"(1L) : "rcx", "r11", "memory");  // read(fds[0], p, 1)
  clock_gettime(CLOCK_MONOTONIC, &t1);
  early = ret != 1 || t1.tv_sec - t0.tv_sec < 2;
  return x;
}
int main(void) {
  pthread_t t;
  if (pipe(fds)) return 2;
  pthread_create(&t, 0, sleeper, 0);
  while (!ready) usleep(1000);
  usleep(300000);
  puts("held"); fflush(stdout);
  struct timespec d = {2, 0};
  nanosleep(&d, 0);
  if (write(fds[1], "x", 1) != 1) return 2;
  pthread_join(t, 0);
  return early;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
