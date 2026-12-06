// Copyright (c) 2026 Independent GPGPU Project
// ISA test: vx_wspawn with a count of one and a non-zero target activates
// nothing and does not park the issuing warp (spec/isa.md 4.8).
//
// The pinned software computes active_warps = total_warps_per_core, issues
// vx_wspawn(active_warps, stub) and then runs the worker on the issuing warp
// itself, so a count of one must be a pure no-op. Only vx_wspawn(1, 0) joins.
//
// Result window:
//   [0] 0x2222   written by the launched warp
//   [1] 0x3333   written by the launched warp after the no-op
//   [2] 0        stays zero: the child must never run

  .section .text.init, "ax"
  .globl _start
_start:
  li    s0, 0x30000
  li    t0, 0x2222
  sd    t0, 0(s0)             // result[0]
  li    t3, 1
  lla   t4, child
  .insn r CUSTOM0, 1, 0, x0, t3, t4    // vx_wspawn 1, child: a no-op
  li    t6, 0x3333
  sd    t6, 8(s0)             // result[1], reached without waiting
  .insn r CUSTOM0, 0, 0, x0, x0, x0    // vx_tmc 0, retire
1: j     1b

child:
  li    s0, 0x30000
  li    t0, 0xBAD
  sd    t0, 16(s0)            // result[2], only if a warp was wrongly spawned
  .insn r CUSTOM0, 0, 0, x0, x0, x0    // vx_tmc 0, retire
1: j     1b
