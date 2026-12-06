// Copyright (c) 2026 Independent GPGPU Project
// ISA probe: one result slot per operation, so a mismatch between the RTL and
// the functional reference model names the exact instruction that differs.
//
// Only thread 0 lands in the 256-byte dump window: every thread adds
// tid << 12 to the base address, so threads 1..31 write one page above it.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 12
  add   s2, s1, s2           // thread 0 -> 0x30000
  li    a0, 0x0123456789abcdef
  li    a1, 0x0000000000000f0f

  add    t2, a0, a1
  sd    t2, 0(s2)
  sub    t2, a0, a1
  sd    t2, 8(s2)
  sll    t2, a0, a1
  sd    t2, 16(s2)
  srl    t2, a0, a1
  sd    t2, 24(s2)
  sra    t2, a0, a1
  sd    t2, 32(s2)
  slt    t2, a0, a1
  sd    t2, 40(s2)
  sltu   t2, a0, a1
  sd    t2, 48(s2)
  xor    t2, a0, a1
  sd    t2, 56(s2)
  or     t2, a0, a1
  sd    t2, 64(s2)
  and    t2, a0, a1
  sd    t2, 72(s2)
  addi   t2, a0, -1234
  sd    t2, 80(s2)
  slti   t2, a0, 77
  sd    t2, 88(s2)
  sltiu  t2, a0, 77
  sd    t2, 96(s2)
  xori   t2, a0, -1
  sd    t2, 104(s2)
  ori    t2, a0, 0x7ff
  sd    t2, 112(s2)
  andi   t2, a0, 0x5a5
  sd    t2, 120(s2)
  slli   t2, a0, 13
  sd    t2, 128(s2)
  srli   t2, a0, 13
  sd    t2, 136(s2)
  srai   t2, a0, 13
  sd    t2, 144(s2)
  addw   t2, a0, a1
  sd    t2, 152(s2)
  subw   t2, a0, a1
  sd    t2, 160(s2)
  sllw   t2, a0, a1
  sd    t2, 168(s2)
  srlw   t2, a0, a1
  sd    t2, 176(s2)
  sraw   t2, a0, a1
  sd    t2, 184(s2)
  addiw  t2, a0, -999
  sd    t2, 192(s2)
  slliw  t2, a0, 7
  sd    t2, 200(s2)
  srliw  t2, a0, 7
  sd    t2, 208(s2)
  sraiw  t2, a0, 7
  sd    t2, 216(s2)
  lui    t2, 0x12345
  sd    t2, 224(s2)
  auipc  t2, 0x2
  sd    t2, 232(s2)
  mul    t2, a0, a1
  sd    t2, 240(s2)
  mulh   t2, a0, a1
  sd    t2, 248(s2)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
