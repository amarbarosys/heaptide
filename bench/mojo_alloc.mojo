# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 AMARBARO · amarbaro.org labs
# What heaptide costs a Mojo program whose allocations come from deep code: a recursion 40 frames deep
# (the depth is a parameter, so every frame is its own function with its own return address: a plain
# self-recursion would be cut at its first repeat), then 1M List and 1M String allocations at its
# bottom. Prints a checksum (the same bare and profiled).
# Build: mojo build -g bench/mojo_alloc.mojo -o .work/bench/mojo_alloc


@no_inline
def leaf(n: Int) -> Int:
    var acc = 0
    for i in range(n):
        var l = List[Int](capacity=16)
        l.append(i)
        l.append(acc)
        var s = String("kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk") + String(i)
        acc = (acc * 31 + l[0] + l[1] + s.byte_length()) & 0xFFFFFFFF
    return acc


@no_inline
def rec[depth: Int](n: Int) -> Int:
    comptime if depth == 0:
        return leaf(n)
    else:
        return rec[depth - 1](n) + depth


def main():
    print(rec[40](1000000))
