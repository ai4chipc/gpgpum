// Copyright (c) 2026 Independent GPGPU Project
// ISA test: divergence with vx_split/vx_join, a vx_pred that must *not* narrow
// the split that follows it, and a split whose second path is empty
// (spec/isa.md 4.3-4.5).
//
// Stage 0 uses exactly the shape the pinned LLVM backend emits for a divergent
// if/else: vx_split_n on the predicate, then a conditional branch that is
// uniform inside the current mask, then vx_join. A branch that is not uniform
// inside the mask is a program error (ERR_DIVERGENT), so every branch below is
// uniform within each path.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]

  // ---- stage 0: the compiler shape --------------------------------------
  li    t1, 16
  slt   t2, s0, t1           // predicate: tid < 16
  li    a7, 0
  vx_split_n t3, t2          // path A = {predicate false} = {tid >= 16}
  beqz  t2, 1f               // path A skips the body
  li    a7, 100
  add   a7, a7, s0           // path B: 100 + tid
1:
  vx_join t3
  add   a7, a7, s0           // A: tid, B: 100 + 2*tid
  sd    a7, 0(s2)

  // ---- stage 1: a nested split with two distinct bodies -----------------
  li    t1, 8
  slt   t2, s0, t1           // predicate: tid < 8
  li    a7, 0
  vx_split t4, t2            // path A = {tid < 8}
  bnez  t2, 2f               // path A runs the first body
  li    a7, 1000             // path B
  j     3f
2:
  li    a7, 2000
3:
  vx_join t4
  add   a7, a7, s0
  sd    a7, 8(s2)

  // ---- stage 2: vx_pred must not narrow the path that vx_split selects ----
  // vx_split selects on its own rs1 operand; the predicate state that vx_pred
  // installs is a separate register that no instruction consumes. So path A is
  // {tid < 8} even though vx_pred just installed {tid < 4}, and the branch
  // below tests the split condition, not the predicate.
  li    t1, 4
  slt   t3, s0, t1           // predicate: tid < 4
  li    t5, 0xFFFFFFFF       // restore mask: every thread
  .insn r CUSTOM0, 5, 0, x0, t3, t5   // vx_pred cond, mask
  li    t1, 8
  slt   t2, s0, t1           // split condition: tid < 8
  li    a7, 0
  vx_split t6, t2            // path A = {tid < 8}
  bnez  t2, 4f               // uniform inside both paths
  li    a7, 7                // path B: tid >= 8
  j     5f
4:
  li    a7, 3                // path A: tid < 8
5:
  vx_join t6
  add   a7, a7, s0
  sd    a7, 16(s2)

  // ---- stage 3: a uniform predicate leaves the second path empty --------
  li    t2, 1                // uniformly true
  li    a7, 0
  vx_split t4, t2            // path A = every thread, path B = empty
  bnez  t2, 6f
  li    a7, 55               // never executed
  j     7f
6:
  li    a7, 66
7:
  vx_join t4                 // path B is empty, so the warp reconverges here
  add   a7, a7, s0
  sd    a7, 24(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
8: j     8b
