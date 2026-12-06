// Copyright (c) 2026 Independent GPGPU Project
// ISA test: single-precision arithmetic, the fused multiply-add family and the
// integer conversions.
//
// Every thread works on its own operands, so the results differ per lane and a
// lane mix-up cannot hide behind a uniform value. The result window is 72 bytes
// per thread: nine 64-bit words.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // warp-local thread id, 0..31
  li    s1, 0x30000
  li    t0, 72
  mul   s2, s0, t0
  add   s2, s1, s2           // &result[tid]

  csrw  0x001, x0            // fflags = 0
  csrw  0x002, x0            // frm = RNE

  addi  t1, s0, 1
  fcvt.s.w  f0, t1           // a = tid + 1
  li    t2, 0x3f000000       // 0.5f
  fmv.w.x  f1, t2
  li    t3, 0x40400000       // 3.0f
  fmv.w.x  f2, t3

  fadd.s   f3, f0, f1        // a + 0.5
  fsub.s   f4, f0, f2        // a - 3
  fmul.s   f5, f0, f2        // a * 3
  fdiv.s   f6, f0, f2        // a / 3
  fsqrt.s  f7, f0            // sqrt(a)
  fmadd.s  f8, f0, f1, f2    // a*0.5 + 3
  fmsub.s  f9, f0, f1, f2    // a*0.5 - 3
  fnmsub.s f10, f0, f1, f2   // -(a*0.5) + 3
  fnmadd.s f11, f0, f1, f2   // -(a*0.5) - 3

  // w0: the whole 64-bit register, which also proves the NaN boxing of a
  // single-precision value
  fmv.x.d  t4, f3
  sd    t4, 0(s2)

  // w1: fsub | fmul
  fmv.x.w  t4, f4
  slli  t4, t4, 32
  srli  t4, t4, 32
  fmv.x.w  t5, f5
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 8(s2)

  // w2: fdiv | fsqrt
  fmv.x.w  t4, f6
  slli  t4, t4, 32
  srli  t4, t4, 32
  fmv.x.w  t5, f7
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 16(s2)

  // w3: fmadd | fmsub
  fmv.x.w  t4, f8
  slli  t4, t4, 32
  srli  t4, t4, 32
  fmv.x.w  t5, f9
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 24(s2)

  // w4: fnmsub | fnmadd
  fmv.x.w  t4, f10
  slli  t4, t4, 32
  srli  t4, t4, 32
  fmv.x.w  t5, f11
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 32(s2)

  // w5: float -> 32-bit integer, signed and unsigned
  fcvt.w.s  t4, f0
  slli  t4, t4, 32
  srli  t4, t4, 32
  fcvt.wu.s t5, f0
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 40(s2)

  // w6/w7: float -> 64-bit integer, signed and unsigned
  fcvt.l.s  t4, f5
  sd    t4, 48(s2)
  fcvt.lu.s t4, f5
  sd    t4, 56(s2)

  // w8: integer -> float, and the accrued exception flags
  li    t6, 1000
  mul   t6, s0, t6
  fcvt.s.w  f12, t6
  fmv.x.w  t4, f12
  slli  t4, t4, 32
  srli  t4, t4, 32
  csrr  t5, 0x001            // fflags: NX from the division and the square root
  slli  t5, t5, 32
  or    t4, t4, t5
  sd    t4, 64(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
