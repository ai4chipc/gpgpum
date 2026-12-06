// Copyright (c) 2026 Independent GPGPU Project
// ISA test: atomic read-modify-write operations and LR/SC.
//
// Every thread works on a private 8-byte slot so the per-thread old values are
// unambiguous, and accumulates the results into result[tid] at 0x30000.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]
  li    a7, 0

  li    s3, 0x31000
  slli  s4, s0, 3
  add   s4, s3, s4           // &slot[tid]

  li    t1, 0x1111111111111111
  sd    t1, 0(s4)

  li    t1, 0x0f0f0f0f0f0f0f0f
  amoadd.d  t2, t1, (s4)
  xor   a7, a7, t2
  amoswap.d t2, t1, (s4)
  xor   a7, a7, t2
  amoxor.d  t2, t1, (s4)
  xor   a7, a7, t2
  amoand.d  t2, t1, (s4)
  xor   a7, a7, t2
  amoor.d   t2, t1, (s4)
  xor   a7, a7, t2
  amomin.d  t2, t1, (s4)
  xor   a7, a7, t2
  amomax.d  t2, t1, (s4)
  xor   a7, a7, t2
  amominu.d t2, t1, (s4)
  xor   a7, a7, t2
  amomaxu.d t2, t1, (s4)
  xor   a7, a7, t2
  ld    t2, 0(s4)
  slli  t2, t2, 8
  xor   a7, a7, t2

  // load-reserved / store-conditional
  lr.d  t2, (s4)
  slli  t2, t2, 16
  xor   a7, a7, t2
  li    t1, 0x2222222222222222
  sc.d  t2, t1, (s4)
  slli  t2, t2, 24
  xor   a7, a7, t2
  ld    t2, 0(s4)
  slli  t2, t2, 32
  xor   a7, a7, t2
  // a second store-conditional without a fresh reservation must fail
  sc.d  t2, t1, (s4)
  slli  t2, t2, 40
  xor   a7, a7, t2

  // 32-bit variants
  li    t1, 0x33333333
  amoadd.w  t2, t1, (s4)
  slli  t2, t2, 48
  xor   a7, a7, t2
  lw    t2, 0(s4)
  slli  t2, t2, 56
  xor   a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
