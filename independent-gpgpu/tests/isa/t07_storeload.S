// Copyright (c) 2026 Independent GPGPU Project
// ISA test: store-to-load round trip through global memory

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 3
  add   s2, s1, s2           // &result[tid]
  li    a7, 0

  li    s3, 0x31000
  slli  s4, s0, 4
  add   s4, s3, s4           // 16-byte scratch slot of this thread

  li    t1, 0x0123456789abcdef
  add   t1, t1, s0
  sd    t1, 0(s4)
  ld    a7, 0(s4)            // must come back unchanged

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
