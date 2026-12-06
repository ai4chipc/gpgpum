// Copyright (c) 2026 Independent GPGPU Project
// ISA test: loads and stores of every width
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

  li    s3, 0x31000
  slli  s4, s0, 4
  add   s4, s3, s4           // 16-byte scratch slot of this thread

  li    t1, 0x0123456789abcdef
  add   t1, t1, s0           // pattern varies with tid
  sd    t1, 0(s4)

  ld    t2, 0(s4)
  xor   a7, a7, t2
  lw    t2, 0(s4)
  slli  t2, t2, 8
  xor   a7, a7, t2
  lwu   t2, 0(s4)
  slli  t2, t2, 16
  xor   a7, a7, t2
  lh    t2, 0(s4)
  slli  t2, t2, 24
  xor   a7, a7, t2
  lhu   t2, 0(s4)
  slli  t2, t2, 32
  xor   a7, a7, t2
  lb    t2, 0(s4)
  slli  t2, t2, 40
  xor   a7, a7, t2
  lbu   t2, 0(s4)
  slli  t2, t2, 48
  xor   a7, a7, t2
  lh    t2, 6(s4)
  slli  t2, t2, 56
  xor   a7, a7, t2

  // uninitialised slot must read as zero
  ld    t2, 8(s4)
  xor   a7, a7, t2

  // sub-word stores then a full reload
  li    t3, 0x5a
  sb    t3, 8(s4)
  li    t3, 0x1234
  sh    t3, 10(s4)
  li    t3, 0xdeadbeef
  sw    t3, 12(s4)
  ld    t2, 8(s4)
  slli  t2, t2, 8
  xor   a7, a7, t2

  // store forwarding through a different width
  lw    t2, 12(s4)
  slli  t2, t2, 16
  xor   a7, a7, t2
  lbu   t2, 9(s4)
  slli  t2, t2, 24
  xor   a7, a7, t2

  // a negative offset reaches the previous thread's slot (zero for tid 0)
  ld    t2, -8(s4)
  slli  t2, t2, 32
  xor   a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
