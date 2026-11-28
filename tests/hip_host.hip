#include <hip/hip_runtime.h>
#include <stdlib.h>
// Pinned host memory against the real runtime. A global holds host buffer A, whose first word is the
// only pointer to malloc(1000): reachable. Host buffer B is lost and holds the only pointer to
// malloc(500): B is a direct leak (line 13), the 500 B (line 14) an indirect one. A device block held by a
// global is not a leak, one lost is (line 17).
static void *volatile held_host, *volatile held_gpu;
__attribute__((noinline)) static void plant() {
  void *a, *b, *g;
  hipHostMalloc(&a, 8192, hipHostMallocDefault);
  *(void *volatile *)a = malloc(1000);
  held_host = a;
  hipHostMalloc(&b, 4096, hipHostMallocDefault);  // lost
  *(void *volatile *)b = malloc(500);
  hipMalloc(&g, 65536);
  held_gpu = g;
  hipMalloc(&g, 32768);  // lost
}
int main() {
  plant();
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs (header at the end: the tests check line numbers)
