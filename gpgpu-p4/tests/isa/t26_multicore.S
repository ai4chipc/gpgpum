// Copyright (c) 2026 Independent GPGPU Project
// ISA test: two CTAs with a one-way cross-core dependency through the cache
// hierarchy.
//
// CTA 0 publishes a 32-entry payload and then raises a flag.  CTA 1 waits for
// the flag and reads the payload back.  When the dispatcher puts the two CTAs
// on different cores, CTA 1 can only see the payload if the stores of CTA 0
// invalidated the copy CTA 1 may already hold in its L1 data cache, so this
// exercises the L2 invalidation broadcast end to end.
//
// The dependency is one way on purpose: the reference model runs the CTAs of
// a grid one after the other, so CTA 0 always finishes first and CTA 1 never
// has to wait.  A two-way barrier across CTAs would deadlock the reference
// model.
//
// Launched with GRID_X=2, BLOCK_X=32.  The result window is 544 bytes at
// 0x31000:
//   0x31000  signature of CTA 0
//   0x31008  signature of CTA 1
//   0x31010  flag raised by CTA 0
//   0x31018  flag raised by CTA 1
//   0x31020  payload[32], written by CTA 0 and read back by CTA 1
//   0x31120  result[32], written by CTA 1
//
// The core id of each CTA is stored at 0x35000 and 0x35008, outside the
// compared window, so a manual run can confirm that the two CTAs really landed
// on different cores.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // thread id inside the warp
  csrr  s1, 0xCD6            // blockIdx.x
  li    s2, 0x31000          // result window
  li    s3, 0x35000          // core id scratch
  csrr  t0, 0xCC2            // core id
  slli  s4, s0, 3            // tid * 8
  bnez  s1, cta1

// ---- CTA 0: publish the payload, then raise the flag --------------------
cta0:
  sd    t0, 0(s3)            // core id of CTA 0
  li    t1, 0xA5A5000000000001
  sd    t1, 0(s2)            // signature of CTA 0
  li    t2, 0x31020
  add   t3, t2, s4           // &payload[tid]
  li    t4, 0x1000
  add   t4, t4, s0           // payload value
  sd    t4, 0(t3)
  // The flag store is only issued after every payload store has been
  // acknowledged, and a store is acknowledged only once the line has been
  // invalidated everywhere, so the flag implies the payload is visible.
  li    t5, 1
  sd    t5, 16(s2)
  j     done

// ---- CTA 1: wait for the flag, then read the payload back ---------------
cta1:
  li    t5, 1
1:
  ld    t1, 16(s2)
  bne   t1, t5, 1b
  sd    t0, 8(s3)            // core id of CTA 1
  li    t1, 0xA5A5000000000002
  sd    t1, 8(s2)            // signature of CTA 1
  li    t2, 0x31020
  add   t3, t2, s4           // &payload[tid]
  ld    t4, 0(t3)            // written by the other core
  li    t2, 0x31120
  add   t3, t2, s4           // &result[tid]
  li    t1, 0x2000
  add   t1, t1, s0
  xor   t4, t4, t1
  sd    t4, 0(t3)
  li    t5, 2
  sd    t5, 24(s2)
  j     done

done:
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1:
  j     1b
