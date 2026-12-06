// Copyright (c) 2026 Independent GPGPU Project
// ISA test: vx_wspawn warp generation and join, MSCRATCH inheritance, the
// warp-local thread id and retirement by an empty vx_tmc mask
// (spec/isa.md 4.3/4.5).
//
// One warp is launched. It writes MSCRATCH, spawns two more warps with
// vx_wspawn 3, and joins with vx_wspawn 1,0. The spawned warps must observe
// the inherited MSCRATCH and their own warp-local thread id.
//
// Result window, one 64-bit slot per warp plus one join marker:
//   [0] 0x1111                      written by the launched warp
//   [1] 0xC0000000 | 1<<16 | 0<<8 | 0x34   warp 1
//   [2] 0xC0000000 | 2<<16 | 0<<8 | 0x34   warp 2
//   [3] 0x600D                      written after the join released

  .section .text.init, "ax"
  .globl _start
_start:
  li    s0, 0x30000
  li    t0, 0x1111
  sd    t0, 0(s0)             // result[0]

  li    t2, 0x5A5A1234
  csrw  0x340, t2             // MSCRATCH that the spawned warps inherit
  li    t3, 3                 // three warps in total, so two are spawned
  lla   t4, child
  .insn r CUSTOM0, 1, 0, x0, t3, t4    // vx_wspawn 3, child

  li    t5, 1
  .insn r CUSTOM0, 1, 0, x0, t5, x0    // vx_wspawn 1, 0 -> join

  li    t6, 0x600D
  sd    t6, 24(s0)            // result[3], only reachable after the join
  .insn r CUSTOM0, 0, 0, x0, x0, x0    // vx_tmc 0, retire
1: j     1b

child:
  li    t6, 1
  .insn r CUSTOM0, 0, 0, x0, t6, x0    // vx_tmc 1: only thread 0 continues
  li    s0, 0x30000
  csrr  s1, 0xCC1             // warp id, 1 or 2
  csrr  s2, 0xCC0             // warp-local thread id, 0 for thread 0
  csrr  s3, 0x340             // inherited MSCRATCH
  li    t0, 0xC0000000
  slli  t1, s1, 16
  or    t0, t0, t1
  slli  t1, s2, 8
  or    t0, t0, t1
  andi  t1, s3, 0xFF          // low byte of the inherited MSCRATCH
  or    t0, t0, t1
  slli  t1, s1, 3
  add   t1, s0, t1
  sd    t0, 0(t1)             // result[wid]
  .insn r CUSTOM0, 0, 0, x0, x0, x0    // vx_tmc 0, retire
1: j     1b
