// Copyright (c) 2026 Independent GPGPU Project
// ISA test: uniform branches, jumps and a counted loop
//
// Every thread accumulates its results into a7 and stores it to
// result[tid] at 0x30000. The functional reference model in
// tools/refmodel/gpgpu_ref.py computes the same value independently.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]
  li    a7, 0                // accumulator

  // every branch below is warp-uniform by construction: the operands come from
  // constants or from the warp id, never from the thread id
  csrr  s3, 0xCC1            // warp id (0 for a single-warp CTA)
  li    t1, 10
  li    t2, 20

  beq   t1, t2, 9f
  bne   t1, t2, 1f
  j     9f
1:
  blt   t1, t2, 2f
  j     9f
2:
  bge   t1, t2, 9f
  bltu  t1, t2, 3f
  j     9f
3:
  bgeu  t1, t2, 9f
  li    t3, 0x11
  xor   a7, a7, t3

  // a loop with a warp-uniform trip count
  li    t4, 0                // i
  li    t5, 0                // sum
4:
  bge   t4, s3, 5f
  slli  t6, s0, 2
  add   t6, t6, t4           // tid*4 + i
  add   t5, t5, t6
  addi  t4, t4, 1
  j     4b
5:
  slli  t5, t5, 8
  xor   a7, a7, t5

  // jal / jalr
  jal   ra, 6f
6:
  xor   a7, a7, ra
  la    t6, 7f
  jalr  ra, 0(t6)
7:
  slli  ra, ra, 16
  xor   a7, a7, ra
  j     8f
9:
  li    t3, 0x22
  slli  t3, t3, 24
  xor   a7, a7, t3
8:
  nop

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
