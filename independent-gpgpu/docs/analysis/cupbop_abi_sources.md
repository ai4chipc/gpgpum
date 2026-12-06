# Provenance: CuPBoP / Vortex ABI and ISA sources

Status: draft v1.0 (Specification Agent)

This table is the audit trail for `spec/isa.md`, `spec/abi.md`, `spec/memory_model.md` and
`spec/isa_contract.json`. Every normative statement in those files traces to one of the
sources below.

## 0. Source inventory

| Tag | Repository | Commit | Branch / version | How obtained |
|---|---|---|---|---|
| **V-PIN** | `vortexgpgpu/vortex` | `50cb174546ec69a3869b42b8871e932e4440511f` | master (pinned by CuPBoP_Vortex) | `git fetch --depth=1` into `third_party/vortex` |
| **V-MST** | `vortexgpgpu/vortex` | `26e042b4f41d7f66dcb0f8beaba24fdc45381889` | master (also checked out under `third_party/vortex`) | pre-existing sparse checkout |
| **L-VX** | `vortexgpgpu/llvm` | `ca6791f23d06f042741bfe3f437e894c818ea0b3` | `vortex_3.x` (pinned by CuPBoP_Vortex) | blobless fetch + raw.githubusercontent |
| **CUP** | `cupbop/CuPBoP_Vortex` | `e0f6607f18a6628af57fe97791a8367eacada781` | master, release *Volt v1.1* | pre-existing checkout |
| **GNUAS** | sourceware binutils manual | n/a | *RISC-V Formats* section | public documentation |

**Clean-room statement.** Only the paths listed in this document were read. The Vortex
hardware tree (`hw/**`) and the SimX simulator (`sim/**`) were **not** checked out and **not**
read; the sparse checkout under `third_party/vortex` deliberately excludes them. The only
mention of `hw/`- or `sim/`-resident files in this project is the symbolic DCR name list
that the *software* uses, which is a software-side contract, not RTL.

---

## 1. `spec/isa.md` — instruction encodings

| # | Fact | Source | Path | Lines |
|---:|---|---|---|---|
| 1.1 | Custom opcodes CUSTOM0..3 = 0x0B/0x2B/0x5B/0x7B | V-MST | `sw/kernel/include/vx_intrinsics.h` | 34-37 |
| 1.2 | Same opcodes as LLVM instructions | L-VX | `llvm/lib/Target/RISCV/RISCVInstrInfoVX.td` | 3-6 |
| 1.3 | `.insn r` third operand is **funct7** (not funct5) | GNUAS | *RISC-V Formats*, `.insn` pseudo directive table | n/a |
| 1.4 | `.insn r4` field layout `rs3\|funct2\|rs2\|rs1\|funct3\|rd\|opcode` | GNUAS | same | n/a |
| 1.5 | `vx_tmc` funct3=0 funct7=0, rd=x0, rs1=mask, rs2=x0 | V-MST / V-PIN | `sw/kernel/include/vx_intrinsics.h` | 113-129 |
| 1.6 | `vx_pred` funct3=5 rd=x0; `vx_pred_n` funct3=5 rd=x1 | V-MST / V-PIN | same | 131-139 |
| 1.7 | `vx_pred`/`vx_pred_n` rd convention confirmed on the LLVM side | L-VX | `RISCVInstrInfoVX.td` | 35-42 |
| 1.8 | `vx_wspawn` funct3=1, rs1=num_warps, rs2=func_ptr | V-MST / V-PIN | `vx_intrinsics.h` | 141-145 |
| 1.9 | `vx_split` funct3=2 rs2=x0; `vx_split_n` funct3=2 rs2=x1 | V-MST / V-PIN | `vx_intrinsics.h` | 147-159 |
| 1.10 | `vx_split`/`vx_split_n` rs2 convention confirmed on the LLVM side | L-VX | `RISCVInstrInfoVX.td` | 19-26 |
| 1.11 | `vx_join` funct3=3, rs1=stack token | V-MST / V-PIN | `vx_intrinsics.h` | 161-164 |
| 1.12 | `vx_barrier` funct3=4, rs1=barrier id, rs2=num_warps | V-MST / V-PIN | `vx_intrinsics.h` | 166-169 |
| 1.13 | `vx_wsync` funct3=7 | V-MST / V-PIN | `vx_intrinsics.h` | 243-245 |
| 1.14 | `vx_vote_all/any/uni/ballot` funct7=1, funct3=0..3 | V-MST / V-PIN | `vx_intrinsics.h` | 381-407 |
| 1.15 | `vx_shfl_up/down/bfly/idx` funct7=1, funct3=4..7 | V-MST / V-PIN | `vx_intrinsics.h` | 409-449 |
| 1.16 | shuffle `bc = (mask<<12)\|(cval<<6)\|bval` | V-MST / V-PIN | `vx_intrinsics.h` | 410-421, 436-448 |
| 1.17 | `VX_QUAD_CVAL=3`, `VX_QUAD_MASK=0x3c` | V-MST / V-PIN | `vx_intrinsics.h` | 425-433 |
| 1.18 | inactive source lane returns the reader's own value | V-MST / V-PIN | `vx_intrinsics.h` | 430-431 |
| 1.19 | `vx_wgather` R4 form, src_lane in funct2, rd pinned to x31/x30 | V-MST / V-PIN | `vx_intrinsics.h` | 503-541 |
| 1.20 | `vx_wgather` / `vx_tex` / `vx_rop` machine encodings | L-VX | `RISCVInstrInfoVX.td` | 47-52 |
| 1.21 | `vx_barrier_arrive` funct3=6 rd=phase; `vx_barrier_wait` rd=x0 rs2=phase | V-MST / V-PIN | `vx_intrinsics.h` | 560-583 |
| 1.22 | `vx_barrier_expect_tx` reuses the opcode with `rs2[31]=1` | V-MST / V-PIN | `vx_intrinsics.h` | 585-603 |
| 1.23 | `vx_packlb_f` funct3=1 funct7=4; `vx_packlh_f` funct3=2 funct7=4 | V-MST / V-PIN | `vx_intrinsics.h` | 605-637 |
| 1.24 | `vx_fence` = `fence iorw, iorw` | V-MST / V-PIN | `vx_intrinsics.h` | 371-374 |
| 1.25 | Only tmc/wspawn/split/split_n/join/bar/pred/pred_n exist as LLVM machine instructions | L-VX | `RISCVInstrInfoVX.td` | 9-51 |
| 1.26 | Compiler-lowered divergence uses `int_riscv_vx_split`/`vx_join`/`vx_tmc`/`vx_bar` | L-VX | `RISCVInstrInfoVX.td` | 57-104 |
| 1.27 | Divergence pipeline exists in the compiler | L-VX | `llvm/lib/Target/RISCV/VortexBranchDivergence.cpp` | whole file |
| 1.28 | Vortex vendor feature name `FeatureVendorXVortex` / `HasVendorXVortex` | L-VX | `llvm/lib/Target/RISCV/RISCVFeatures.td` | 1181-1187 |
| 1.29 | `-march=rv64imafd -mabi=lp64d` | V-PIN | `sw/kernel/Makefile` | 5 |
| 1.30 | `-Xclang -target-feature -Xclang +xvortex` | V-PIN | `sw/kernel/Makefile` | 16 |

---

## 2. `spec/isa.md` — CSR map

| # | Fact | Source | Path | Lines |
|---:|---|---|---|---|
| 2.1 | Thread/warp/core id CSRs 0xCC0-0xCC2, active warps/threads 0xCC3/0xCC4 | V-MST | `VX_types.toml` | 570-574 |
| 2.2 | Same CSRs (identical numbers in the pinned tree) | V-PIN | `VX_types.toml` | 536-540 |
| 2.3 | Num threads/warps/cores, local-mem base, num barriers 0xFC0-0xFC4 | V-MST | `VX_types.toml` | 575-579 |
| 2.4 | Same CSRs in the pinned tree | V-PIN | `VX_types.toml` | 541-545 |
| 2.5 | CTA CSRs 0xCD0-0xCE1 (id, rank, size, thread/block ids, block/grid dims, lmem addr, cluster size, CTA entry) | V-MST | `VX_types.toml` | 582-606 |
| 2.6 | Same CTA CSRs in the pinned tree | V-PIN | `VX_types.toml` | 548-572 |
| 2.7 | Machine CSRs (mstatus, misa, mtvec, mscratch, mepc, mcause, mtval, satp, pmp, fflags/frm/fcsr, mvendorid/marchid/mimpid, mhartid) | V-MST | `VX_types.toml` | 540-567 |
| 2.8 | `mscratch` = 0x340 used for the kernel args pointer | V-MST | `VX_types.toml` | 558 |
| 2.9 | `mcycle` 0xB00, `mcycle_h` 0xB80, `minstret` 0xB02/0xB82 | V-MST | `VX_types.toml` | 634-639 |
| 2.10 | MPM base 0xB00 / high 0xB80 | V-MST | `VX_types.toml` | 5-6 |
| 2.11 | MPM counter set (core map) | V-MST | `VX_types.toml` | 644-708 |
| 2.12 | Conflicting second MPM map (icache/dcache/l2cache) | V-MST | `VX_types.toml` | 714-756 |
| 2.13 | LLVM uses the same CSR numbers (0xFC0-0xFC3, 0xCC0-0xCC4) under historical names (`nt`,`nw`,`nc`,`ng`,`tid`,`wid`,`cid`,`gid`,`tmask`) | L-VX | `RISCVInstrInfoVX.td` | 53-60 |
| 2.14 | Device identity CSRs read 0 | V-MST | `VX_types.toml` | 10-13, 540-542 |

---

## 3. `spec/abi.md` — launch model, entry state, binary format

| # | Fact | Source | Path | Lines |
|---:|---|---|---|---|
| 3.1 | CuPBoP_Vortex pins vortex/llvm/pocl/cupbop commits | CUP | `git ls-tree HEAD` | submodule entries |
| 3.2 | Submodule URLs and branches (`vortexgpgpu/vortex` master, `vortexgpgpu/llvm` vortex_3.x, `cupbop/CuPBoP_Vortex` vortex3.0) | CUP | `.gitmodules` | 1-16 |
| 3.3 | Release identity *Volt v1.1* / *LLVM vortex_3.x with divergence levels* | CUP | commit message of `e0f6607` | n/a |
| 3.4 | Runtime launch path is KMU + DCR + CMD_LAUNCH | V-PIN | `sw/runtime/common/legacy_runtime.cpp` | 151-153, 181-192, 222-223, 230 |
| 3.5 | KMU descriptor DCR names and their values | V-MST | `sw/runtime/common/queue.cpp` | 380-505 |
| 3.6 | `kernel_pc` -> KERNEL_ENTRY, `program_pc` -> STARTUP_ADDR | V-MST | `sw/runtime/common/queue.cpp` | 385-397 |
| 3.7 | Kernel args staged in a scratch slot, address -> STARTUP_ARG | V-MST | `sw/runtime/common/queue.cpp` | 424-470 |
| 3.8 | warp_step computation `tpw % bd.x`, `(tpw/bd.x) % bd.y`, ... | V-MST | `sw/runtime/common/queue.cpp` | 418-426 |
| 3.9 | CP wire opcodes and CP register offsets | V-MST | `sw/runtime/common/device.cpp` | 60-101 |
| 3.10 | KMU entry model description | V-PIN | `sw/kernel/src/vx_start.S` | 32-60 |
| 3.11 | `_start` == `__vx_cta_entry`; prologue order SATP, gp, sp, tp/TLS, ctors | V-PIN | `sw/kernel/src/vx_start.S` | 62-129 |
| 3.12 | sp = stack base - (mhartid << stack log2) | V-PIN | `sw/kernel/src/vx_start.S` | 97-101 |
| 3.13 | gp = `__global_pointer` | V-PIN | `sw/kernel/src/vx_start.S` | 90-96 |
| 3.14 | tp = `_end` + mhartid * `__tls_block_size`; `__init_tls` | V-PIN | `sw/kernel/src/vx_start.S` | 102-120 |
| 3.15 | satp built from the page-table base (Sv39/Sv32) | V-PIN | `sw/kernel/src/vx_start.S` | 68-89 |
| 3.16 | Dispatch window: `csrr s11, CTA_ENTRY`, `csrr a0, MSCRATCH`, `jalr`, wsync, tmc 0 | V-PIN | `sw/kernel/src/vx_start.S` | 130-145 |
| 3.17 | `.option norvc` around the jalr; window is 5 instructions / 20 bytes | V-PIN | `sw/kernel/src/vx_start.S` | 130-141 |
| 3.18 | Legacy (non-KMU) entry path: wspawn init_regs, TLS init, `main`, `exit` | V-PIN | `sw/kernel/src/vx_start.S` | 148-187 |
| 3.19 | `_Exit` writes the exit code, then wsync + tmc 0 | V-PIN | `sw/kernel/src/vx_start.S` | 189-198 |
| 3.20 | `__vx_kentry_<name>` alias emission; device launches by resolved address | L-VX | `llvm/lib/Target/RISCV/RISCVVortexKEntry.cpp` | 12-18, 53-85 |
| 3.21 | Kernel entries dispatched by the KMU/`__vx_cta_entry` trampoline; only `ra` saved | L-VX | `llvm/test/CodeGen/RISCV/vortex-kernel-csr.ll` | 1-6, 13-33 |
| 3.22 | `vortex.kernel` annotation recognised as the `__kernel` marker | L-VX | `RISCVVortexKEntry.cpp` | 65-68 |
| 3.23 | `.vxbin` container: min_vma, max_vma, payload, footer | V-PIN | `sw/kernel/scripts/vxbin.py` | 118-150 |
| 3.24 | Payload = `objcopy -O binary`, padded to `_edata` | V-PIN | `sw/kernel/scripts/vxbin.py` | 120-135 |
| 3.25 | `get_vma_size` from the ELF PT_LOAD segments | V-PIN | `sw/kernel/scripts/vxbin.py` | 24-51 |
| 3.26 | VXSYMTAB footer layout and magic | V-PIN | `sw/kernel/scripts/vxbin.py` | 93-116 |
| 3.27 | Kernel entries enumerated from `__vx_kentry_` symbols; `kernel_main` -> `main` | V-PIN | `sw/kernel/scripts/vxbin.py` | 77-91 |
| 3.28 | Footer-less `.vxbin` enters at `min_vma` | V-PIN | `sw/kernel/src/vx_start.S` | 45-59 |
| 3.29 | Multi-entry `.vx_entry` stub shape | V-PIN | `sw/kernel/src/vx_start.S` | 45-51 |
| 3.30 | Legacy `vx_spawn_threads` implementation | V-PIN | `sw/kernel/src/vx_spawn.c` | 170-342 |
| 3.31 | Legacy TLS variables `blockIdx`/`threadIdx`/`gridDim`/`blockDim` | V-PIN | `sw/kernel/src/vx_spawn.c` | 27-34 |
| 3.32 | Legacy threadIdx decomposition from the flat local task id | V-PIN | `sw/kernel/src/vx_spawn.c` | 128-136 |
| 3.33 | Legacy blockIdx decomposition from the flat task id | V-PIN | `sw/kernel/src/vx_spawn.c` | 79-84 |
| 3.34 | Spawn args passed through `VX_CSR_MSCRATCH` | V-PIN | `sw/kernel/src/vx_spawn.c` | 255, 316 |
| 3.35 | `vx_wspawn(1, 0)` is the join of the spawned warps | V-PIN | `sw/kernel/src/vx_spawn.c` | 338-339 |
| 3.36 | Spawned warp sets its own thread mask | V-PIN | `sw/kernel/src/vx_spawn.c` | 98-104, 153-166 |
| 3.37 | CUDA index CSRs (threadIdx/blockIdx/blockDim/gridDim) | V-MST | `sw/kernel/include/vx_spawn2.h` | 26-119 |
| 3.38 | CTA id / cluster / sub-group helpers in the KMU path | V-MST | `sw/kernel/include/vx_spawn2.h` | 121-145 |
| 3.39 | Flat local thread index = cta_rank * threads_per_warp + thread_id | V-MST | `sw/kernel/include/vx_spawn2.h` | 26 |
| 3.40 | Legacy `__local_mem(size)` and `__syncthreads()` | V-MST | `sw/kernel/include/vx_spawn.h` | 61-65 |
| 3.41 | KMU `__local_mem()` and `__syncthreads()` | V-MST | `sw/kernel/include/vx_spawn2.h` | 147-151 |
| 3.42 | `vx_spawn_threads` public prototype | V-MST | `sw/kernel/include/vx_spawn.h` | 67-72 |
| 3.43 | Barrier id packing `(id << 8) + local_group_id` | V-MST | `sw/kernel/include/vx_barrier.h` | 21-26 |
| 3.44 | Arrive returns the phase sampled before the arrival | V-MST | `sw/kernel/include/vx_barrier.h` | 28-32 |
| 3.45 | Wait blocks while the phase still equals the given phase | V-MST | `sw/kernel/include/vx_barrier.h` | 34-39 |
| 3.46 | Global barrier id has bit 31 set | V-MST | `sw/kernel/include/vx_barrier.h` | 62-66 |
| 3.47 | Group barrier id has no CTA id | V-MST | `sw/kernel/include/vx_barrier.h` | 100-111 |
| 3.48 | Barrier flips phase only when arrivals and pending transactions are complete | V-MST | `vx_intrinsics.h` | 585-591 |

---

## 4. `spec/memory_model.md` — address map and memory rules

| # | Fact | Source | Path | Lines |
|---:|---|---|---|---|
| 4.1 | `[memmap]` section is a hardware/software contract | V-MST / V-PIN | `VX_types.toml` | 17-19 |
| 4.2 | `VX_MEM_USER_BASE_ADDR` = 0x10000 (XLEN=64) | V-MST / V-PIN | `VX_types.toml` | 20 |
| 4.3 | `VX_MEM_STACK_LOG2_SIZE` = 14 (master) / 13 (pinned) | V-MST / V-PIN | `VX_types.toml` | 24 |
| 4.4 | `VX_MEM_STACK_BASE_ADDR` computed (master) / fixed 0x1FFFF0000 (pinned) | V-MST / V-PIN | `VX_types.toml` | 31 |
| 4.5 | `VX_MEM_LMEM_BASE_ADDR` = stack base | V-MST / V-PIN | `VX_types.toml` | 32 |
| 4.6 | `VX_MEM_IO_BASE_ADDR` = 0x40 | V-MST / V-PIN | `VX_types.toml` | 33 |
| 4.7 | `VX_MEM_PAGE_TABLE_BASE_ADDR` = 0xF0000000 | V-MST / V-PIN | `VX_types.toml` | 34 |
| 4.8 | Console layout, SLOTS=64, RING=512, SIZE=33536 | V-MST / V-PIN | `VX_types.toml` | 35-49 |
| 4.9 | `VX_MEM_IO_EXIT_CODE` = cout addr + size + 8 (= 0x8348) | V-MST / V-PIN | `VX_types.toml` | 50 |
| 4.10 | `VX_MEM_IO_END_ADDR` = user base | V-MST / V-PIN | `VX_types.toml` | 51 |
| 4.11 | OM aperture base/end (graphics, out of scope) | V-MST / V-PIN | `VX_types.toml` | 58-66 |
| 4.12 | Local memory base CSR 0xFC3 | V-MST / V-PIN | `VX_types.toml` | 578 / 544 |
| 4.13 | CTA local-memory address CSR 0xCDF | V-MST / V-PIN | `VX_types.toml` | 602 / 568 |
| 4.14 | Legacy `__local_mem(size)` = base + group_id * size | V-MST | `sw/kernel/include/vx_spawn.h` | 61-62 |
| 4.15 | KMU `__local_mem()` = CTA lmem address | V-MST | `sw/kernel/include/vx_spawn2.h` | 147-148 |
| 4.16 | Stack/PT regions are MMU-bypass | V-PIN | `sw/kernel/src/vx_start.S` | 72-73 |
| 4.17 | Cache flush is one DCR write plus one DCR read per core | V-MST | `sw/runtime/common/device.cpp` | 912-938 |
| 4.18 | `VX_DCR_BASE_CACHE_FLUSH` name | V-MST | `sw/runtime/common/device.cpp` | 912-938 |
| 4.19 | Default configuration: 1 core, 4 warps, 4 threads | V-PIN | `VX_config.toml` | 5, 51-52 |

---

## 5. Facts that could NOT be sourced from the allowed material

| ID | Missing fact | Where it probably lives | Consequence |
|---|---|---|---|
| OQ-ABI-1 | The CuPBoP host-side launch call (KMU vs `vx_spawn_threads`) | `cupbop` submodule @ `d289d365` (branch `vortex3.0`), not checked out | we implement both models |
| OQ-ABI-2 | Numeric DCR addresses | outside `sw/**` (hardware or simulator tree, excluded by the clean-room rule) | `spec/isa_contract.json` carries the DCR *names* only |
| OQ-ABI-3 | Byte layout of the kernel-argument blob | CuPBoP host runtime (same submodule as OQ-ABI-1) | no hardware impact (pointer pass-through) |
| OQ-ABI-4 | Whether RVC is enabled in the shipped image | the CuPBoP build scripts | our KMU re-enters at a latched PC, so we do not depend on the 20-byte window |
| OQ-ISA-6 | Which stack base/stride the shipped image uses | the image build (3.x: `13` / 0x1FFFF0000; master: `14` / computed) | software-side constant; hardware takes it from the image |
| OQ-MPM-1 | Which MPM counter map is authoritative | `VX_types.toml` itself defines two | we implement the core map and document the collision |
| OQ-MEM-2 | Whether the local-memory window is an aperture or DRAM | upstream loader / hardware design docs (not in the allowed set) | our RTL implements the aperture model |

---

## 6. Verification recipe

Every row above can be re-checked without touching the excluded trees:

```
# V-PIN (pinned upstream commit)
git -C third_party/vortex show 50cb1745:sw/kernel/include/vx_intrinsics.h | sed -n '113,169p'

# V-MST (upstream master checkout)
git -C third_party/vortex show HEAD:VX_types.toml | sed -n '570,606p'

# L-VX (public LLVM fork)
curl -L https://raw.githubusercontent.com/vortexgpgpu/llvm/ca6791f23d06f042741bfe3f437e894c818ea0b3/llvm/lib/Target/RISCV/RISCVInstrInfoVX.td

# CUP (CuPBoP_Vortex)
git -C third_party/Volt show HEAD:.gitmodules
```
