// Copyright (c) 2026 Independent GPGPU Project
// ISA test: rounding modes, the accrued exception flags and the gating of flags
// from inactive lanes.
//
// The result window is 40 bytes per thread: five 64-bit words.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // warp-local thread id, 0..31
  li    s1, 0x30000
  li    t0, 40
  mul   s2, s0, t0
  add   s2, s1, s2           // &result[tid]

  csrw  0x001, x0            // fflags = 0
  csrw  0x002, x0            // frm = RNE

  li    t1, 0x3f800000       // 1.0f
  fmv.w.x  f0, t1
  li    t2, 0x40400000       // 3.0f
  fmv.w.x  f1, t2

  fdiv.s   f2, f0, f1, rne
  fdiv.s   f3, f0, f1, rtz
  fdiv.s   f4, f0, f1, rup
  fdiv.s   f5, f0, f1, rdn
  fdiv.s   f6, f0, f1, rmm

  // w0: rne | rtz
  fmv.x.w  t3, f2
  slli  t3, t3, 32
  srli  t3, t3, 32
  fmv.x.w  t4, f3
  slli  t4, t4, 32
  or    t3, t3, t4
  sd    t3, 0(s2)

  // w1: rup | rdn
  fmv.x.w  t3, f4
  slli  t3, t3, 32
  srli  t3, t3, 32
  fmv.x.w  t4, f5
  slli  t4, t4, 32
  or    t3, t3, t4
  sd    t3, 8(s2)

  // w2: rmm | the dynamic mode, which must follow frm = RTZ
  li    t5, 1
  csrw  0x002, t5
  fdiv.s   f7, f0, f1, dyn
  fmv.x.w  t3, f6
  slli  t3, t3, 32
  srli  t3, t3, 32
  fmv.x.w  t4, f7
  slli  t4, t4, 32
  or    t3, t3, t4
  sd    t3, 16(s2)

  // w3: the accrued flags; 1/3 is inexact in every rounding mode
  csrr  t3, 0x001
  sd    t3, 24(s2)

  // w4: only threads 0..7 stay active. Their divisor is 1.0, so the division
  // raises nothing; the inactive lanes hold a divisor of 0.0 and must not
  // contribute their divide-by-zero flag to fflags.
  csrw  0x001, x0            // fflags = 0
  fmv.w.x  f0, t1            // 1.0 in every lane
  slti  t5, s0, 8
  fcvt.s.w f1, t5            // 1.0 for threads 0..7, 0.0 for the others
  li    t6, 0xFF
  .insn r CUSTOM0, 0, 0, x0, t6, x0   // vx_tmc 0xFF
  fdiv.s   f2, f0, f1
  csrr  t3, 0x001
  sd    t3, 32(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
