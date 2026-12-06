// Copyright (c) 2026 Independent GPGPU Project
// ISA test: an empty path A must be parked at the split and never issued
// (spec/isa.md 4.3).
//
// vx_split selects path A from its own rs1 operand. When no active thread
// satisfies the predicate, path A is empty: hardware applies the matching join
// at the split itself, so the warp continues on path B = M & ~A with an unchanged
// mask and no path-A instruction is ever issued.
//
// The discriminating case is stage 0: the region body right after the split
// belongs to path B and contains a nested split/join pair. An implementation that
// kept issuing with an empty mask would push a nested entry whose token reaches no
// thread, and the nested vx_join would then fault on a stale token.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]

  // ---- stage 0: empty path A, the region body belongs to path B ----------
  li    t2, 0                // predicate: uniformly false
  li    a7, 0
  vx_split t3, t2            // path A = {} (parked), path B = every thread
  li    t1, 16
  slt   t4, s0, t1           // tid < 16
  vx_split t5, t4            // nested: A = {tid < 16}, B = {tid >= 16}
  bnez  t4, 1f
  li    a7, 100              // tid >= 16
  j     2f
1:
  li    a7, 200              // tid < 16
2:
  vx_join t5                 // nested join: pops, mask = every thread
  vx_join t3                 // outer join: path A already finished, pops
  add   a7, a7, s0
  sd    a7, 0(s2)

  // ---- stage 1: empty path A in the compiler shape (split + branch) ------
  li    t2, 0
  li    a7, 0
  vx_split t3, t2            // path A = {} (parked)
  beqz  t2, 3f               // uniform inside path B
  li    a7, 999              // path A body: must never be issued
  vx_split t4, s0            // would corrupt the stack if it ran
  vx_join t4
  j     4f
3:
  li    a7, 30
4:
  vx_join t3
  add   a7, a7, s0
  sd    a7, 8(s2)

  // ---- stage 2: empty path A nested inside a diverged region -------------
  li    t1, 8
  slt   t2, s0, t1           // tid < 8
  li    a7, 0
  vx_split t3, t2            // A = {tid < 8}, B = {tid >= 8}
  bnez  t2, 5f               // uniform inside each path
  li    t4, 0
  vx_split t5, t4            // path B splits again, its path A is empty
  li    a7, 50
  vx_join t5
  j     6f
5:
  li    a7, 60               // path A of the outer split: tid < 8
6:
  vx_join t3
  add   a7, a7, s0
  sd    a7, 16(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
7: j     7b
