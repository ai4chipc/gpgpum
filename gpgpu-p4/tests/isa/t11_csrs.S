// Copyright (c) 2026 Independent GPGPU Project
// ISA probe: one result slot per operation, so a mismatch between the RTL and
// the functional reference model names the exact instruction that differs.
//
// Only thread 0 lands in the 256-byte dump window: every thread adds
// tid << 12 to the base address, so threads 1..31 write one page above it.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 12
  add   s2, s1, s2           // thread 0 -> 0x30000
  csrr  t2, 0xCC0
  sd    t2, 0(s2)
  csrr  t2, 0xCC1
  sd    t2, 8(s2)
  csrr  t2, 0xCC2
  sd    t2, 16(s2)
  csrr  t2, 0xCC3
  sd    t2, 24(s2)
  csrr  t2, 0xCC4
  sd    t2, 32(s2)
  csrr  t2, 0xF14
  sd    t2, 40(s2)
  csrr  t2, 0xFC0
  sd    t2, 48(s2)
  csrr  t2, 0xFC1
  sd    t2, 56(s2)
  csrr  t2, 0xFC2
  sd    t2, 64(s2)
  csrr  t2, 0xFC3
  sd    t2, 72(s2)
  csrr  t2, 0xFC4
  sd    t2, 80(s2)
  csrr  t2, 0xCD0
  sd    t2, 88(s2)
  csrr  t2, 0xCD1
  sd    t2, 96(s2)
  csrr  t2, 0xCD2
  sd    t2, 104(s2)
  csrr  t2, 0xCD3
  sd    t2, 112(s2)
  csrr  t2, 0xCD4
  sd    t2, 120(s2)
  csrr  t2, 0xCD5
  sd    t2, 128(s2)
  csrr  t2, 0xCD6
  sd    t2, 136(s2)
  csrr  t2, 0xCD7
  sd    t2, 144(s2)
  csrr  t2, 0xCD9
  sd    t2, 152(s2)
  csrr  t2, 0xCDA
  sd    t2, 160(s2)
  csrr  t2, 0xCDC
  sd    t2, 168(s2)
  csrr  t2, 0xCDE
  sd    t2, 176(s2)
  csrr  t2, 0xCDF
  sd    t2, 184(s2)
  csrr  t2, 0xCE0
  sd    t2, 192(s2)
  csrr  t2, 0xCE1
  sd    t2, 200(s2)
  csrr  t2, 0x340
  sd    t2, 208(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
