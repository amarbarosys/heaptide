// A fake libamdhip64: hipMalloc, hipFree, hipHostMalloc and hipHostFree on mmap, and a table of the
// blocks in its own data segment, the way the real runtime points at every block it handed out.
// Build: cc -shared -fPIC -o build/hm/libamdhip64.so tests/hostmock.c
#include <stddef.h>
#include <sys/mman.h>
static struct { void *p; size_t n; } tab[64];
static int add(void **p, size_t n) {
  *p = mmap(0, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (*p == MAP_FAILED) return 1;
  for (int i = 0; i < 64; i++) if (!tab[i].p) { tab[i].p = *p; tab[i].n = n; return 0; }
  return 1;
}
static int del(void *p) {
  for (int i = 0; i < 64; i++) if (tab[i].p == p) { munmap(p, tab[i].n); tab[i].p = 0; return 0; }
  return 1;
}
int hipMalloc(void **p, size_t n) { return add(p, n); }
int hipFree(void *p) { return del(p); }
int hipHostMalloc(void **p, size_t n, unsigned flags) { (void)flags; return add(p, n); }
int hipHostFree(void *p) { return del(p); }
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
