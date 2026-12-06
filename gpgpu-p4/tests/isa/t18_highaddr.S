// Copyright (c) 2026 Independent GPGPU Project
// ISA test: a kernel linked above 4 GiB, exercising the 64-bit program
// counter, instruction fetch from a sparse page and 64-bit data accesses
// (spec/isa.md 2.1, spec/memory_model.md 1.1).
//
// Linked at 0x180000000 and writing to 0x180010000, so every fetch and every
// data access leaves the flat low-memory window of the testbench.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s1, 0xCC0            // warp-local thread id, 0..31
  slli  s2, s1, 3
  li    s0, 0x180010000
  add   s2, s0, s2           // &value[tid]
  li    s3, 0x180010100
  slli  s4, s1, 3
  add   s3, s3, s4           // &flag[tid], 256 bytes above value[]
  li    t0, 0x180000000
  add   t0, t0, s1           // a value that does not fit in 32 bits
  sd    t0, 0(s2)
  ld    t1, 0(s2)
  xor   t2, t0, t1           // zero when the read-back matches the store
  sd    t2, 0(s3)
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc 0, retire the warp
1: j     1b
