// Copyright (c) 2026 Independent GPGPU Project
// ISA test: thread, warp, CTA and device identity CSRs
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

  // mcycle / minstret are deliberately not read: they are timing dependent and
  // cannot be compared against the reference model
  csrr  t2, 0xCC0            // thread id
  xor   a7, a7, t2
  csrr  t2, 0xCC1            // warp id
  slli  t2, t2, 8
  xor   a7, a7, t2
  csrr  t2, 0xCC2            // core id
  slli  t2, t2, 16
  xor   a7, a7, t2
  csrr  t2, 0xF14            // mhartid
  slli  t2, t2, 24
  xor   a7, a7, t2
  csrr  t2, 0xFC0            // num threads
  slli  t2, t2, 32
  xor   a7, a7, t2
  csrr  t2, 0xFC1            // num warps
  slli  t2, t2, 40
  xor   a7, a7, t2
  csrr  t2, 0xFC2            // num cores
  slli  t2, t2, 48
  xor   a7, a7, t2
  csrr  t2, 0xFC4            // num barriers
  slli  t2, t2, 56
  xor   a7, a7, t2

  csrr  t2, 0xCD0            // cta id
  xor   a7, a7, t2
  csrr  t2, 0xCD1            // cta rank
  slli  t2, t2, 8
  xor   a7, a7, t2
  csrr  t2, 0xCD2            // cta size
  slli  t2, t2, 16
  xor   a7, a7, t2
  csrr  t2, 0xCD3            // threadIdx.x
  slli  t2, t2, 24
  xor   a7, a7, t2
  csrr  t2, 0xCD4            // threadIdx.y
  slli  t2, t2, 32
  xor   a7, a7, t2
  csrr  t2, 0xCD5            // threadIdx.z
  slli  t2, t2, 40
  xor   a7, a7, t2
  csrr  t2, 0xCD6            // blockIdx.x
  slli  t2, t2, 48
  xor   a7, a7, t2
  csrr  t2, 0xCD7            // blockIdx.y
  slli  t2, t2, 56
  xor   a7, a7, t2

  csrr  t2, 0xCD9            // blockDim.x
  xor   a7, a7, t2
  csrr  t2, 0xCDA            // blockDim.y
  slli  t2, t2, 8
  xor   a7, a7, t2
  csrr  t2, 0xCDC            // gridDim.x
  slli  t2, t2, 16
  xor   a7, a7, t2
  csrr  t2, 0xCDE            // gridDim.z
  slli  t2, t2, 24
  xor   a7, a7, t2
  csrr  t2, 0xCDF            // CTA local memory base
  slli  t2, t2, 32
  xor   a7, a7, t2
  csrr  t2, 0xFC3            // device local memory base
  slli  t2, t2, 40
  xor   a7, a7, t2
  csrr  t2, 0xCE0            // cluster size
  slli  t2, t2, 48
  xor   a7, a7, t2
  csrr  t2, 0xCE1            // kernel entry
  slli  t2, t2, 56
  xor   a7, a7, t2

  // mscratch is initialised with the kernel argument pointer at activation
  csrr  t2, 0x340
  xor   a7, a7, t2

  // a writable CSR round-trip
  li    t3, 0x1234
  csrw  0x340, t3
  csrr  t2, 0x340
  slli  t2, t2, 8
  xor   a7, a7, t2
  csrs  0x340, t3
  csrr  t2, 0x340
  slli  t2, t2, 16
  xor   a7, a7, t2
  csrc  0x340, t3
  csrr  t2, 0x340
  slli  t2, t2, 24
  xor   a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
