# Memory Model Specification

Status: draft v1.0 (Specification Agent)

Clean-room note: derived from public software sources only (`VX_types.toml`,
`VX_config.toml`, Vortex `sw/**`). No Vortex RTL (`hw/**`) and no SimX (`sim/**`) was read.

---

## 1. Address map

The map is a **hardware/software contract**: the hardware decodes these regions, the linker
places code and stack inside them, and the runtime addresses into them.
Source: `VX_types.toml` section `[memmap]` (comment at `VX_types.toml:17-19`).

### 1.1 Global map (XLEN = 64)

| Region | Base | Size / bound | Source |
|---|---:|---|---|
| IO / MMIO window | **0x0000_0000_0000_0040** | up to `VX_MEM_IO_END_ADDR` = 0x1_0000 | VX_types.toml:33, :51 |
| &nbsp;&nbsp;- console buffer (`COUT`) | 0x40 | 33536 bytes | VX_types.toml:35, :49 |
| &nbsp;&nbsp;- exit-code word | **0x8348** | 4 bytes | VX_types.toml:50 |
| User window (code, data, heap) | **0x0000_0000_0001_0000** | up to the stack window | VX_types.toml:20 |
| Stack / local-memory window | **0x0000_0001_FFFF_0000** | see section 1.3 | VX_types.toml:31-32 |
| OM fragment aperture (graphics) | 0x0000_0000_E000_0000 | up to the page-table base | VX_types.toml:65-66 |
| Page-table base | **0x0000_0000_F000_0000** | 4 KiB per page-table root | VX_types.toml:34 |

The exit-code address is derived, not literal:
`VX_MEM_IO_EXIT_CODE = VX_MEM_IO_COUT_ADDR + VX_MEM_IO_COUT_SIZE + 8` = 0x40 + 33536 + 8
= **0x8348** (VX_types.toml:50).

The OM aperture is a *virtual* range with no backing memory (graphics only) and is **out of
scope** for the CUDA path (VX_types.toml:58-66).

### 1.2 The 32-bit (XLEN = 32) variants

`VX_types.toml:20, 31-35` give the 32-bit forms: user base 0x0001_0000, IO base 0x0000_0040,
page table 0xF000_0000, stack base 0xFFFF_0000. Our target is **RV64**; the 32-bit values
are listed only so the address-map generator can emit both.

### 1.3 The stack window and the local-memory window

* `VX_MEM_LMEM_BASE_ADDR = $VX_MEM_STACK_BASE_ADDR` (VX_types.toml:32) — the local
  (shared) memory window starts at the same address as the stack window.
* **Our interpretation (design decision, to be confirmed against the loader):** the
  local-memory region is an **aperture**, not DRAM. Addresses in
  `[LMEM_BASE, LMEM_BASE + local_window_size)` are redirected by the LSU to the on-chip
  shared-memory arrays; the stack is real memory in the same window.
* The pinned 3.x tree has `VX_MEM_STACK_BASE_ADDR = 0x1FFFF0000` (a fixed address,
  VX_types.toml:31 at commit `50cb1745`); upstream master computes it from a
  `stack_window_top` expression (VX_types.toml:31 at commit `26e042b`). The hardware must
  therefore take the **stack base as a build-time parameter** of the software image rather
  than hard-coding it. See OQ-MEM-1.

### 1.4 Console buffer layout

VX_types.toml:35-49:

```
wr[SLOTS]   u32      producer write index per hart slot
rd[SLOTS]   u32      consumer read index per hart slot
data[SLOTS][RING]    byte rings, RING = 512 bytes per slot
lost[SLOTS] u32      dropped-byte counters
SLOTS = 64, RING = 512, total = 64*12 + 64*512 = 33536 bytes
```

Each hart gets a slot (`hartid mod SLOTS`). The producer drops the byte on a full ring and
atomically increments `lost[slot]`; the host drain reports the loss count. The buffer is
lossy and must never block a kernel.

---

## 2. Local (shared) memory

### 2.1 The two addressing modes (both must be supported)

**Legacy spawn path** (`sw/kernel/include/vx_spawn.h:61-62`):

```
#define __local_mem(size) \
  (void*)((int8_t*)csr_read(VX_CSR_LOCAL_MEM_BASE) + get_local_group_id() * size)
```

**KMU path** (`sw/kernel/include/vx_spawn2.h:147-148`):

```
#define __local_mem() (void*)(csr_read_nv(VX_CSR_CTA_LMEM_ADDR))
```

Consequences for the hardware:

* `VX_CSR_LOCAL_MEM_BASE` (0xFC3) must return the **device-global** base of the local
  memory window; the software adds the CTA (group) offset itself.
* `VX_CSR_CTA_LMEM_ADDR` (0xCDF) must return the base of **this CTA's** local memory.
* To keep the two consistent we define:
  `VX_CSR_CTA_LMEM_ADDR = VX_CSR_LOCAL_MEM_BASE + CTA_ID * LMEM_SIZE`,
  where `LMEM_SIZE` is the per-CTA local-memory size programmed by the KMU
  (`VX_DCR_KMU_LMEM_SIZE`). The legacy formula adds `group_id * size` to the same base, so
  both paths name the same bytes.
* The **per-CTA partitioning is therefore by CTA id**, and every CTA of a kernel sees a
  distinct slice of the shared-memory array.

### 2.2 Sizing

* `LMEM_SIZE` comes from the launch descriptor (`VX_DCR_KMU_LMEM_SIZE`).
* The shared-memory array must hold at least `num_ctas_resident * LMEM_SIZE` bytes; the
  hardware must report the real capacity and the runtime must reject a launch that does not
  fit (**no silent truncation**).
* The kernel's `__shared__` allocation is rounded up by the compiler to the local-memory
  granularity; the runtime must allocate the *rounded* size and program the same value in
  `LMEM_SIZE`, otherwise the two paths disagree.
* **Design decision:** we round the per-CTA local-memory size up to a multiple of
  `4 * MEMORY_BANKS` bytes (the bank-interleave granularity) so that each CTA's slice
  starts at the same bank phase. The runtime must use the same rounding.

### 2.3 Bank behaviour we must guarantee

* The shared memory is organised in `MEMORY_BANKS` banks; bank index =
  `(byte_address / 4) mod MEMORY_BANKS` (word-interleaved).
* **Correctness guarantee (normative):** two accesses from the same warp that map to the
  same bank but to different words are **serialised** by the LSU. The result must be
  identical to an atomic execution of the accesses; the hardware may take several cycles.
* A warp access that covers all banks with distinct words (the common `smem[i]` pattern with
  consecutive words) must complete in a single bank-conflict-free access.
* Byte-enable writes to the same word from different lanes in one instruction are merged
  into a single bank write with a byte mask (no read-modify-write race).
* The shared-memory read-during-write behaviour must be defined and identical to the rest of
  the design: our choice is **write-first with forwarding** within a bank for accesses from
  the same warp, and read-first (stale) for accesses from a different warp that has not
  reached a barrier. The barrier (`vx_barrier`) is the ordering point, so this is safe.
* **Atomicity inside shared memory:** the RISC-V A-extension atomics on shared-memory
  addresses must be performed at the shared-memory banks themselves (not forwarded to L2),
  so that they are atomic with respect to other CTAs' CTAs on the same bank. This matches
  CUDA's guarantee that `atomicAdd` on `__shared__` is per-CTA.

---

## 3. Alignment and atomicity

### 3.1 Alignment

* Loads and stores must be naturally aligned: an address that is not aligned to the access
  size must raise a **load/store access-fault trap** (or a misaligned-access exception),
  never silently wrap, never split into two accesses with a visible race.
* The shared-memory aperture has the same alignment requirement; the aperture base must be
  4-byte aligned and, for the bank interleave, the CTA slice base must be
  `4 * MEMORY_BANKS` aligned (section 2.2).
* The page-table base `VX_MEM_PAGE_TABLE_BASE_ADDR` (0xF000_0000) is 4 KiB aligned, as
  required by Sv39/Sv32.
* The OM aperture must be 64-byte aligned (the LSU classifies at 64-byte block granularity)
  — graphics only, out of scope.

### 3.2 Atomicity

* Naturally aligned 32-bit and 64-bit loads and stores are **single-copy atomic**.
* The A extension's atomic memory operations (`lr`/`sc`, `amoadd`, `amoswap`, `amoxor`,
  `amoand`, `amoor`, `amomin/max`, `amominu/maxu`) on aligned addresses up to 64 bits are
  **single-copy atomic device-wide**.
* The atomic unit is the **L2 slice** that owns the address; an atomic operation never
  completes in an L1 that could hold a stale copy (section 5).
* `amoswap` with the swap value equal to the current value is the implementation of CUDA
  `atomicCAS`; `amoadd.w.d` is the implementation of CUDA `atomicAdd` on 64-bit values.
* **32-bit atomics on 64-bit data** (the classic CUDA `atomicAdd(double*)` /
  `atomicCAS(unsigned long long*)` emulation) require the compiler to emit a
  load-CAS loop; the hardware must not reorder or duplicate the 32-bit accesses inside one
  amo pair. Our hardware executes each 32-bit access of a pair atomically; the pair as a
  whole is not atomic (this matches the RISC-V A specification).

---

## 4. Fences and ordering

* `fence iorw, iorw` (`vx_fence()`, `sw/kernel/include/vx_intrinsics.h:372-374`) must
  provide **device-scope** ordering: no store issued before the fence may be observed after
  a load issued after it by another hart. Implementations may be stronger.
* `fence` must not be a no-op and must not be reordered with respect to the warp's own
  instruction stream.
* `vx_barrier` (CTA scope) orders the CTA's shared-memory accesses: a store issued by a
  warp before the barrier must be visible to every other warp of the same CTA after the
  barrier. This is the ordering guarantee `__syncthreads()` relies on.
* `vx_wsync` drains the warp's own pipeline; it is **not** a memory fence and does not
  order other warps' accesses.
* The compiler may not reorder memory operations across `vx_fence()`/`vx_barrier()`; the
  intrinsics are marked `volatile` with a `memory` clobber in the public headers
  (`vx_intrinsics.h:115, 168, 372`).

---

## 5. Cache and coherence requirements

* **Our design (normative for our RTL):** L1 is **write-through, non-private-writeback**;
  the **L2 is the coherence point** and is shared by all cores.
* Consequence: every store reaches the L2 slice in program order; there is no dirty line in
  an L1, so a cross-core atomic at L2 always sees the latest value.
* Loads may be cached in L1 **only** if the line is known to be clean at the coherence point
  (i.e. the L1 never holds a dirty copy). A line that may be written by another core must
  either be snooped or bypassed; the simplest correct implementation is to make L1 caches
  **read-only with snoop-based invalidation on write** (write-through + invalidate).
* Atomic operations must **not** be served from a cached copy: an `amo` to an address cached
  in L1 must either invalidate that line or bypass the cache. We require the bypass.
* The shared (local) memory is **not** cached in the L1/L2 hierarchy: it is a separate
  on-chip structure reached through the aperture of section 1.3.
* Cross-core atomics: an `amo` is serialised at the owning L2 slice; concurrent atomics from
  different cores to the same address are totally ordered and each observes the effect of
  the previous one. This is the guarantee CUDA's global `atomicAdd`/`atomicCAS` need.
* **Cache-flush before a launch:** the upstream runtime flushes the caches between launches
  (one DCR write to `VX_DCR_BASE_CACHE_FLUSH`, then one DCR read per core). Our runtime
  adapter must do the equivalent before reusing a memory region for a new kernel.
* The L1 must report a **coherent** view of the device memory to the DMA/command-processor
  path: a DMA read of a buffer written by a kernel must observe the writes (write-through
  gives this for free).

---

## 6. Address translation (VM)

* `VX_CSR_SATP` = 0x180 (VX_types.toml:544). The trampoline programs it with the page-table
  root derived from `VX_MEM_PAGE_TABLE_BASE_ADDR` (0xF000_0000) in Sv39 or Sv32 mode
  (`vx_start.S:68-89`).
* **Our first revision supports Bare mode only** and treats the `satp` write as a no-op
  that is logged; the page-table window stays reserved but unused. When VM support is
  added, the STACK and page-table regions are MMU-bypass (the upstream source states the
  STACK and PT regions are MMU-bypass, `vx_start.S:72-73`).
* A kernel that enables VM (i.e. writes a non-zero `satp`) while the hardware is in Bare
  mode must be **rejected at launch time** with a clear error, not silently mis-executed.

---

## 7. Open questions

| ID | Question | Impact | How to close |
|---|---|---|---|
| OQ-MEM-1 | Exact stack-window size and base | the stack base is a software constant, so this is a build-time parameter, not a hardware one | fix the values in the image build (the pinned 3.x tree says `STACK_BASE = 0x1FFFF0000`, `LOG2_SIZE = 13`; upstream master says `LOG2_SIZE = 14`) |
| OQ-MEM-2 | Is the local-memory window an aperture or ordinary DRAM? | decides whether the LSU must special-case the range | the upstream sources use an aperture model (the `__local_mem()` macro returns an address in the stack window that must land in shared memory); our RTL implements the aperture |
| OQ-MEM-3 | Number of shared-memory banks and the interleave | affects the bank-conflict rule of section 2.3 | our design decision: word-interleaved, `MEMORY_BANKS` configurable; to be cross-checked against the toolchain's local-memory allocator |
| OQ-MEM-4 | Does the CuPBoP runtime allocate local memory per CTA or per *resident group*? | decides whether `CTA_ID` or the legacy group id is the partition key | the legacy path partitions by `get_local_group_id()`; the KMU path partitions by CTA id; our design unifies them on the CTA id |
| OQ-MEM-5 | Exact layout of the kernel-argument blob | no hardware impact (pointer pass-through) | read the CuPBoP host runtime |
