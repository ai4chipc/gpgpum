# ISA Specification — Independent CUDA-Compatible GPGPU

Status: draft v1.0 (Specification Agent)
Scope: the instruction set our **original** RTL must implement so that kernels produced by the
CuPBoP-Vortex toolchain execute correctly.

Clean-room note: this document was written from **public software sources only**
(Vortex `sw/**`, `VX_types.toml`, `VX_config.toml`, the public `vortexgpgpu/llvm` fork, the
public `CuPBoP_Vortex` tree). No Vortex RTL (`hw/**`) and no SimX (`sim/**`) was read.
Every fact carries a provenance tag; see `docs/analysis/cupbop_abi_sources.md` for the
full source/line table.

---

## 1. Base ISA

### 1.1 Implemented extensions

| Extension | Status | Rationale / provenance |
|---|---|---|
| RV64I | **Required** | Toolchain base: `-march=rv64imafd` (vortex `sw/kernel/Makefile:5`) |
| M (mul/div) | **Required** | same `-march` string |
| A (atomics) | **Required** | CUDA `atomicAdd`/`atomicCAS`; `A` in the `-march` string |
| F (f32) | **Required** | CUDA `float`; `F` in the `-march` string |
| D (f64) | **Required** | `D` in the `-march` string (lp64d) |
| Zicsr (CSR access) | **Required** | the whole CSR map below depends on it |
| Zifencei / `fence` | **Required** | `vx_fence()` lowers to `fence iorw, iorw` (vortex `sw/kernel/include/vx_intrinsics.h:372-374`) |
| C (RVC) | **Recommended** | Vortex kernel sources explicitly guard against compressed instructions inside the CTA dispatch window (`vx_start.S:136-141`) |
| A (AMOCAS) | **Required** | CUDA `atomicCAS` maps to `amoswap.w.d` / `lr/sc` |

### 1.2 Extensions we do NOT implement

`Zicond`, `Zacas`, `Zb*`, `Zbk*`, `V` (vector), `Zvbb`, `Zfh`, `Zicbo`, `Zimop`,
`S` (supervisor), `H` (hypervisor), `PML`, `Svinval`, `Zicfilp`, `Zicntr`.

The pinned toolchain is built with `-march=rv64imafd` (vortex `sw/kernel/Makefile:5`), so
none of the above can appear in a CuPBoP-Vortex-produced kernel today.

**Required behaviour for unsupported features** (no silent degradation):

* *Compile time* — the compiler adapter must reject any ISA feature outside the set above
  with a hard error naming the feature and the source construct. The build must **not**
  silently widen `-march`: the LLVM fork is driven with
  `-Xclang -target-feature -Xclang +xvortex` on top of `-march=rv64imafd`
  (`sw/kernel/Makefile:16`), and our adapter must reproduce exactly that pair.
* *Run time* — if a kernel nonetheless contains an unimplemented instruction, the hart must
  raise a **fatal illegal-instruction trap** (mcause = 2), never execute it as a NOP and
  never let the warp continue.
* Any attempt to enable a not-implemented extension in the configuration generator
  (`scripts/gen_config.py`) must fail the build, not silently widen the profile.

---

## 2. Custom instruction encodings

### 2.1 Opcodes

| Name | Encoding | Source |
|---|---|---|
| `CUSTOM0` | `0b0001011` = **0x0B** | `RISCVInstrInfoVX.td:3`; `vx_intrinsics.h:34` |
| `CUSTOM1` | `0b0101011` = **0x2B** | `RISCVInstrInfoVX.td:4`; `vx_intrinsics.h:35` |
| `CUSTOM2` | `0b1011011` = **0x5B** | `RISCVInstrInfoVX.td:5`; `vx_intrinsics.h:36` |
| `CUSTOM3` | `0b1111011` = **0x7B** | `RISCVInstrInfoVX.td:6`; `vx_intrinsics.h:37` |

### 2.2 Field-layout rules (critical)

GNU `as` `.insn` directive semantics (sourceware, RISC-V Formats):

* `.insn r opcode7, funct3, funct7, rd, rs1, rs2`
  -> `funct7` is **bits [31:25]**, `rs2` [24:20], `rs1` [19:15], `funct3` [14:12],
  `rd` [11:7], `opcode7` [6:0].
* `.insn r4 opcode7, funct3, funct2, rd, rs1, rs2, rs3`
  -> `rs3` [31:27], `funct2` [26:25], `rs2` [24:20], `rs1` [19:15], `funct3` [14:12],
  `rd` [11:7], `opcode7` [6:0].

This was independently confirmed against the LLVM side: `RVInstR<funct7, funct3, opcode, ...>`
(`llvm/lib/Target/RISCV/RISCVInstrInfoVX.td:9-45`) produces byte-identical encodings to the
inline-asm intrinsics in `vx_intrinsics.h`.

> **Trap for implementers:** in `vx_intrinsics.h` the third `.insn` operand is **funct7**
> (not funct5). `vx_vote_*`/`vx_shfl_*` use `funct7 = 1`; `vx_packl*_f` use `funct7 = 4`.

### 2.3 R-type instructions (opcode CUSTOM0 = 0x0B)

| Instruction | funct3 | funct7 | rd | rs1 | rs2 | Required? |
|---|---:|---:|---|---|---|---|
| `vx_tmc` (set thread mask) | 0 | 0 | x0 | GPR holding the 32-bit thread mask | x0 | **required** |
| `vx_tmc_zero` (`vx_tmc(0)`) | 0 | 0 | x0 | x0 | x0 | **required** |
| `vx_pred` | 5 | 0 | x0 | `condition` | `thread_mask` | **required** |
| `vx_pred_n` | 5 | 0 | **x1** | `condition` | `thread_mask` | **required** |
| `vx_wspawn` | 1 | 0 | x0 | `num_warps` | `func_ptr` | **required** (legacy launch path) |
| `vx_split` | 2 | 0 | `ret` | `predicate` | x0 | **required** |
| `vx_split_n` | 2 | 0 | `ret` | `predicate` | **x1** | **required** |
| `vx_join` | 3 | 0 | x0 | `stack_ptr` | x0 | **required** |
| `vx_barrier` (mnemonic `vx_bar`) | 4 | 0 | x0 | `barrier_id` | `num_warps` | **required** |
| `vx_barrier_arrive` | 6 | 0 | `phase` | `barrier_id` | `num_warps` | **required** (`__syncthreads()`) |
| `vx_barrier_wait` | 6 | 0 | x0 | `barrier_id` | `phase` | **required** |
| `vx_barrier_expect_tx` | 6 | 0 | `discard` (not x0) | `barrier_id` | `count \| 0x80000000` | optional (async DMA) |
| `vx_wsync` | 7 | 0 | x0 | x0 | x0 | **required** |
| `vx_vote_all` | 0 | 1 | `ret` | `predicate` | x0 | **required** (`__ballot_sync`, `__syncthreads_or`) |
| `vx_vote_any` | 1 | 1 | `ret` | `predicate` | x0 | **required** |
| `vx_vote_uni` | 2 | 1 | `ret` | `predicate` | x0 | **required** (`__activemask`) |
| `vx_vote_ballot` | 3 | 1 | `ret` | `predicate` | x0 | **required** (`__ballot_sync`) |
| `vx_shfl_up` | 4 | 1 | `ret` | `value` | `bc` | **required** (`__shfl_up_sync`) |
| `vx_shfl_down` | 5 | 1 | `ret` | `value` | `bc` | **required** (`__shfl_down_sync`) |
| `vx_shfl_bfly` | 6 | 1 | `ret` | `value` | `bc` | optional (quad / butterfly) |
| `vx_shfl_idx` | 7 | 1 | `ret` | `value` | `bc` | **required** (`__shfl_sync` indexed) |
| `vx_packlb_f` | 1 | 4 | `fd` | `base` | `stride` | optional (gather loads) |
| `vx_packlh_f` | 2 | 4 | `fd` | `base` | `stride` | optional (gather loads) |
| `vx_rast` | 0 | 1 | `rd` | x0 | x0 | optional (graphics only) |

Sources: `vx_intrinsics.h:113-169` (tmc/pred/wspawn/split/join/barrier), `:244-245` (wsync),
`:382-407` (vote), `:410-449` (shfl), `:568-603` (barrier arrive/wait/expect_tx),
`:616-637` (packl); `RISCVInstrInfoVX.td:9-45` for the LLVM-side mirror of
tmc/wspawn/split/join/bar/pred.

**Disambiguation rules the decoder must implement:**

* `vx_pred` vs `vx_pred_n`: identical `funct3=5`, `funct7=0`; distinguished by **rd**:
  `rd = x0` -> `vx_pred`, `rd = x1` -> `vx_pred_n` (`vx_intrinsics.h:132-139`;
  `RISCVInstrInfoVX.td:35-42` sets `rd=0`/`rd=1`).
* `vx_split` vs `vx_split_n`: identical `funct3=2`, `funct7=0`; distinguished by **rs2**:
  `rs2 = x0` -> `vx_split`, `rs2 = x1` -> `vx_split_n` (`vx_intrinsics.h:148-159`;
  `RISCVInstrInfoVX.td:19-26` sets `rs2=0`/`rs2=1`).
* `vx_barrier_arrive` vs `vx_barrier_wait` vs `vx_barrier_expect_tx`: all `funct3=6`,
  `funct7=0`; distinguished by **rd** (`rd != x0` -> arrive/expect_tx) and by **rs2[31]**:
  `rs2[31]=1` -> expect-tx, else arrive (`rd != x0`) or wait (`rd = x0`). For wait, `rs2`
  carries the *phase*; for arrive, `rs2` carries *num_warps* — the decoder must resolve the
  role from `rd` alone. Source: `vx_intrinsics.h:568-603` (the `rs2[31]` flag is documented
  at `:585-591`). Note that `rs2[31]` is a bit of the **register value**, not of the
  encoding, so it cannot be resolved at decode time; this revision checks it when the
  arrival record is applied and raises an unsupported-instruction error for expect-tx
  rather than executing it as a plain arrival.
* `vx_vote_all` and the graphics `vx_rast` share the encoding `funct7=1`, `funct3=0`.
  Upstream keeps them apart by never using both in one build. This revision implements
  `vx_vote_all`; `vx_rast` is graphics-only and out of scope, and the toolchain pins its
  `rd` to `x0`, so decoding it as `vx_vote_all` writes nothing. The collision is recorded
  here as a known deviation rather than silently ignored.
* `vx_tmc`: **`rs1` is a register index, not a mask.** The instruction reads the
  *value* of `rs1` and installs its low 32 bits as the active-thread mask
  (`RISCVInstrInfoVX.td:9-12` declares `(ins GPR:$rs1)`, and `llvm-mc` encodes
  `vx_tmc x5` with `rs1 = 5`). `vx_tmc x0` therefore installs the value of `x0`,
  which is 0, and disables every thread. An implementation that treats the
  `rs1` *field* as the mask would enable lanes 0..4 for `vx_tmc x5` and silently
  run the wrong threads.

### 2.4 R4-type instructions (opcode CUSTOM1 = 0x2B)

| Instruction | funct3 | funct2 | rd | rs1 | rs2 | rs3 | Required? |
|---|---:|---:|---|---|---|---|---|
| `vx_wgather` | 0 | `src_lane` (0..3) | `rd` | `v1` | `v2` | `v3` | not decoded in this revision (see below) |
| `vx_tex` | 0 | 0 | `rd` | `rs1` | `rs2` | `rs3` | optional (graphics) |
| `vx_rop` | 1 | 0 | x0 | `rs1` | `rs2` | `rs3` | optional (graphics) |

Source: `vx_intrinsics.h:519-541` (`.insn r4 %1, 0, %2, %0, %3, %4, %5`) and
`RISCVInstrInfoVX.td:47-51`.

**This revision does not decode CUSTOM1 at all.** `vx_wgather` with `src_lane = 0`
and the graphics `vx_tex` are the *same* encoding (`funct3 = 0`, `funct2 = 0`), and
the toolchain we build against emits `vx_tex`. Executing `vx_tex` as a 4x4
transpose would silently write a wrong value into `rd` with no trap, so the
whole opcode raises an unsupported-instruction error instead. `vx_wgather` is a
quad/RTU instruction and is not needed by the CUDA benchmark set (section 2.6).
See `docs/analysis/vx_decode_conformance.md`.

**`vx_wgather` contract** (`vx_intrinsics.h:503-541`): `S = src_lane` is a compile-time
constant 0..3. The source lane S keeps its own `rd`; lane S+1 receives `v1[S]`, S+2
receives `v2[S]`, S+3 receives `v3[S]`. **All non-source lanes of `rd` are written, active
or not**, so `rd` must be a dedicated warp-gather register — **x31** (or **x30** for a
second packed operand) — which the compiler reserves in any function that uses the macro.
Consumers must read that register directly.

### 2.5 Shuffle `bc` operand layout

`bc = (mask << 12) | (cval << 6) | bval` — `vx_intrinsics.h:410-421, 436-448`.

| Field | Bits | Meaning |
|---|---|---|
| `bval` | [5:0] | lane offset / butterfly bit-mask / explicit index |
| `cval` | [11:6] | segment size (number of lanes in the sub-group) |
| `mask` | [17:12] | sub-group mask; hardware truncates to the lane-index width |

Defined widths: `VX_QUAD_CVAL = 3`, `VX_QUAD_MASK = 0x3c` (`vx_intrinsics.h:432-433`).
A shuffle whose **source lane is inactive** returns the *reader's own* value (never a fault)
— `vx_intrinsics.h:430-431`.

### 2.6 What the compiler emits vs. what is inline-asm only

The pinned LLVM fork (`vortexgpgpu/llvm` @ `ca6791f2`) defines **machine instructions** only
for `VX_TMC`, `VX_WSPAWN`, `VX_SPLIT`, `VX_SPLIT_N`, `VX_JOIN`, `VX_BAR`, `VX_PRED`,
`VX_PRED_N` (plus graphics `VX_RAST`/`VX_TEX`/`VX_ROP`) — `RISCVInstrInfoVX.td:9-51`.
The vote/shuffle/pack instructions exist **only as C inline-asm intrinsics** in
`vx_intrinsics.h`; they are reachable from CuPBoP-generated code only when the CUDA source
calls the corresponding Vortex intrinsic. The CUDA benchmark set needs vote/ballot/shfl
(Level-2: warp shuffle, ballot, activemask) but not the pack/quad/graphics instructions.

---

## 3. CSR map

All CSRs below are 64-bit readable; writes to read-only CSRs are ignored.

### 3.1 Identity / topology

| CSR | Number | Semantics | Source |
|---|---:|---|---|
| `VX_CSR_THREAD_ID` | 0xCC0 | logical thread id within the warp (0..31) | VX_types.toml:570 |
| `VX_CSR_WARP_ID` | 0xCC1 | warp id within the core | VX_types.toml:571 |
| `VX_CSR_CORE_ID` | 0xCC2 | core id | VX_types.toml:572 |
| `VX_CSR_ACTIVE_WARPS` | 0xCC3 | bitmask of active warps in the core | VX_types.toml:573 |
| `VX_CSR_ACTIVE_THREADS` | 0xCC4 | bitmask of active threads in the warp | VX_types.toml:574 |
| `VX_CSR_NUM_THREADS` | 0xFC0 | logical threads per warp (32) | VX_types.toml:575 |
| `VX_CSR_NUM_WARPS` | 0xFC1 | warps per core | VX_types.toml:576 |
| `VX_CSR_NUM_CORES` | 0xFC2 | cores in the device | VX_types.toml:577 |
| `VX_CSR_LOCAL_MEM_BASE` | 0xFC3 | base of the local (shared) memory window | VX_types.toml:578 |
| `VX_CSR_NUM_BARRIERS` | 0xFC4 | number of hardware barrier units | VX_types.toml:579 |
| `VX_CSR_MHARTID` | 0xF14 | hart id (global thread id) | VX_types.toml:543 |

The LLVM fork names 0xFC3 `ng` and 0xCC3 `gid` (`RISCVInstrInfoVX.td:53-60`); the *numbers*
agree with `VX_types.toml`. The LLVM names are historical and must not be used as the
canonical names in our RTL.

### 3.2 CTA / launch CSRs (KMU model)

| CSR | Number | Semantics | Source |
|---|---:|---|---|
| `VX_CSR_CTA_ID` | 0xCD0 | local CTA index (group id) | VX_types.toml:582 |
| `VX_CSR_CTA_RANK` | 0xCD1 | warp index within the CTA | VX_types.toml:583 |
| `VX_CSR_CTA_SIZE` | 0xCD2 | warp count in the CTA | VX_types.toml:584 |
| `VX_CSR_CTA_THREAD_ID_X/Y/Z` | 0xCD3/0xCD4/0xCD5 | threadIdx.x/y/z | VX_types.toml:586-588 |
| `VX_CSR_CTA_BLOCK_ID_X/Y/Z` | 0xCD6/0xCD7/0xCD8 | blockIdx.x/y/z | VX_types.toml:590-592 |
| `VX_CSR_CTA_BLOCK_DIM_X/Y/Z` | 0xCD9/0xCDA/0xCDB | blockDim.x/y/z | VX_types.toml:594-596 |
| `VX_CSR_CTA_GRID_DIM_X/Y/Z` | 0xCDC/0xCDD/0xCDE | gridDim.x/y/z | VX_types.toml:598-600 |
| `VX_CSR_CTA_LMEM_ADDR` | 0xCDF | base address of this CTA's local memory | VX_types.toml:602 |
| `VX_CSR_CTA_CLUSTER_SIZE` | 0xCE0 | CTAs in this CTA's cluster | VX_types.toml:604 |
| `VX_CSR_CTA_ENTRY` | 0xCE1 | kernel entry PC, supplied per-CTA by the KMU | VX_types.toml:606 |
| `VX_CSR_MSCRATCH` | 0x340 | kernel-arguments pointer (a0) / spawn-args block | VX_types.toml:558 |

### 3.3 Trap / FP / counter CSRs

| CSR | Number | Semantics | Source |
|---|---:|---|---|
| `mstatus` | 0x300 | standard | VX_types.toml:548 |
| `misa` | 0x301 | standard | VX_types.toml:553 |
| `medeleg`/`mideleg` | 0x302/0x303 | standard | VX_types.toml:554-555 |
| `mie` | 0x304 | standard | VX_types.toml:556 |
| `mtvec` | 0x305 | standard | VX_types.toml:557 |
| `mscratch` | 0x340 | see above | VX_types.toml:558 |
| `mepc`/`mcause`/`mtval` | 0x341/0x342/0x343 | standard | VX_types.toml:559-561 |
| `mnstatus` | 0x744 | standard | VX_types.toml:562 |
| `satp` | 0x180 | Sv39/Sv32 page-table root | VX_types.toml:544 |
| `pmpcfg0`/`pmpaddr0` | 0x3A0/0x3B0 | standard | VX_types.toml:545-546 |
| `fflags`/`frm`/`fcsr` | 0x001/0x002/0x003 | standard | VX_types.toml:565-567 |
| `mvendorid`/`marchid`/`mimpid` | 0xF11/0xF12/0xF13 | device identity (Vortex writes 0) | VX_types.toml:540-542 and :10-13 |
| `mcycle` | 0xB00 | 64-bit cycle counter | VX_types.toml:634 |
| `mcycle` (high) | 0xB80 | high word, 32-bit builds only | VX_types.toml:635 |
| `minstret` | 0xB02 / 0xB82 | retired instruction count | VX_types.toml:638-639 |

### 3.4 MPM performance counters (read-only)

MPM = performance monitoring unit. Layout: counter *i* at `0xB00 + i`, its 32-bit high word
at `0xB80 + i` (`VX_CSR_MPM_BASE = 0xB00`, `VX_CSR_MPM_BASE_H = 0xB80`, VX_types.toml:5-6).

| Offset | Name | Meaning |
|---:|---|---|
| 0xB01 | `MPM_RESERVED` | reserved |
| 0xB02 | `MINSTRET` | instructions retired |
| 0xB03 | `MPM_SCHED_IDLE` | cycles with an idle scheduler |
| 0xB04 | `MPM_ACTIVE_WARPS` | sum of active warps per cycle |
| 0xB05 | `MPM_STALLED_WARPS` | warps stalled at a barrier |
| 0xB06 | `MPM_ISSUED_WARPS` | sum of issued warps per cycle |
| 0xB07 | `MPM_ISSUED_THREADS` | sum of issued threads per cycle |
| 0xB08 | `MPM_STALL_FETCH` | fetch-stage stalls |
| 0xB09 | `MPM_STALL_IBUF` | instruction-buffer-full stalls |
| 0xB0A | `MPM_STALL_SCRB` | scoreboard (RAW dependency) stalls |
| 0xB0B | `MPM_STALL_OPDS` | operand-collector stalls (bank conflicts) |
| 0xB0C | `MPM_STALL_ALU` | ALU pipeline-full stalls |
| 0xB0D | `MPM_STALL_FPU` | FPU pipeline-full stalls |
| 0xB0E | `MPM_STALL_LSU` | LSU pipeline-full stalls |
| 0xB0F | `MPM_STALL_SFU` | SFU pipeline-full stalls |
| 0xB10 | `MPM_STALL_TCU` | TCU pipeline-full stalls |
| 0xB11 | `MPM_BRANCHES` | conditional branches executed |
| 0xB12 | `MPM_DIVERGENCE` | divergent branches (split events) |
| 0xB13 | `MPM_INSTR_ALU` | ALU instructions |
| 0xB14 | `MPM_INSTR_FPU` | FPU instructions |
| 0xB15 | `MPM_INSTR_LSU` | LSU instructions |
| 0xB16 | `MPM_INSTR_SFU` | SFU instructions |
| 0xB17 | `MPM_INSTR_TCU` | TCU instructions |
| 0xB1A | `MPM_IFETCHES` | instruction fetch requests |
| 0xB1B | `MPM_IFETCH_LT` | instruction fetch latency (sum) |
| 0xB1C | `MPM_LOADS` | LSU load requests |
| 0xB1D | `MPM_LOAD_LT` | LSU load latency (sum) |
| 0xB1E | `MPM_STORES` | LSU store requests |

Each counter has a 32-bit high word at `0xB80 + offset` (e.g. `0xB03` / `0xB83`).

**Open question OQ-MPM-1:** `VX_types.toml:714-756` defines a *second, conflicting* MPM map
(`MPM_ICACHE_READS = 0xB03`, `MPM_DCACHE_READS = 0xB03`, `MPM_L2CACHE_READS = 0xB03`, ...)
— different counters share the same CSR numbers. We implement the first (core) map and
document the collision; a debug build must report which map it exposes.

---

## 4. Divergence, predicates and reconvergence

### 4.1 Terms

* **Warp** = 32 logical threads (`VX_CSR_NUM_THREADS`). A warp is the unit of `vx_tmc`,
  `vx_split`, `vx_join`, `vx_barrier`, votes and shuffles.
* **Thread mask** = 32-bit mask of *active* (enabled) logical threads in the warp.
  `VX_CSR_ACTIVE_THREADS` (0xCC4) exposes it.
* **Predicate** = a per-thread boolean in a GPR. `vx_pred`/`vx_pred_n` install a predicate in
  the warp's predicate state; `vx_split`/`vx_split_n` branch on it.

### 4.2 `vx_tmc mask`

* Sets the warp's active thread mask to `mask` (in `rs1`).
* `mask = 0` -> the warp has no active thread; it must **not** execute the next instruction
  until a later `vx_tmc` re-enables one.
* `mask = all ones` -> all 32 logical threads active.
* The mask is **logical-thread** based (bit *i* = logical thread *i*), independent of how many
  physical lanes exist.
* Writing the mask does not flush the pipeline; the new mask applies from the next
  instruction. Hardware must keep `VX_CSR_ACTIVE_THREADS` in sync with the mask in force.
* The instruction is warp-uniform.

### 4.3 `vx_split pred` / `vx_split_n pred`

* **Semantics:** the warp is split into two execution paths, selected by the
  **per-thread predicate in `rs1`** (the `predicate` argument of the intrinsic) and
  restricted to the threads that are active at the split:
  * `vx_split`: path **A** = active threads whose `rs1` is non-zero; path **B** = the
    remaining active threads.
  * `vx_split_n`: the roles are swapped — path **A** = active threads whose `rs1` is
    zero; path **B** = the remaining active threads.
* `rd` receives the **branch/split identifier** (stack token) that the matching `vx_join`
  consumes. This is the stack-pointer return value.
* **Stack behaviour:** the hardware keeps a per-warp **divergence stack** of pending split
  tokens. `vx_split` pushes a new token; `vx_join stack_ptr` terminates the split identified
  by `stack_ptr` and **reconverges** the paths that belong to it.
  * The software keeps the token in a GPR and passes it to `vx_join`.
  * Splits may nest; the stack is LIFO and `vx_join` may only join a token currently on the
    stack. A `vx_join` with a token that is not on the stack is a **fatal usage error**
    (illegal instruction / trap), not a no-op.
* **Empty-mask rules (normative):**
  * Predicate uniformly true -> no split occurs; the token is still returned (the software
    control flow depends on it) and the false path carries an **empty mask**.
  * Predicate uniformly false -> the true path carries an empty mask.
  * An empty path must not consume issue slots or produce side effects: it is *parked* until
    the matching `vx_join`. It must not retire, must not count as a retired instruction, and
    must not satisfy the warp-finished condition.
  * **Parking is applied at the split itself.** A parked path is never entered, so no thread of
    it can reach its own `vx_join`; hardware therefore performs the work that join would have
    done at the moment of the split: the divergence entry is recorded as "path A finished", the
    token is still returned to every thread that was active at the split, and the warp continues
    on path **B** = `M & ~A` at the fall-through PC (`split_pc + 4`, the same PC the join would
    have resumed at). No path-A instruction is issued, so it cannot retire, cannot count towards
    `minstret`, cannot write a register or memory, and cannot push or pop the divergence stack.
    The surviving path B still executes its own `vx_join`, which pops this entry and restores
    `M`.
  * This makes the two paths symmetric: an empty path **B** is already handled by `vx_join`
    (phase 0 with an empty `B` reconverges to `M` and pops), an empty path **A** is handled by
    `vx_split`. In both cases the warp's mask is never left at zero by a split or a join, so an
    active warp always has at least one active thread.
  * If the whole warp is masked off (mask == 0) before a split, the warp is parked; the split
    token is still produced so `vx_join` can pair with it. This state is not reachable in the
    current design (`vx_tmc 0` retires the warp, and neither a split nor a join can leave an
    active warp with an empty mask), and no instruction of a parked warp may have an
    architectural effect.

### 4.4 `vx_pred cond, mask` / `vx_pred_n cond, mask`

* Installs a predicate value into the warp's predicate state:
  * `vx_pred`: predicate = `cond ? mask : 0` (predicate true for the threads in `mask` when
    `cond` is true).
  * `vx_pred_n`: the inverse — predicate = `cond ? 0 : mask`.
* `cond` is read from **rs1** (a per-thread, non-uniform value) and `mask` from **rs2** (a
  warp-uniform mask).
* The predicate state is **not** consumed by `vx_split`/`vx_split_n`: those instructions
  select their paths from their own `rs1` operand. `vx_pred`/`vx_pred_n` never change the
  active-thread mask.
* The pinned compiler emits `vx_pred`/`vx_pred_n` and `vx_split`/`vx_split_n` independently,
  never as a pair (`results/toolchain/vecadd.disasm.txt`, `memcpy` at `0x1800025b0`-`0x180002a7c`),
  so an implementation that let the predicate state narrow a split would silently drop threads.

### 4.5 `vx_join stack_ptr`

* Terminates the divergence region identified by `stack_ptr` and **reconverges**: the union
  of the participating path masks becomes the warp's active mask again and execution
  continues at the instruction after the `vx_join`.
* If only one of the two paths is non-empty, the other is discarded and the surviving path
  continues.
* `vx_join` does not change architectural register state; every thread in the rejoined warp
  keeps its own register values.

### 4.6 `vx_wsync`

* Waits until every instruction previously issued by this warp has **completed and written
  back** its results (drain the warp pipeline).
* Warp-synchronising: the warp may not retire past it until the drain completes.
* Used by the runtime at the end of a CTA (`vx_start.S:143-145`) to retire a warp safely.
* After `vx_wsync`, a following `vx_tmc 0` retires the warp.

### 4.7 Warp -> physical lane mapping (our normative design decision)

* The **logical warp width is fixed at 32** (CUDA semantics); `VX_CSR_NUM_THREADS` = 32.
* The **physical execution width** `PHYSICAL_EXECUTION_LANES` in {4, 8, 16} is a hardware
  configuration parameter (project spec section 8).
* An instruction is executed in `ceil(32 / lanes)` **sub-steps**. Sub-step *k* executes
  logical threads `k*lanes .. k*lanes+lanes-1`; logical thread *t* runs on physical lane
  `t mod lanes` in sub-step `floor(t / lanes)`.
* All lanes of a sub-step execute the **same instruction and the same PC**. The warp
  scheduler must not interleave two different PCs inside one sub-step.
* **Masked (inactive) threads must not write architectural state.** Two sub-steps that map
  onto the same physical lane are serialized (lane reuse); the later sub-step writes only
  for the threads active in it.
* Divergence is handled at **warp granularity** (split/join), not by lane masking, except
  for the active-thread mask produced by `vx_tmc`, which applies at sub-step granularity: a
  sub-step whose threads are all inactive is skipped entirely.
* The warp scheduler must preserve program order per warp; a warp issues at most one
  instruction per cycle and its sub-steps are contiguous.

### 4.8 Warp spawn / join (legacy launch path)

* `vx_wspawn num_warps, func_ptr`: `num_warps` counts the **spawning warp itself**, so
  warps `warp+1 .. warp+num_warps-1` are activated at `func_ptr` with all threads active;
  the spawning warp continues at `pc+4` without waiting.
  * `num_warps <= 1` with a **non-zero** `func_ptr` activates nothing and does not wait.
  * `vx_wspawn(1, 0)` is a **join**: wait for all previously spawned warps to complete
    (`vx_spawn.c:338-339`).
  * **Evidence for the count convention** (`vx_spawn.c:200-334`): the software computes
    `active_warps = total_warps_per_core`, issues `vx_wspawn(active_warps, stub)` and then
    runs the same worker on warp 0 itself. If `num_warps` were the number of *additional*
    warps, `active_warps + 1` warps would cover `total_warps_per_core` work items and the
    extra warp would run task ids past the end of the grid; `active_warps` is also clamped
    to at most `warps_per_core`, which only bounds the *total* correctly under this
    convention. The comment "execute callback on other warps" in `vx_spawn.c` is loose.
    This corrects the earlier wording of this clause.
* The Vortex software sets the mask itself before entering its stub
  (`vx_spawn.c:99-103`: `vx_tmc(-1); process_threads(); vx_tmc_zero();`), so the hardware
  must define a deterministic initial state for a newly spawned warp.
  **Our decision:** a newly spawned warp starts with **all threads active**
  (mask = 0xFFFFFFFF) and its own private register file.

---

## 5. Memory instructions and fences

Standard RV64 load/store plus the A extension's atomics are required. The Vortex software
uses `fence iorw, iorw` (`vx_fence()`, `vx_intrinsics.h:372-374`) as its device-scope fence;
our hardware must implement `fence` with at least `iorw, iorw` ordering and must not treat it
as a no-op.

`vx_packlb_f` / `vx_packlh_f` (optional):

* `vx_packlb_f(base, stride)` -> `fd = bitcast<float>((MEM8[base+0*stride] << 0) |
  (MEM8[base+1*stride] << 8) | (MEM8[base+2*stride] << 16) | (MEM8[base+3*stride] << 24))`
* `vx_packlh_f(base, stride)` -> same with two 16-bit elements at offsets 0 and 16.

---

## 6. Required -march / -mabi

**Recommendation (must be used verbatim by the compiler adapter and the runtime library):**

```
-march=rv64imafd -mabi=lp64d
```

plus, for the LLVM fork, the target feature that enables the Vortex extension:

```
-Xclang -target-feature -Xclang +xvortex
```

Provenance: `vortex/sw/kernel/Makefile:5` (`-march=rv64imafd -mabi=lp64d`) and
`vortex/sw/kernel/Makefile:16` (`-Xclang -target-feature -Xclang +xvortex`). The feature is
named `FeatureVendorXVortex` / `HasVendorXVortex` in
`llvm/lib/Target/RISCV/RISCVFeatures.td:1181-1187`.

Note that `+xvortex` is a *target feature*, **not** an `-march` extension string; the
assembler-level mnemonic is `'XVortex' (Vortex ISA Extension)`. RVC (`c`) is *not* in the
recommended string; see OQ-ISA-2.

---

## 7. Open questions

| ID | Question | Why it matters | How to resolve |
|---|---|---|---|
| OQ-ISA-1 | Do the CuPBoP-Vortex CUDA kernels use `vx_split`/`vx_join` (compiler-lowered divergence) or only `vx_tmc`/`vx_pred`? | Determines whether the divergence stack must be in hardware | The pinned LLVM fork defines `int_riscv_vx_split`/`vx_join` intrinsics and lowers them to `VX_SPLIT`/`VX_SPLIT_N`/`VX_JOIN` (`RISCVInstrInfoVX.td:57-70`), and `VortexBranchDivergence.cpp` implements the divergence pipeline — **so the hardware divergence stack is required** |
| OQ-ISA-2 | Is RVC enabled in the shipped kernel image? | The CTA dispatch window is documented as exactly 5 instructions / 20 bytes (`vx_start.S:130-133`) | Check the flags of the image the CuPBoP pipeline actually produces; our hardware must not *depend* on a fixed window size (see `spec/abi.md` section 3) |
| OQ-ISA-3 | Numeric values of the KMU DCR registers | required for `spec/isa_contract.json` | symbolic names are known (`spec/abi.md` section 9); the numeric map is not present in any allowed source |
| OQ-ISA-4 | Which MPM map is authoritative (the two conflicting ones in `VX_types.toml`) | affects counter CSR numbers | decide in-house and document the choice |
| OQ-ISA-5 | Does the CuPBoP path need `vx_rast`/`vx_tex`/`vx_rop` (graphics)? | graphics is out of scope | no — not required for the CUDA benchmark set |

| OQ-ISA-6 | Stack-window stride: the pinned 3.x tree uses `VX_MEM_STACK_LOG2_SIZE = 13` and a fixed stack base `0x1FFFF0000`; vortex master uses `LOG2_SIZE = 14` and a computed base; the project brief says `hartid << 14` | the stack pointer is computed by *software*, so this is a toolchain parameter, not a hardware one — but the hardware must reserve the right window | keep the stride a build-time parameter of the software image; see `spec/memory_model.md` section 2 |
