// Copyright (c) 2026 Independent GPGPU Project
// ISA test: a CSR write under a mask that does not cover the last slice.
//
// The pinned runtime runs its single-threaded parts under vx_tmc 1, so a CSR
// write is routinely issued with only thread 0 active. The value written must
// come from an active thread of the *whole warp*: the write commits on the last
// slice of the instruction, and with eight slices a mask of 1 leaves that slice
// without any active thread. Taking the operand from the last slice alone would
// write zero. The functional reference model writes the CSR once per active
// thread in thread order, so the highest active thread of the warp wins.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]

  // ---- stage 0: mask = 1, no active thread in the last slice ------------
  li    t1, 0x1111
  li    t2, 1
  .insn r CUSTOM0, 0, 0, x0, t2, x0   // vx_tmc 1
  csrw  0x340, t1            // mscratch = 0x1111
  li    t3, 0xFFFFFFFF
  .insn r CUSTOM0, 0, 0, x0, t3, x0   // vx_tmc -1
  csrr  t4, 0x340
  sd    t4, 0(s2)            // every thread: 0x1111

  // ---- stage 1: mask = 0xF0000000, only the last slice is active --------
  li    t1, 0x2222
  li    t2, 0xF0000000
  .insn r CUSTOM0, 0, 0, x0, t2, x0
  csrw  0x340, t1
  li    t3, 0xFFFFFFFF
  .insn r CUSTOM0, 0, 0, x0, t3, x0
  csrr  t4, 0x340
  sd    t4, 8(s2)            // every thread: 0x2222

  // ---- stage 2: mask = 0xF, and csrrs with a zero source must not write --
  li    t1, 0x3333
  li    t2, 0xF
  .insn r CUSTOM0, 0, 0, x0, t2, x0
  csrw  0x340, t1
  li    t1, 0
  csrrs t5, 0x340, t1        // reads 0x3333 and must not write
  li    t3, 0xFFFFFFFF
  .insn r CUSTOM0, 0, 0, x0, t3, x0
  csrr  t4, 0x340
  sd    t4, 16(s2)           // every thread: 0x3333
  sd    t5, 24(s2)           // every thread: 0x3333

  // ---- stage 3: a non-uniform source, the highest active thread wins ----
  li    t2, 0xF0
  .insn r CUSTOM0, 0, 0, x0, t2, x0   // threads 4..7
  li    t6, 0x1000
  add   t1, s0, t6          // 0x1000 + tid, different in every thread
  csrw  0x340, t1            // mscratch = 0x1000 + 7
  li    t3, 0xFFFFFFFF
  .insn r CUSTOM0, 0, 0, x0, t3, x0
  csrr  t4, 0x340
  sd    t4, 32(s2)           // every thread: 0x1007

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
