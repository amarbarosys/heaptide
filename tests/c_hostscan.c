// Planted, against tests/hostmock.c: a global holds host buffer A (8192 B), whose first word is the
// only pointer to malloc(1000): reachable, not a leak. A second host buffer B (4096 B) is itself lost
// and holds the only pointer to malloc(500): B is a direct leak, the 500 B behind it indirect. One
// hipMalloc block (65536 B) is held by a global, one (32768 B) lost: the lost one is a direct leak.
// Expected: direct = 4096 + 32768, indirect = 500. A device block's contents are never read.
#include <stdint.h>
#include <stdlib.h>
int hipMalloc(void **p, size_t n);
int hipHostMalloc(void **p, size_t n, unsigned flags);
static void *volatile held_host, *volatile held_gpu;
__attribute__((noinline)) static void plant(void) {
  void *a, *b, *g;
  hipHostMalloc(&a, 8192, 0);
  *(void *volatile *)a = malloc(1000);
  held_host = a;
  hipHostMalloc(&b, 4096, 0);
  *(void *volatile *)b = malloc(500);
  hipMalloc(&g, 65536);
  held_gpu = g;
  hipMalloc(&g, 32768);
}
// plant()'s dead frame holds a, b and g: a conservative scan that reads any stale copy of b would count the
// lost buffer as reachable, so the stack below main is overwritten before the program ends.
__attribute__((noinline)) static void scrub(void) {
  char volatile pad[1 << 16];
  for (size_t i = 0; i < sizeof pad; i += 8) *(uint64_t volatile *)(pad + i) = 0;
}
int main(void) {
  plant();
  scrub();
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
