// Copyright (c) 2026 Independent GPGPU Project
// ISA test: two warps in one CTA, a warp barrier and cross-warp shared-memory
// visibility (spec/isa.md 4.6/4.8, spec/memory_model.md 2.3).
//
// Launched with BLOCK_X=64, so the CTA holds two 32-thread warps. The result
// window is 512 bytes: 64 threads x 8 bytes.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // warp-local thread id, 0..31
  csrr  s1, 0xCC1            // warp id, 0..1
  slli  s5, s1, 5
  add   s0, s0, s5           // CTA-linear thread id, 0..63
  li    s2, 0x30000
  slli  s3, s0, 3
  add   s3, s2, s3           // &result[tid]
  csrr  s4, 0xCDF            // CTA local memory base
  li    a7, 0

  // every thread publishes its own id into its shared-memory slot
  li    t1, 0x1000
  add   t1, t1, s0
  slli  t2, s0, 3
  add   t2, s4, t2           // &smem[tid]
  sd    t1, 0(t2)

  // vx_barrier: both warps of the CTA must arrive before either continues
  li    t3, 0x100            // barrier id 1, cta 0
  li    t4, 2                // num_warps
  .insn r CUSTOM0, 4, 0, x0, t3, t4

  // read the slot of the partner thread in the other warp
  li    t5, 32
  xor   t6, s0, t5           // tid ^ 32
  slli  t6, t6, 3
  add   t6, s4, t6
  ld    t2, 0(t6)
  add   a7, a7, t2

  // the warp id must be observable
  slli  t1, s1, 8
  add   a7, a7, t1

  sd    a7, 0(s3)
  // the load drains the store above before the warp retires; a barrier alone
  // does not order the memory system against the retirement
  ld    t2, 0(s3)
  .insn r CUSTOM0, 4, 0, x0, t3, t4   // both warps meet again
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
