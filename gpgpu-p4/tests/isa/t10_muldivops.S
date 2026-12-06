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
  li    a0, 0x0123456789abcdef
  li    a1, 0x0000000000000f0f
  li    a2, -3
  li    a3, 0x8000000000000000
  li    a4, 0xffffffff80000001
  li    a5, 0x0000000100000003

  mul    t2, a0, a1
  sd    t2, 0(s2)
  mulh   t2, a0, a1
  sd    t2, 8(s2)
  mulhsu t2, a0, a1
  sd    t2, 16(s2)
  mulhu  t2, a0, a1
  sd    t2, 24(s2)
  mulw   t2, a0, a1
  sd    t2, 32(s2)
  div    t2, a0, a1
  sd    t2, 40(s2)
  divu   t2, a0, a1
  sd    t2, 48(s2)
  rem    t2, a0, a1
  sd    t2, 56(s2)
  remu   t2, a0, a1
  sd    t2, 64(s2)
  divw   t2, a0, a1
  sd    t2, 72(s2)
  divuw  t2, a0, a1
  sd    t2, 80(s2)
  remw   t2, a0, a1
  sd    t2, 88(s2)
  remuw  t2, a0, a1
  sd    t2, 96(s2)
  div    t2, a0, x0
  sd    t2, 104(s2)
  divu   t2, a0, x0
  sd    t2, 112(s2)
  rem    t2, a0, x0
  sd    t2, 120(s2)
  remu   t2, a0, x0
  sd    t2, 128(s2)
  divw   t2, a0, x0
  sd    t2, 136(s2)
  divuw  t2, a0, x0
  sd    t2, 144(s2)
  remw   t2, a0, x0
  sd    t2, 152(s2)
  remuw  t2, a0, x0
  sd    t2, 160(s2)
  div    t2, a3, a2
  sd    t2, 168(s2)
  rem    t2, a3, a2
  sd    t2, 176(s2)
  div    t2, a2, a3
  sd    t2, 184(s2)
  rem    t2, a2, a3
  sd    t2, 192(s2)
  mul    t2, a3, a3
  sd    t2, 200(s2)
  mulh   t2, a3, a3
  sd    t2, 208(s2)
  mulhsu t2, a3, a1
  sd    t2, 216(s2)
  divw   t2, a4, a5
  sd    t2, 224(s2)
  remw   t2, a4, a5
  sd    t2, 232(s2)
  divuw  t2, a4, a5
  sd    t2, 240(s2)
  remuw  t2, a4, a5
  sd    t2, 248(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
