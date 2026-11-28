// -DLIB: a shared library whose exported dyn_lose() loses 10 x 2000 B (built, then strip -s: only .dynsym
// names it); without: the program that calls it. With no symbolizer the frame must read dyn_lose, from .dynsym.
#include <stdlib.h>
#ifdef LIB
__attribute__((noinline)) void dyn_lose(void) {
  for (int i = 0; i < 10; i++) { void *volatile p = malloc(2000); (void)p; }
}
#else
void dyn_lose(void);
int main(void) {
  dyn_lose();
  return 0;
}
#endif
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
