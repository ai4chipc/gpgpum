// Copyright (c) 2026 Independent GPGPU Project
// ISA test: floating-point comparisons, min/max, sign injection, fclass and the
// double-precision path.
//
// The result window is 64 bytes per thread: eight 64-bit words.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // warp-local thread id, 0..31
  li    s1, 0x30000
  li    t0, 64
  mul   s2, s0, t0
  add   s2, s1, s2           // &result[tid]

  csrw  0x001, x0            // fflags = 0
  csrw  0x002, x0            // frm = RNE

  addi  t1, s0, 1
  fcvt.s.w  f0, t1           // a = tid + 1
  li    t2, 0x40000000       // 2.0f
  fmv.w.x  f1, t2
  li    t3, 0x7fc00000       // quiet NaN
  fmv.w.x  f2, t3
  li    t4, 0x00000001       // smallest positive subnormal
  fmv.w.x  f3, t4

  // w0: comparison results packed as bits; feq is quiet, flt and fle signal
  feq.s   t5, f0, f1
  flt.s   t6, f0, f1
  slli  t6, t6, 1
  or    t5, t5, t6
  fle.s   a0, f0, f1
  slli  a0, a0, 2
  or    t5, t5, a0
  feq.s   a1, f0, f2
  slli  a1, a1, 8
  or    t5, t5, a1
  flt.s   a2, f0, f2
  slli  a2, a2, 16
  or    t5, t5, a2
  fle.s   a3, f0, f2
  slli  a3, a3, 24
  or    t5, t5, a3
  sd    t5, 0(s2)

  // w1: fmin | fmax
  fmin.s  f4, f0, f1
  fmax.s  f5, f0, f1
  fmv.x.w t5, f4
  slli  t5, t5, 32
  srli  t5, t5, 32
  fmv.x.w t6, f5
  slli  t6, t6, 32
  or    t5, t5, t6
  sd    t5, 8(s2)

  // w2: sign injection against a negative operand
  li    t6, 0xbf800000       // -1.0f
  fmv.w.x  f15, t6
  fsgnj.s  f6, f0, f15
  fsgnjn.s f7, f0, f15
  fmv.x.w t5, f6
  slli  t5, t5, 32
  srli  t5, t5, 32
  fmv.x.w t6, f7
  slli  t6, t6, 32
  or    t5, t5, t6
  sd    t5, 16(s2)

  // w3: fsgnjx | fclass of a positive normal number
  fsgnjx.s f8, f0, f15
  fclass.s t6, f0
  fmv.x.w t5, f8
  slli  t5, t5, 32
  srli  t5, t5, 32
  slli  t6, t6, 32
  or    t5, t5, t6
  sd    t5, 24(s2)

  // w4: fclass of a quiet NaN and of a subnormal
  fclass.s t5, f2
  fclass.s t6, f3
  slli  t6, t6, 32
  or    t5, t5, t6
  sd    t5, 32(s2)

  // w5: double-precision add
  fcvt.d.s f10, f0
  fcvt.d.s f11, f1
  fadd.d   f12, f10, f11
  fmv.x.d  t5, f12
  sd    t5, 40(s2)

  // w6: double-precision multiply
  fmul.d   f13, f10, f11
  fmv.x.d  t5, f13
  sd    t5, 48(s2)

  // w7: narrow back to single, plus the accrued flags
  fcvt.s.d f14, f12
  fmv.x.w  t5, f14
  slli  t5, t5, 32
  srli  t5, t5, 32
  csrr  t6, 0x001
  slli  t6, t6, 32
  or    t5, t5, t6
  sd    t5, 56(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
