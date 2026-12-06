// Copyright (c) 2026 Independent GPGPU Project
// ISA test: RISC-V division corner cases

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]
  li    a7, 0

  li    t1, 0x0123456789abcdef
  add   a0, t1, s0

  div    t2, a0, x0          // -1
  xor    a7, a7, t2
  divu   t2, a0, x0          // all ones
  slli   t2, t2, 8
  xor    a7, a7, t2
  rem    t2, a0, x0          // the dividend
  slli   t2, t2, 16
  xor    a7, a7, t2
  remu   t2, a0, x0          // the dividend
  slli   t2, t2, 24
  xor    a7, a7, t2
  divw   t2, a0, x0          // -1
  slli   t2, t2, 32
  xor    a7, a7, t2
  divuw  t2, a0, x0          // all ones (sign extended)
  slli   t2, t2, 40
  xor    a7, a7, t2
  remw   t2, a0, x0          // the dividend (32-bit, sign extended)
  slli   t2, t2, 48
  xor    a7, a7, t2
  remuw  t2, a0, x0          // the dividend (32-bit, sign extended)
  slli   t2, t2, 56
  xor    a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
