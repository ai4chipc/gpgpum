// Copyright (c) 2026 Independent GPGPU Project
// ISA test 01: per-thread integer arithmetic and a 64-bit store.
//
// Every thread computes result[tid] = tid * 3 + 7 and stores it to the
// result window at 0x30000. The kernel then drains with vx_wsync and retires
// the warp with vx_tmc 0.
//
// The warp-control instructions are emitted with .insn because the Vortex
// toolchain only provides them as C inline-asm intrinsics (vx_intrinsics.h);
// the assembler has no mnemonic for vx_wsync.
//
//   vx_wsync    = .insn r CUSTOM0, 7, 0, x0, x0, x0
//   vx_tmc x0   = .insn r CUSTOM0, 0, 0, x0, x0, x0

  .section .text.init, "ax"
  .globl _start
_start:
  csrr  t0, 0xCC0            // tid, 0..31
  li    t1, 0x30000          // result window
  slli  t2, t0, 3
  add   t2, t1, t2           // &result[tid]
  li    t3, 3
  mul   t4, t0, t3
  addi  t4, t4, 7            // tid * 3 + 7
  sd    t4, 0(t2)

  .insn r CUSTOM0, 7, 0, x0, x0, x0   // vx_wsync
  .insn r CUSTOM0, 0, 0, x0, x0, x0   // vx_tmc x0 (retire the warp)

  // never reached
1: j     1b
