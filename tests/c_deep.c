// A 50-frame chain of distinct functions (no return address twice), then a self-recursion 20 deep,
// then leaks at several sizes: from the chain's leaf (three call sites), from the bottom of the
// recursion. The stack cut and the per-thread memo must give the same sites as the old path:
// 100 + 200 + 300 + 1000 B lost, and 6000 same-site and alternating frees in between.
#include <stdlib.h>
#define NOINL __attribute__((noinline))
NOINL static void leak(size_t n) { void *volatile p = malloc(n); (void)p; }
NOINL static void *alloc_a(size_t n) { void *p = malloc(n); __asm__ volatile("" : "+r"(p)); return p; }
NOINL static void *alloc_b(size_t n) { void *p = malloc(n); __asm__ volatile("" : "+r"(p)); return p; }
NOINL static void f0(void) {
  for (int i = 0; i < 3000; i++) free(alloc_a(64));  // the same stack again and again
  for (int i = 0; i < 3000; i++) free(i & 1 ? alloc_b(64) : alloc_a(64));  // two stacks, alternating
  leak(100);
  leak(200);
  leak(300);
}
#define F(n, m) NOINL static void f##n(void) { f##m(); __asm__ volatile("" ::: "memory"); }
F(1, 0) F(2, 1) F(3, 2) F(4, 3) F(5, 4) F(6, 5) F(7, 6) F(8, 7) F(9, 8) F(10, 9) F(11, 10) F(12, 11)
F(13, 12) F(14, 13) F(15, 14) F(16, 15) F(17, 16) F(18, 17) F(19, 18) F(20, 19) F(21, 20) F(22, 21) F(23, 22) F(24, 23)
F(25, 24) F(26, 25) F(27, 26) F(28, 27) F(29, 28) F(30, 29) F(31, 30) F(32, 31) F(33, 32) F(34, 33) F(35, 34) F(36, 35)
F(37, 36) F(38, 37) F(39, 38) F(40, 39) F(41, 40) F(42, 41) F(43, 42) F(44, 43) F(45, 44) F(46, 45) F(47, 46) F(48, 47)
F(49, 48)
NOINL static void rec(int n) {
  if (n) rec(n - 1);
  else leak(1000);
  __asm__ volatile("" ::: "memory");
}
int main(void) {
  f49();
  rec(20);
  return 0;
}
// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 AMARBARO · amarbaro.org labs
