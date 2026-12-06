// Copyright (c) 2026 Independent GPGPU Project
// ISA probe: every shared-memory access form gets its own result slot, so a
// mismatch between the RTL and the functional reference model names the exact
// access that differs (spec/memory_model.md 1.3, 2.1, 2.3).
//
// Only thread 0 lands in the 256-byte dump window: every thread adds
// tid << 12 to the result base, so threads 1..31 write one page above it.

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  s0, 0xCC0            // tid
  li    s1, 0x30000
  slli  s2, s0, 12
  add   s2, s1, s2           // thread 0 -> 0x30000
  csrr  s3, 0xCDF            // CTA local memory base
  slli  s4, s0, 3
  add   s4, s3, s4           // &smem[tid]

  // slot 0: full 8-byte round trip
  li    t1, 0x0123456789abcdef
  add   t1, t1, s0
  sd    t1, 0(s4)
  ld    t2, 0(s4)
  sd    t2, 0(s2)

  // slot 1: the high word
  lw    t2, 4(s4)
  sd    t2, 8(s2)

  // slot 2: byte 0
  lbu   t2, 0(s4)
  sd    t2, 16(s2)

  // slot 3: bytes 6..7
  lhu   t2, 6(s4)
  sd    t2, 24(s2)

  // slot 4: sub-word stores into the slot of the next thread, then a reload
  li    t3, 0x5a
  sb    t3, 8(s4)
  li    t3, 0x1234
  sh    t3, 10(s4)
  li    t3, 0xdeadbeef
  sw    t3, 12(s4)
  ld    t2, 8(s4)
  sd    t2, 32(s2)

  // slot 5: the slot of the next thread after the ordering point
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  li    t3, 31
  addi  t4, s0, 1
  and   t4, t4, t3
  slli  t4, t4, 3
  add   t4, s3, t4
  ld    t2, 0(t4)
  sd    t2, 40(s2)

  // slot 6: a 64-bit atomic add performed at the banks
  li    t1, 0x100
  add   t5, s4, t1
  li    t3, 0x0102030405060708
  sd    t3, 0(t5)
  li    t1, 0xff
  amoadd.d  t2, t1, (t5)
  sd    t2, 48(s2)

  // slot 7: what the atomic left in the slot
  ld    t2, 0(t5)
  sd    t2, 56(s2)

  // slot 8: a 32-bit atomic add
  li    t1, 0x12345678
  amoadd.w  t2, t1, (t5)
  sd    t2, 64(s2)

  // slot 9: the slot after the 32-bit atomic
  ld    t2, 0(t5)
  sd    t2, 72(s2)

  // slot 10: amoswap
  li    t1, 0x00000000cafebabe
  amoswap.d t2, t1, (t5)
  sd    t2, 80(s2)

  // slot 11: amocas (Zacas); rd carries the expected value in and the old
  // value out, rs2 carries the new value
  li    t2, 0x00000000cafebabe
  li    t1, 0x00000000feedface
  // amocas.d rd, rs2, (rs1) = .insn r 0x2F, 3, 0b0010100, rd, rs1, rs2
  .insn r 0x2f, 3, 0x14, t2, t5, t1
  sd    t2, 88(s2)

  // slot 12: the slot after amocas
  ld    t2, 0(t5)
  sd    t2, 96(s2)

  // slot 13: load-reserved
  lr.d  t2, (t5)
  sd    t2, 104(s2)

  // slot 14: the matching store-conditional must succeed (0)
  li    t1, 0x1122334455667788
  sc.d  t2, t1, (t5)
  sd    t2, 112(s2)

  // slot 15: the slot after the store-conditional
  ld    t2, 0(t5)
  sd    t2, 120(s2)

  // slot 16: a store-conditional without a reservation must fail (1)
  sc.d  t2, t1, (t5)
  sd    t2, 128(s2)

  // slot 17: eight lanes write one byte each of the same word, so the LSU must
  // merge them into a single bank write with a byte mask
  li    t1, 0x800
  add   t5, s3, t1
  srli  t6, s0, 3
  slli  t6, t6, 2
  add   t5, t5, t6          // &word[tid / 8]
  andi  t6, s0, 7
  add   t5, t5, t6          // &byte[tid % 8] of that word
  li    t3, 0xa0
  add   t3, t3, s0
  sb    t3, 0(t5)
  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  li    t1, 0x800
  add   t5, s3, t1
  andi  t6, s0, 3
  slli  t6, t6, 2
  add   t5, t5, t6
  lw    t2, 0(t5)
  sd    t2, 136(s2)

  // slots 18..24: the remaining atomic operations at the banks
  li    t1, 0x100
  add   t5, s4, t1
  li    t3, 0x0102030405060708
  sd    t3, 0(t5)
  li    t1, 0x00000000000000f0
  amoxor.d  t2, t1, (t5)
  sd    t2, 144(s2)
  li    t1, 0x00000000ffff0000
  amoand.d  t2, t1, (t5)
  sd    t2, 152(s2)
  li    t1, 0x00000000000000ff
  amoor.d   t2, t1, (t5)
  sd    t2, 160(s2)
  li    t1, 0x8000000000000000
  amomin.d  t2, t1, (t5)
  sd    t2, 168(s2)
  li    t1, 0x7fffffffffffffff
  amomax.d  t2, t1, (t5)
  sd    t2, 176(s2)
  li    t1, 0x0000000000000001
  amominu.d t2, t1, (t5)
  sd    t2, 184(s2)
  li    t1, 0x7fffffffffffffff
  amomaxu.d t2, t1, (t5)
  sd    t2, 192(s2)

  // slot 25: the slot after the whole atomic sequence
  ld    t2, 0(t5)
  sd    t2, 200(s2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)
1: j     1b
