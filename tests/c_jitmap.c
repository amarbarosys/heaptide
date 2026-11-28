// A JIT with a perf map: one executable page holding "sub rsp,8; movabs rax,malloc; call rax; add rsp,8; ret",
// listed as jit_alloc_fn in $HEAPTIDE_OUT/perf.<pid>.map. Mode anon: the page is an anonymous mmap (no path in
// /proc/self/maps); mode memfd: a memfd_create mapping (/memfd:... (deleted)). The page is called 10 times and
// loses 4096 B each time; the report must name the frame jit_alloc_fn, as the map says (no py:: prefix).
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
int main(int argc, char **argv) {
  int memfd = argc > 1 && !strcmp(argv[1], "memfd");
  unsigned char code[] = {0x48, 0x83, 0xEC, 0x08, 0x48, 0xB8, 0, 0, 0, 0, 0, 0, 0, 0, 0xFF, 0xD0, 0x48, 0x83, 0xC4, 0x08, 0xC3};
  void *(*fn)(size_t) = malloc;
  memcpy(code + 6, &fn, 8);
  unsigned char *page;
  if (memfd) {
    int fd = memfd_create("jitpage", 0);
    if (fd < 0 || ftruncate(fd, 4096)) return 2;
    page = mmap(0, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_SHARED, fd, 0);
  } else page = mmap(0, 4096, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
  if (page == MAP_FAILED) return 2;
  memcpy(page, code, sizeof code);
  const char *out = getenv("HEAPTIDE_OUT");
  char path[4096];
  snprintf(path, sizeof path, "%s/perf.%d.map", out ? out : ".", getpid());
  FILE *f = fopen(path, "w");
  if (!f) return 2;
  fprintf(f, "%lx %zx jit_alloc_fn\n", (unsigned long)page, sizeof code);
  fclose(f);
  void *(*jit)(size_t) = (void *(*)(size_t))(void *)page;
  for (int i = 0; i < 10; i++) { void *volatile p = jit(4096); (void)p; }
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs (header at the end: the tests check line numbers)
