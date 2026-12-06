// Copyright (c) 2026 Independent GPGPU Project
// ISA test: integer ALU, shift, compare and 32-bit variants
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

  li    t1, 0x0101010101010101
  mul   a0, s0, t1
  li    t1, 0x1234
  add   a0, a0, t1           // a
  slli  a1, s0, 5
  ori   a1, a1, 0x5a         // b

  add   t2, a0, a1
  xor   a7, a7, t2
  sub   t2, a0, a1
  slli  t2, t2, 8
  xor   a7, a7, t2
  sll   t2, a0, a1
  slli  t2, t2, 16
  xor   a7, a7, t2
  srl   t2, a0, a1
  slli  t2, t2, 24
  xor   a7, a7, t2
  sra   t2, a0, a1
  slli  t2, t2, 32
  xor   a7, a7, t2
  slt   t2, a0, a1
  slli  t2, t2, 40
  xor   a7, a7, t2
  sltu  t2, a0, a1
  slli  t2, t2, 48
  xor   a7, a7, t2
  xor   t2, a0, a1
  slli  t2, t2, 56
  xor   a7, a7, t2
  or    t2, a0, a1
  xor   a7, a7, t2
  and   t2, a0, a1
  slli  t2, t2, 8
  xor   a7, a7, t2

  // immediate forms
  addi  t2, a0, -1234
  xor   a7, a7, t2
  slti  t2, a0, 77
  slli  t2, t2, 8
  xor   a7, a7, t2
  sltiu t2, a0, 77
  slli  t2, t2, 16
  xor   a7, a7, t2
  xori  t2, a0, -1
  slli  t2, t2, 24
  xor   a7, a7, t2
  ori   t2, a0, 0x7ff
  slli  t2, t2, 32
  xor   a7, a7, t2
  andi  t2, a0, 0x5a5
  slli  t2, t2, 40
  xor   a7, a7, t2
  slli  t2, a0, 13
  slli  t2, t2, 48
  xor   a7, a7, t2
  srli  t2, a0, 13
  slli  t2, t2, 56
  xor   a7, a7, t2
  srai  t2, a0, 13
  xor   a7, a7, t2

  // 32-bit variants
  addw  t2, a0, a1
  slli  t2, t2, 8
  xor   a7, a7, t2
  subw  t2, a0, a1
  slli  t2, t2, 16
  xor   a7, a7, t2
  sllw  t2, a0, a1
  slli  t2, t2, 24
  xor   a7, a7, t2
  srlw  t2, a0, a1
  slli  t2, t2, 32
  xor   a7, a7, t2
  sraw  t2, a0, a1
  slli  t2, t2, 40
  xor   a7, a7, t2
  addiw t2, a0, -999
  slli  t2, t2, 48
  xor   a7, a7, t2
  slliw t2, a0, 7
  slli  t2, t2, 56
  xor   a7, a7, t2
  srliw t2, a0, 7
  xor   a7, a7, t2
  sraiw t2, a0, 7
  slli  t2, t2, 8
  xor   a7, a7, t2

  // lui / auipc
  lui   t2, 0x12345
  slli  t2, t2, 16
  xor   a7, a7, t2
  auipc t2, 0x2
  slli  t2, t2, 24
  xor   a7, a7, t2

  sd    a7, 0(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
