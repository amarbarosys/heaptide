// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
// A 48-frame chain of distinct functions whose leaf does 2M malloc/free of 64 B: what stack_raw()
// costs on a deep stack. Argument "mix" alternates two leaf sites (the per-thread memo never hits).
#include <stdlib.h>
#include <string.h>
#define NOINL __attribute__((noinline))
static int mix;
NOINL static void *site_a(void) { void *p = malloc(64); __asm__ volatile("" : "+r"(p)); return p; }
NOINL static void *site_b(void) { void *p = malloc(64); __asm__ volatile("" : "+r"(p)); return p; }
NOINL static void f0(void) {
  for (int i = 0; i < 2000000; i++) {
    void *p = mix && (i & 1) ? site_b() : site_a();
    __asm__ volatile("" : "+r"(p));
    free(p);
  }
}
#define F(n, m) NOINL static void f##n(void) { f##m(); __asm__ volatile("" ::: "memory"); }
F(1, 0) F(2, 1) F(3, 2) F(4, 3) F(5, 4) F(6, 5) F(7, 6) F(8, 7) F(9, 8) F(10, 9) F(11, 10) F(12, 11)
F(13, 12) F(14, 13) F(15, 14) F(16, 15) F(17, 16) F(18, 17) F(19, 18) F(20, 19) F(21, 20) F(22, 21) F(23, 22) F(24, 23)
F(25, 24) F(26, 25) F(27, 26) F(28, 27) F(29, 28) F(30, 29) F(31, 30) F(32, 31) F(33, 32) F(34, 33) F(35, 34) F(36, 35)
F(37, 36) F(38, 37) F(39, 38) F(40, 39) F(41, 40) F(42, 41) F(43, 42) F(44, 43) F(45, 44) F(46, 45) F(47, 46)
int main(int argc, char **argv) {
  mix = argc > 1 && !strcmp(argv[1], "mix");
  f47();
  return 0;
}
