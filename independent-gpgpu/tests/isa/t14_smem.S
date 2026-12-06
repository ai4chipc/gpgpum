// Copyright (c) 2026 Independent GPGPU Project
// ISA test: the CTA local-memory aperture, which is served by the on-chip
// shared memory instead of the memory system (spec/memory_model.md 1.3/2.1).
//
// The aperture base comes from CSR 0xCDF, so the test does not hard-code it.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]
  li    a7, 0

  csrr  s3, 0xCDF            // CTA local memory base
  slli  s4, s0, 3
  add   s4, s3, s4           // &smem[tid]

  li    t1, 0x0123456789abcdef
  add   t1, t1, s0
  sd    t1, 0(s4)
  ld    t2, 0(s4)
  xor   a7, a7, t2

  // sub-word accesses inside the aperture
  lw    t2, 4(s4)
  slli  t2, t2, 8
  xor   a7, a7, t2
  lbu   t2, 0(s4)
  slli  t2, t2, 16
  xor   a7, a7, t2
  lhu   t2, 6(s4)
  slli  t2, t2, 24
  xor   a7, a7, t2

  // sub-word store followed by a full reload
  li    t3, 0x5a
  sb    t3, 8(s4)
  li    t3, 0x1234
  sh    t3, 10(s4)
  li    t3, 0xdeadbeef
  sw    t3, 12(s4)
  ld    t2, 8(s4)
  slli  t2, t2, 32
  xor   a7, a7, t2

  // every thread reads the slot of its neighbour, so all stores must have
  // landed before any thread gets here
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  li    t3, 31
  addi  t4, s0, 1
  and   t4, t4, t3
  slli  t4, t4, 3
  add   t4, s3, t4
  ld    t2, 0(t4)
  slli  t2, t2, 40
  xor   a7, a7, t2

  // the A-extension atomics are performed at the shared-memory banks
  // (spec/memory_model.md 2.3), so they must work inside the aperture
  li    t1, 0x100
  add   t5, s4, t1           // a second per-thread slot inside the aperture
  li    t3, 0x0102030405060708
  sd    t3, 0(t5)
  li    t1, 0x00000000000000ff
  amoadd.d  t2, t1, (t5)
  xor   a7, a7, t2           // the old value
  li    t1, 0x00000000000000f0
  amoxor.d  t2, t1, (t5)
  xor   a7, a7, t2
  li    t1, 0x8000000000000000
  amomin.d  t2, t1, (t5)
  xor   a7, a7, t2
  li    t1, 0x7fffffffffffffff
  amomaxu.d t2, t1, (t5)
  xor   a7, a7, t2
  li    t1, 0x12345678
  amoadd.w  t2, t1, (t5)     // 32-bit atomic: only the low word is written
  xor   a7, a7, t2
  ld    t2, 0(t5)
  xor   a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
