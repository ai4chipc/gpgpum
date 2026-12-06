// Copyright (c) 2026 Independent GPGPU Project
// ISA probe: CSR write semantics (CSRRW / CSRRS / CSRRC and immediate forms).
//
// Only thread 0 lands in the 256-byte dump window: every thread adds
// tid << 12 to the base address.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 12
  add   s2, s1, s2           // thread 0 -> 0x30000

  // csrw replaces the register
  li    t3, 0x1234
  csrw  0x340, t3
  csrr  t2, 0x340
  sd    t2, 0(s2)

  // csrs sets the selected bits
  li    t3, 0x00f0
  csrs  0x340, t3
  csrr  t2, 0x340
  sd    t2, 8(s2)

  // csrc clears the selected bits
  li    t3, 0x0030
  csrc  0x340, t3
  csrr  t2, 0x340
  sd    t2, 16(s2)

  // csrrw returns the old value and replaces the register
  li    t3, 0xabcd
  csrrw t2, 0x340, t3
  sd    t2, 24(s2)
  csrr  t2, 0x340
  sd    t2, 32(s2)

  // csrrs returns the old value and sets the selected bits
  li    t3, 0x000f
  csrrs t2, 0x340, t3
  sd    t2, 40(s2)
  csrr  t2, 0x340
  sd    t2, 48(s2)

  // csrrc returns the old value and clears the selected bits
  li    t3, 0x0003
  csrrc t2, 0x340, t3
  sd    t2, 56(s2)
  csrr  t2, 0x340
  sd    t2, 64(s2)

  // a zero source must not write
  li    t3, 0x5a5a
  csrw  0x340, t3
  csrrsi t2, 0x340, 0
  sd    t2, 72(s2)
  csrr  t2, 0x340
  sd    t2, 80(s2)

  // immediate forms
  csrrci t2, 0x340, 0x0f
  sd    t2, 88(s2)
  csrr  t2, 0x340
  sd    t2, 96(s2)
  csrrwi t2, 0x340, 0x15
  sd    t2, 104(s2)
  csrr  t2, 0x340
  sd    t2, 112(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
