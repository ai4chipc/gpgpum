# Kernel ABI and Launch Protocol

Status: draft v1.0 (Specification Agent)

Clean-room note: derived from public software sources only (Vortex `sw/**`, the public
`vortexgpgpu/llvm` fork, `VX_types.toml`, `VX_config.toml`, the public `CuPBoP_Vortex` tree).
No Vortex RTL (`hw/**`) and no SimX (`sim/**`) was read.

---

## 1. Launch models: what actually happens

### 1.1 The two models that exist in the pinned tree

The CuPBoP_Vortex master tree pins these upstream commits (CuPBoP_Vortex `git ls-tree HEAD`):

| Submodule | Pinned commit | Branch |
|---|---|---|
| `vortex` | `50cb174546ec69a3869b42b8871e932e4440511f` | master |
| `llvm` | `ca6791f23d06f042741bfe3f437e894c818ea0b3` | vortex_3.x |
| `pocl` | `5e06f2f44c94b86aac94690af0631317954321cc` | vortex_3.x |
| `cupbop` | `d289d365f3863dcf87ed196514ab75911a24c7c6` | vortex3.0 |

(The `vortex`, `llvm`, `pocl` and `cupbop` submodule working trees were **not** checked out in
this workspace, so only the upstream `vortex` tree and the pinned `llvm` commit could be
read directly — see OQ-ABI-1.)

**Model A — KMU / DCR-driven launch (the current one).** The host runtime programs a set of
KMU device-control registers and then triggers a launch command:

* `sw/runtime/common/legacy_runtime.cpp:151-153` — *Kernel launch (vx_start ->
  vx_enqueue_launch on default queue, async)*;
* `sw/runtime/common/legacy_runtime.cpp:181-192` — *vx_start programs the full KMU
  descriptor and enqueues an async launch*; DCR writes are fire-and-forget on a strict FIFO;
* `sw/runtime/common/legacy_runtime.cpp:222-223` — *All KMU DCRs already programmed above;
  enqueue_launch just triggers CMD_LAUNCH*.

**Model B — software spawn (legacy).** `vx_spawn_threads()` distributes the grid over the
warps of the device with the `vx_wspawn` instruction, and computes `blockIdx`/`threadIdx`
in software (`sw/kernel/src/vx_spawn.c:170-342`).

### 1.2 Which one a CuPBoP-Vortex kernel expects: **Model A**

Decisive evidence from the pinned LLVM fork (the compiler that CuPBoP uses):

* `llvm/lib/Target/RISCV/RISCVVortexKEntry.cpp:12-18` — the backend emits, for every
  function carrying the `vortex.kernel` annotation, an external alias `__vx_kentry_<name>`;
  *The Vortex packaging tool enumerates these symbols to build the kernel table, and the
  device launches each kernel by the resolved address.*
* `llvm/lib/Target/RISCV/RISCVVortexKEntry.cpp:71-77` — the alias is emitted with external
  linkage; the kernel body is kept alive by the `retain` attribute.
* `llvm/test/CodeGen/RISCV/vortex-kernel-csr.ll:1-6` — *Vortex kernel entries do not preserve
  callee-saved registers: they are dispatched once by the KMU/__vx_cta_entry trampoline*.
* `sw/kernel/src/vx_start.S:32-60` — the `KMU_ENABLE` branch documents the KMU entry model:
  *The KMU launches every (block, thread) coordinate of a kernel at that kernel's entry PC.*

**Conclusion:** a CUDA kernel compiled by the CuPBoP-Vortex pipeline is a *KMU kernel*. The
device (our RTL) is responsible for the per-CTA dispatch; the kernel is entered at its own
address; the kernel-argument pointer is delivered in `a0`.

**Model B must still be implemented**, because the same software tree still contains it and
the non-CUDA (OpenCL / legacy) path and the regression programs use it. Supporting both is
also the only safe option until OQ-ABI-1 is closed.

### 1.3 What the hardware must implement for Model A

The KMU descriptor is written by the runtime as DCR writes (`sw/runtime/common/queue.cpp`
in the upstream tree, the same file family as the pinned commit):

| DCR name | Value written | Meaning |
|---|---|---|
| `VX_DCR_KMU_STARTUP_ADDR0/1` | image base address (lo/hi) | PC where every warp begins executing (`__vx_cta_entry` is linked there) |
| `VX_DCR_KMU_KERNEL_ENTRY0/1` | kernel entry address (lo/hi) | the selected kernel's function entry; read back per CTA through `VX_CSR_CTA_ENTRY` |
| `VX_DCR_KMU_STARTUP_ARG0/1` | args blob address (lo/hi) | pointer handed to the kernel in `a0` |
| `VX_DCR_KMU_BLOCK_DIM_X/Y/Z` | blockDim.x/y/z | CUDA block shape |
| `VX_DCR_KMU_GRID_DIM_X/Y/Z` | gridDim.x/y/z | CUDA grid shape |
| `VX_DCR_KMU_LMEM_SIZE` | local memory size | bytes of shared memory per CTA |
| `VX_DCR_KMU_BLOCK_SIZE` | product of blockDim | threads per CTA |
| `VX_DCR_KMU_WARP_STEP_X/Y/Z` | `tpw % bd.x`, `(tpw/bd.x) % bd.y`, `(tpw/(bd.x*bd.y)) % bd.z` | how a 32-thread warp walks the block's x/y/z extents |
| `VX_DCR_KMU_CLUSTER_DIM_X/Y/Z` | cluster dims | CTAs per cluster |

Both addresses are XLEN-wide and split into a lo/hi DCR pair.

The runtime then issues the launch command. The command-processor wire protocol (upstream
`sw/runtime/common/device.cpp:60-101`) is:

| Opcode | Value | Meaning |
|---|---:|---|
| `CP_OPCODE_MEM_WRITE` | 0x01 | write device memory |
| `CP_OPCODE_MEM_READ` | 0x02 | read device memory |
| `CP_OPCODE_MEM_COPY` | 0x03 | copy in device memory |
| `CP_OPCODE_DCR_WR` | 0x04 | DCR write (the KMU descriptor above) |
| `CP_OPCODE_DCR_RD` | 0x05 | DCR read |
| `CP_OPCODE_LAUNCH` | 0x06 | launch the programmed descriptor |
| `CP_OPCODE_EVT_SIG` | 0x08 | event signal |
| `CP_OPCODE_EVT_WAIT` | 0x09 | event wait |
| `CP_OPCODE_CACHE_FLUSH` | 0x0A | cache flush |
| `CP_OPCODE_LAUNCH_QMD` | 0x0B | launch with a queued command descriptor |
| `CP_OPCODE_DRAW` | 0x0C | graphics draw |
| `CP_OPCODE_LAUNCH_IND` | 0x0D | indirect launch |

CP register-file offsets (`device.cpp:60-77`): `CTRL` 0x000, `STATUS` 0x004 (bit0 busy,
bit1 error), `DEV_CAPS` 0x008, `SATP_LO/HI` 0x028/0x02C, queue registers at 0x100-0x130
(`Q_RING_BASE_LO/HI` 0x100/0x104, `Q_HEAD_ADDR_LO/HI` 0x108/0x10C, `Q_CMPL_ADDR_LO/HI`
0x110/0x114, `Q_RING_SIZE_LOG2` 0x118, `Q_CONTROL` 0x11C, `Q_TAIL_LO/HI` 0x120/0x124,
`Q_SEQNUM` 0x128, `Q_ERROR` 0x12C, `Q_LAST_DCR_RSP` 0x130).

**Our hardware decision (scope):** we implement the KMU descriptor registers and a
single-shot launch command. The full CP ring/queue protocol, the graphics commands and the
indirect/QMD launch modes are **out of scope** for the first hardware revision; the runtime
adapter we write will program the KMU descriptor and issue one launch.

**Numeric DCR addresses are an open question (OQ-ABI-2):** the symbolic names above are the
only DCR identifiers visible in the allowed sources; the numeric map lives outside
`sw/**`.

---

## 2. Entry-state contract

Source of truth: `sw/kernel/src/vx_start.S:62-135` (the `KMU_ENABLE` branch, identical in
the pinned commit `50cb1745` at lines 62-135).

Before the first instruction of a kernel runs, the hardware must guarantee:

| # | Item | Value / rule | Source |
|---:|---|---|---|
| 1 | PC | the **program image base** (`VX_DCR_KMU_STARTUP_ADDR`), i.e. the address of `_start` / `__vx_cta_entry` (= `min_vma` of the `.vxbin`) | `vx_start.S:62-67`; `queue.cpp` startup_addr comment |
| 2 | `s11` | **kernel entry PC**, taken from `VX_CSR_CTA_ENTRY` (0xCE1) — the KMU supplies it per CTA | `vx_start.S:134`; VX_types.toml:606 |
| 3 | `a0` | **pointer to the kernel-argument block**, taken from `VX_CSR_MSCRATCH` (0x340) | `vx_start.S:135`; VX_types.toml:558 |
| 4 | `sp` | `VX_MEM_STACK_BASE_ADDR - (mhartid << VX_MEM_STACK_LOG2_SIZE)` | `vx_start.S:98-101` |
| 5 | `gp` | `__global_pointer` (only when the image needs it, `NEED_GP`) | `vx_start.S:90-96` |
| 6 | `tp` | `_end + mhartid * __tls_block_size`; TLS image initialised by `__init_tls` | `vx_start.S:110-119` |
| 7 | `satp` | page-table root built from `VX_MEM_PAGE_TABLE_BASE_ADDR` (Sv39 or Sv32), only when the VM is enabled | `vx_start.S:68-89` |
| 8 | global ctors | `__libc_init_array` is called before the kernel | `vx_start.S:121-129` |
| 9 | `ra` | undefined at entry (the trampoline does `jalr ra, s11`) | `vx_start.S:140` |
| 10 | other GPRs | undefined, except those the trampoline itself sets (`t0`, `t1`) | `vx_start.S:74-135` |

After the kernel returns, the trampoline executes (in this exact order):
`wsync` (drain the warp pipeline) then `vx_tmc 0` (retire the warp) — `vx_start.S:142-145`.

**Notes**

* The stack pointer and the TLS pointer are computed **by software** from the hart id, so the
  hardware does not need to know the stack stride. `VX_MEM_STACK_LOG2_SIZE` is 13 in the
  pinned 3.x tree (`VX_types.toml:24`) and 14 in upstream master (`VX_types.toml:24`); see
  OQ-ISA-6.
* The kernel receives **no other arguments**: `a0` is the only argument register used.
  The kernel-argument block is an opaque blob produced by the compiler/runtime pair.
* `gp` is set with `.option norelax` + `la gp, __global_pointer`.
* The trampoline's `jalr ra, s11` is wrapped in `.option push/.option norvc` so that it is
  always 4 bytes (`vx_start.S:136-141`).

---

## 3. Per-CTA dispatch window

`vx_start.S:130-145` documents the dispatch window:

```
csrr  s11, VX_CSR_CTA_ENTRY      # kernel entry for this CTA
csrr  a0,  VX_CSR_MSCRATCH       # kernel-argument pointer
jalr  ra, s11                    # call the kernel
.insn r CUSTOM0, 7, 0, x0,x0,x0  # wsync  (drain)
.insn r CUSTOM0, 0, 0, x0,x0,x0  # tmc 0  (retire warp)
```

* The upstream comment states the scheduler *re-enters here for each new CTA on this warp
  slot by rewinding PC over this exact 5-instruction (20-byte) block*.
* **Our hardware decision:** we must not depend on a hard-coded window size. The KMU in our
  RTL latches the CTA-entry PC per CTA and re-enters the trampoline at the **entry PC** it
  was given (`VX_DCR_KMU_STARTUP_ADDR`), re-supplying `VX_CSR_CTA_ENTRY` and
  `VX_CSR_MSCRATCH` for the new CTA. The 20-byte window remains a *software* invariant we
  document but do not rely on (this also makes us robust to OQ-ISA-2, RVC being on or off).
* Per-CTA state that the KMU re-supplies: `VX_CSR_CTA_ENTRY` (0xCE1), `VX_CSR_MSCRATCH`
  (0x340), and the CTA identity/dimension CSRs of section 4.
* The CTA dispatch order (which CTA goes to which core/warp) is **ours to choose**; the
  software only requires that every CTA runs exactly once and that the CTA identity CSRs
  are consistent within a CTA.

---

## 4. Thread / block indices, warp and thread numbering

### 4.1 The KMU path (CSRs)

`sw/kernel/include/vx_spawn2.h:26-151` defines the CUDA-visible indices as CSR reads:

| CUDA symbol | CSR | Number |
|---|---|---:|
| `threadIdx.x/y/z` | `VX_CSR_CTA_THREAD_ID_X/Y/Z` | 0xCD3 / 0xCD4 / 0xCD5 |
| `blockIdx.x/y/z` | `VX_CSR_CTA_BLOCK_ID_X/Y/Z` | 0xCD6 / 0xCD7 / 0xCD8 |
| `blockDim.x/y/z` | `VX_CSR_CTA_BLOCK_DIM_X/Y/Z` | 0xCD9 / 0xCDA / 0xCDB |
| `gridDim.x/y/z` | `VX_CSR_CTA_GRID_DIM_X/Y/Z` | 0xCDC / 0xCDD / 0xCDE |
| CTA id (local group) | `VX_CSR_CTA_ID` | 0xCD0 |
| warp rank in CTA | `VX_CSR_CTA_RANK` | 0xCD1 |
| warps in CTA | `VX_CSR_CTA_SIZE` | 0xCD2 |
| cluster size | `VX_CSR_CTA_CLUSTER_SIZE` | 0xCE0 |
| local-memory base of this CTA | `VX_CSR_CTA_LMEM_ADDR` | 0xCDF |

`threadIdx` is the **flat thread index inside the block** decomposed over (x, y, z) by the
block shape; `blockIdx` is the CTA's linear index inside the grid decomposed over (x, y, z).
The decomposition order is x-fastest (CUDA semantics).

### 4.2 The legacy spawn path (TLS variables)

`sw/kernel/include/vx_spawn.h:23-39` and `sw/kernel/src/vx_spawn.c:27-34`: in this model
`threadIdx` and `blockIdx` are **`__thread` (TLS) variables** and `gridDim`/`blockDim` are
plain globals; the *software* computes them:

* `vx_spawn.c:130-136` — `local_task_id = group_warp_id * threads_per_warp + thread_id`,
  then `threadIdx.x = local_task_id % blockDim.x`,
  `threadIdx.y = (local_task_id / blockDim_x) % blockDim_y`,
  `threadIdx.z = local_task_id / (blockDim_x * blockDim_y)`.
* `vx_spawn.c:80-82` — `blockIdx.x = task_id % gridDim_x`,
  `blockIdx.y = (task_id / gridDim_x) % gridDim_y`, `blockIdx.z = task_id / (gridDim_x*gridDim_y)`.

**Consequence for our hardware:** in the legacy path the hardware must supply only
`VX_CSR_THREAD_ID` (0xCC0), `VX_CSR_WARP_ID` (0xCC1), `VX_CSR_CORE_ID` (0xCC2),
`VX_CSR_NUM_THREADS/WARPS/CORES` (0xFC0-0xFC2) and `VX_CSR_MSCRATCH`; the indices are
computed in software. In the KMU path the hardware must additionally supply the CTA CSRs
of section 4.1.

### 4.3 Warp and thread numbering

* `VX_CSR_THREAD_ID` (0xCC0) = logical thread id inside the warp, **0..31**.
* `VX_CSR_WARP_ID` (0xCC1) = warp id inside the core, 0..`VX_CSR_NUM_WARPS`-1.
* `VX_CSR_CORE_ID` (0xCC2) = core id, 0..`VX_CSR_NUM_CORES`-1.
* `VX_CSR_MHARTID` (0xF14) = **global** hart id (thread id across the processor); this is
  the value used for the stack and TLS strides.
* Flat local thread index within a CTA (legacy path):
  `cta_rank * num_threads_per_warp + thread_id` (`vx_spawn2.h:26`).
* The **logical warp width is 32**; the **physical execution width** is 4, 8 or 16 lanes.
  Mapping and sub-stepping are specified in `spec/isa.md` section 4.7.
* `VX_CSR_NUM_THREADS` (0xFC0) must report **32** (the logical width), not the physical
  lane count — the software divides by it.

### 4.4 32-thread warp on fewer physical lanes

* The warp executes `ceil(32 / PHYSICAL_EXECUTION_LANES)` sub-steps per instruction.
* `vx_tmc` masks are 32-bit **logical** masks; a sub-step is skipped entirely when all of
  its threads are masked off.
* Instruction fetch is per warp, not per lane: the whole warp shares one PC.
* `VX_CSR_ACTIVE_THREADS` (0xCC4) reports the logical active mask, not the physical lane
  occupancy.

---

## 5. Kernel argument block

* The runtime stages an argument blob into a device scratch slot
  (`args_slot_acquire` + `dev_write` in the upstream launch path) and programs its address
  into `VX_DCR_KMU_STARTUP_ARG0/1`.
* The hardware delivers that address to the kernel in `a0` (via `VX_CSR_MSCRATCH`).
* The **layout of the blob is defined by the compiler/runtime pair, not by the hardware**.
  The kernel body sees a single pointer argument (`define void @kernel_attr(ptr %p)` in
  `llvm/test/CodeGen/RISCV/vortex-kernel-csr.ll`).
* **Our hardware obligation:** pass the pointer through unchanged and make it visible in
  `a0` at kernel entry. Any pointer-width or alignment requirement is a software contract.
* For the legacy spawn path the spawn-argument block is placed in `VX_CSR_MSCRATCH` by the
  software itself (`vx_spawn.c:255` and `:316`) — the hardware only stores/returns it.

---

## 6. Kernel binary format

### 6.1 Container

`sw/kernel/scripts/vxbin.py` (pinned commit `50cb1745`, same file in upstream master) builds
the `.vxbin`:

```
[ min_vma      : u64 little-endian ]
[ max_vma      : u64 little-endian ]
[ payload      : bytes ]
[ VXSYMTAB footer : optional ]
```

* `min_vma` / `max_vma` come from the ELF `PT_LOAD` segments (`get_vma_size`,
  `vxbin.py:24-51`); `max_vma` is `max(elf max_vma, _end)` so the BSS extent is covered.
* The payload is `objcopy -O binary` output of the ELF, zero-padded up to `_edata`
  (`vxbin.py:120-135`).
* `max_vma` therefore covers `_edata .. _end` (BSS), which the loader must zero.

### 6.2 VXSYMTAB footer

`vxbin.py:93-116`:

```
[ string blob : kernel names, back to back ]
[ entries    : N x { name_off:u32, name_len:u16, pad:u16, pc:u64 } ]
[ n_symbols  : u32 ]
[ magic      : 8 bytes, ASCII 'VXSYMTAB' ]
```

* The footer is present only when the ELF contains at least one `__vx_kentry_<name>` symbol
  (`get_kernel_entries`, `vxbin.py:77-91`).
* The conventional kernel name `kernel_main` is exposed under the public name `main`.
* A **footer-less** `.vxbin` is legal: the KMU then enters at `min_vma`, where `_start`
  sits, and `_start` is the entry stub for the kernel conventionally named `kernel_main`
  (`vx_start.S:45-59`).

### 6.3 ELF sections that matter

| Section | Meaning |
|---|---|
| `.init` | holds `_start` / `__vx_cta_entry`; the KMU enters here |
| `.text` | code |
| `.data` | initialised data (ends at `_edata`) |
| `.bss` | zero-initialised data (`_edata .. _end`) |
| `.tdata` / `.tbss` | thread-local storage; per-hart stride is `__tls_block_size` |
| `.vx_entry` | per-kernel entry stubs (`lla s11, <kernel>; j __vx_cta_entry`) in the multi-entry image |

The `.vx_entry` stub shape is documented in `vx_start.S:45-51`.

### 6.4 What the loader must do

1. Parse the 16-byte header, then map `[min_vma, max_vma)` into the device address space.
2. Copy the payload; **zero the BSS region** (`_edata .. max_vma`).
3. If the VXSYMTAB footer is present, parse it and build the kernel-name -> PC table;
   otherwise register the single entry at `min_vma` under the name `main`.
4. Provide the kernel entry PC to the KMU as `VX_DCR_KMU_KERNEL_ENTRY0/1`.

---

## 7. Barrier semantics

### 7.1 Instructions

| Instruction | funct3/funct7 | Operands |
|---|---|---|
| `vx_barrier` | 4 / 0 | rs1 = barrier id, rs2 = number of participating warps |
| `vx_barrier_arrive` | 6 / 0 | rs1 = barrier id, rs2 = num warps, rd = phase |
| `vx_barrier_wait` | 6 / 0 | rs1 = barrier id, rs2 = phase |
| `vx_barrier_expect_tx` | 6 / 0 | rs1 = barrier id, rs2 = count \| 0x80000000 |

### 7.2 `vx_barrier id, num_warps`

* Warp-synchronous: the issuing warp blocks until `num_warps` warps of the same CTA have
  arrived at the same barrier id.
* **Barrier id packing** (`sw/kernel/include/vx_barrier.h:23-26`):
  `bar_id = (id << 8) + get_local_group_id()` — the barrier slot is
  `{ id[31:8], cta_id[7:0] }`.
* The `group_barrier` variant uses `bar_id = (id << 8)` (no CTA id) so that several CTAs
  share one hardware barrier slot (`vx_barrier.h:105-111`); the `gbarrier` variant uses
  `bar_id = (id << 8) | 0x80000000` for a device-wide barrier (`vx_barrier.h:64-66`).
  **Our hardware must therefore decode the barrier id as `{global_id[31:8], cta_id[7:0]}`**
  and reserve the 0x80000000 bit for the global-barrier flavour.
* `VX_CSR_NUM_BARRIERS` (0xFC4) reports how many barrier units exist.

### 7.3 Arrive / wait phases

* `vx_barrier_arrive(id, num_warps)` returns the barrier's **phase bit**, *sampled before*
  this arrival is applied (`vx_barrier.h:28-32`).
* `vx_barrier_wait(id, phase)` blocks **while the barrier's phase still equals `phase`**
  (the phase is a single toggling bit, so the wait is not `>=` but `==`)
  (`vx_barrier.h:34-39`).
* The barrier flips its phase only when the arrival count reaches `num_warps`; with
  `expect_tx` it also requires the pending-transaction count to be zero
  (`vx_intrinsics.h:585-591`).
* Arrive/wait must be **warp-collective** in the sense that the whole warp arrives (one
  arrival per warp, not per thread).

### 7.4 `__syncthreads()`

`sw/kernel/include/vx_spawn.h:64-65` and `sw/kernel/include/vx_spawn2.h:150-151`:

```
#define __syncthreads() vx_barrier(get_local_group_id(), get_num_sub_groups())
```

* KMU path: `get_local_group_id()` = `VX_CSR_CTA_ID` (0xCD0), `get_num_sub_groups()` =
  `VX_CSR_CTA_SIZE` (0xCD2) — the number of warps in the CTA.
* Legacy path: `__local_group_id` and `__warps_per_group` are TLS/global variables set by
  `vx_spawn_threads` (`vx_spawn.c:132-133, 257`).
* Therefore: **`__syncthreads()` == `vx_barrier(CTA_ID, WARPS_IN_CTA)`**, and the hardware
  must count arrivals **per warp** within the CTA, and must release all participating warps
  of the CTA together.
* `__syncthreads()` implies a memory fence for shared and global memory within the CTA; our
  hardware must order the CTA's shared-memory accesses around the barrier.

---

## 8. Exit and console

* `sw/kernel/src/vx_start.S:189-198` — `_Exit` writes the exit code to
  `VX_MEM_IO_EXIT_CODE` and then executes `wsync` + `tmc 0`.
* `VX_MEM_IO_EXIT_CODE` = `VX_MEM_IO_COUT_ADDR + VX_MEM_IO_COUT_SIZE + 8`
  (= 0x40 + 33536 + 8 = **0x8348** for XLEN=64) — VX_types.toml:50-51.
* The console buffer is at `VX_MEM_IO_COUT_ADDR` = `VX_MEM_IO_BASE_ADDR` = **0x40**
  (XLEN=64), layout `wr[SLOTS] u32, rd[SLOTS] u32, data[SLOTS][RING], lost[SLOTS] u32`
  with `SLOTS = 64`, `RING = 512` (VX_types.toml:35-49).
* The hardware must provide the exit-code word and the console ring; the exit code word is
  how the host learns that a kernel finished.

---

## 9. KMU DCR register set (symbolic)

The DCR **names** our hardware must implement (upstream `sw/runtime/common/queue.cpp`,
launch block):

```
VX_DCR_KMU_STARTUP_ADDR0 / _1
VX_DCR_KMU_KERNEL_ENTRY0 / _1
VX_DCR_KMU_STARTUP_ARG0   / _1
VX_DCR_KMU_BLOCK_DIM_X / _Y / _Z
VX_DCR_KMU_GRID_DIM_X  / _Y / _Z
VX_DCR_KMU_LMEM_SIZE
VX_DCR_KMU_BLOCK_SIZE
VX_DCR_KMU_WARP_STEP_X / _Y / _Z
VX_DCR_KMU_CLUSTER_DIM_X / _Y / _Z
```

Related DCRs referenced by the upstream runtime but **not** required for the CUDA path:
`VX_DCR_MMU_SATP_LO/HI`, `VX_DCR_MMU_FAULT_INFO`, `VX_DCR_MMU_FAULT_VA/_VA_HI`,
`VX_DCR_BASE_CACHE_FLUSH` (and the graphics `VX_DCR_TEX_*` / `VX_DCR_RASTER_*` /
`VX_DCR_OM_*` families).

**Numeric values: OQ-ABI-2 (open).**

---

## 10. Open questions

| ID | Question | Impact | How to close |
|---|---|---|---|
| OQ-ABI-1 | Does the CuPBoP host-side runtime launch through the KMU (Model A) or call `vx_spawn_threads` (Model B)? | decides whether Model B must stay in the RTL | read the `cupbop` submodule at `d289d365` (branch `vortex3.0`) — it was not checked out here |
| OQ-ABI-2 | Numeric DCR addresses of the KMU block | the RTL needs concrete addresses | the symbolic names are public; the numeric map is not in `sw/**` |
| OQ-ABI-3 | Exact byte layout of the kernel-argument blob | our hardware only forwards a pointer, so no hardware impact; needed by our runtime | read the CuPBoP host runtime (same submodule as OQ-ABI-1) |
| OQ-ABI-4 | Does the shipped image enable RVC? | the 20-byte dispatch-window invariant | check the produced image; our HW re-enters at the latched entry PC and does not depend on it |
| OQ-ABI-5 | Is `VX_CSR_CTA_ENTRY` per-CTA or per-warp? | dispatch granularity | the sources say *supplied per-CTA by the KMU* (VX_types.toml:606); treat as per-CTA |
| OQ-ABI-6 | Which CuPBoP-Vortex release is the product target? | the pinned commits above are master (`e0f6607`, *Volt v1.1*); a release tag may pin different upstream commits | fix the tag in the toolchain lock file |
