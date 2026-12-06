# Microarchitecture Specification

Status: draft v1.0

Clean-room note: the GPU RTL under `rtl/` is an independent design. This
document describes that design and was written from the RTL in this
repository. No third-party GPU RTL was used as an implementation template.
See `ORIGINALITY_REPORT.md` and `IP_PROVENANCE.md` for the full provenance
statement.

---

## 1. Scope and conventions

The device is a parameterised RV64 SIMT GPU. Every structural number comes
from `gpu_config_pkg`, which `scripts/gen_config.py` generates from
`configs/<name>.json`; no RTL file hard-codes a core count, warp count, lane
count or cache geometry.

| Term | Meaning |
|---|---|
| Core | one SIMT core: `NUM_WARPS` warp slots, `NUM_LANES` physical lanes |
| Warp | `THREADS_PER_WARP` (32) logical threads sharing one PC |
| Slice | `NUM_LANES` threads of a warp executed in one cycle; a warp has `SLICES` slices |
| CTA | a work group; all of its warps live on one core |
| Beat | `MEM_BEAT_BYTES` bytes on the memory interface (`MEM_DATA_WIDTH/8`) |
| Line | `L1_LINE_BYTES` = `L2_LINE_BYTES` bytes, `L1_BEATS` beats |

Source files:

| Block | File |
|---|---|
| Device top | `rtl/top/gpu_top.sv` |
| CTA dispatcher | `rtl/control/gpu_cta_dispatch.sv` |
| CTA launcher | `rtl/control/gpu_cta_launch.sv` |
| Core | `rtl/core/gpu_core.sv` |
| Fetch / issue / decode | `rtl/core/gpu_fetch.sv`, `gpu_issue.sv`, `gpu_decode.sv` |
| Operand collector / register file | `rtl/core/gpu_operand_collector.sv`, `gpu_regfile.sv` |
| Scoreboard / writeback | `rtl/core/gpu_scoreboard.sv`, `gpu_writeback.sv` |
| Thread state / warp control | `rtl/core/gpu_thread_state.sv`, `rtl/execution/gpu_warp_ctrl.sv` |
| Execution units | `rtl/execution/gpu_{alu,mul,div,fpu,sfu,csr}.sv` |
| Load/store unit | `rtl/memory/gpu_lsu.sv` |
| Shared memory | `rtl/memory/gpu_smem.sv` |
| Barrier unit | `rtl/control/gpu_barrier.sv` |
| L1 cache (instruction and data) | `rtl/memory/gpu_cache_l1.sv` |
| L2 cache | `rtl/memory/gpu_cache_l2.sv` |
| Memory port arbiter | `rtl/interconnect/gpu_mem_arbiter.sv` |
| Performance monitoring unit | `rtl/monitor/gpu_pmu.sv` |
| SRAM wrappers | `rtl/technology/generic/gpu_sram_*.sv`, `gpu_regfile_lane.sv` |

---

## 2. Device top level

```
  dcr/launch --> gpu_cta_dispatch --> gpu_cta_launch x NUM_CORES
                                          |
                                          v
                                   gpu_core x NUM_CORES
                                    |            |
                                 gpu_cache_l1  gpu_cache_l1   (L1I, L1D per core)
                                    |            |
                                    +-----+------+
                                          |
                                 gpu_mem_arbiter (2*NUM_CORES ports)
                                          |
                                    gpu_cache_l2
                                     |        |
                              ifetch port   data port
```

### 2.1 CTA dispatch

`gpu_cta_dispatch` owns the device control registers, walks the grid and hands
each CTA to a core whose launcher is idle.

* DCR window `0x010`-`0x023` (our own numbering, see OQ-ABI-2 in
  `spec/abi.md`): startup address, kernel entry, startup argument pointer,
  block dim x/y/z, grid dim x/y/z, local-memory size, block size, warp step
  x/y/z, cluster dim x/y/z.
* A launch is accepted only in `ST_IDLE`. An empty grid is a legal no-op.
* A CTA that needs more warps than a core has (`ceil(block_size/32) >
  NUM_WARPS`) moves the dispatcher into a sticky `ST_ERR` and reports
  `err_code = 8`. The code is gated by the error state, so a successful launch
  reports 0.
* Core selection is round-robin starting at a pointer that advances past the
  core just granted.
* `cta_done_count` counts launcher completion pulses; the dispatcher returns
  to `ST_IDLE` when it reaches the grid size.
* `launch_pulse` is a one-cycle pulse on an accepted launch. Every cache uses
  it to drop all of its lines, because the host may have rewritten memory
  between launches and the caches cannot observe that.

### 2.2 CTA launch

`gpu_cta_launch` activates the warps of one CTA on one core, waits until the
core has retired all of them (`core_idle && warp_active == 0`) and then pulses
`done_valid` for one cycle. `start_ready` is low for the whole time a CTA is
resident, which is what enforces one CTA per core.

### 2.3 Why a CTA never crosses a core

Shared memory, the barrier unit and the CTA identity are all core local. Moving
a warp of a CTA to another core would need the local-memory aperture, the
barrier arrival counts and the divergence state to be shared, which is a
distributed protocol rather than a wire. One CTA per core keeps all three
local and makes the launcher a five-state machine.

### 2.4 Status aggregation

`mcycle` is the counter of core 0 (all cores share one clock and one reset).
`minstret` is the sum over cores. The device error output prefers the
dispatcher error, otherwise the lowest-index halted core.

---

## 3. SIMT core

### 3.1 Pipeline

```
  fetch --> issue(+decode) --> operand collector --> functional unit --> writeback
                |                    |                    |
             scoreboard          register file       control queue --> thread state
```

Decoding happens at issue time, so there is no separate decode stage.

### 3.2 Fetch

`gpu_fetch` owns one PC per warp, a two-entry instruction buffer per warp and a
one-beat fetch buffer per warp. The fetch buffer holds the last beat fetched for
that warp, so sequential instructions that share a beat cost no extra memory
traffic. Requests are beat aligned and carry `MEM_ATTR_FETCH`; a warp has at
most one request outstanding, and the response is matched by the warp field. A
`pc_set` (activation, branch resolution, join to a parked path) rewrites the PC
and flushes the instruction buffer; a response that arrives for a redirected
warp is dropped.

### 3.3 Issue and decode

`gpu_issue` issues one instruction per cycle. Warps are visited round-robin and
the pointer advances both on a successful issue and on a scoreboard stall, so a
warp waiting for a register never blocks the others. `gpu_decode` is purely
combinational and covers RV64I/M/A/F/D, Zicond, Zacas and the custom warp
control, vote and shuffle encodings. Anything not listed is marked illegal and
the core reports it as an unsupported instruction rather than silently doing
something else.

### 3.4 Operand collector

`gpu_operand_collector` takes one issued instruction, walks its `SLICES`, reads
the operands of every slice from the register file and pushes one execution
packet per slice into the queue of the target functional unit. All slices of an
instruction are pushed back to back, which is what lets the units keep
per-instruction state across slices.

### 3.5 Register file

`gpu_regfile` is `NUM_LANES` lanes of integer registers plus `NUM_LANES` lanes
of floating-point registers. Four read ports are broadcast to every lane; each
lane returns the value of its own thread slot, so one read request produces
`NUM_LANES` operand values. Each lane holds `RF_COPIES` (2) replicated copies
of a 2R1W array so that three operands are always readable in one cycle.

### 3.6 Scoreboard

`gpu_scoreboard` keeps two 32-bit pending masks per warp, one for the integer
file and one for the floating-point file. A destination register may only have
one outstanding writer, so issue stalls on write-after-write as well as on
read-after-write. That is 64 flops per warp and a hazard check of a few gates.
An entry is released on the last writeback beat of the instruction.

### 3.7 Execution units

Integer ALU, multiplier, divider, floating-point unit, special function unit
(vote and shuffle) and the CSR file. The FPU design is described in
`docs/analysis/fpu_design.md`; its RTL is verified against `tools/refmodel/fpu_ref.py`.

### 3.8 Writeback

`gpu_writeback` commits one beat per cycle to the register file. Sources are
granted round-robin so that no functional unit can starve another.

### 3.9 Thread state and warp control

`gpu_thread_state` holds the active-thread mask, the per-thread predicates, the
divergence (IPDOM) stack and the CTA identity of every warp; the semantics are
those of `spec/isa.md` 4.2-4.5. The PC itself belongs to the fetch unit; this
block only stores the PC of a parked path.

`gpu_warp_ctrl` resolves branches and warp-control instructions. Every record
that can change architectural warp state -- from the functional units, the CTA
launcher, `vx_wspawn` and the barrier unit -- enters one queue inside
`gpu_core` and is applied one record per cycle, which keeps the thread-state
update port single and ordered.

### 3.10 Barrier unit

`gpu_barrier` provides three services on one unit: a blocking barrier that
releases all warps of a CTA when the expected warp count has arrived, an
asynchronous arrive that returns a phase, and a wait that blocks until the
phase of the barrier differs from the phase passed in. Releases are issued one
warp per cycle through a single release mask.

---

## 4. Memory subsystem

### 4.1 Beat protocol

Every memory port in the device uses the same two records from `gpu_pkg`:

| `mem_req_t` | `mem_rsp_t` |
|---|---|
| `valid`, `addr`, `write`, `size`, `attr`, `data`, `be`, `warp`, `tag`, `amo_op`, `data2` | `valid`, `data`, `warp`, `tag`, `error` |

`attr` is one of `MEM_ATTR_GLOBAL`, `MEM_ATTR_LOCAL`, `MEM_ATTR_IO`,
`MEM_ATTR_AMO`, `MEM_ATTR_FETCH`. Requests are beat aligned and `size` is
`MEM_BEAT_BYTES`; `be` carries the byte enables. Because the protocol is the
same at every level, a testbench memory model, an FPGA DDR wrapper or a memory
controller can be attached without changing the core or the caches.

### 4.2 Load/store unit and coalescer

`gpu_lsu` collects an instruction slice by slice into a warp-wide address and
data buffer, then walks the active threads: it picks the lowest pending thread,
groups every pending thread that falls in the same beat and the same address
space, and issues one beat-wide request for the group. Atomics, LR and SC are
never coalesced, because each is its own atomic operation. Addresses inside the
CTA local-memory aperture go to the on-chip shared memory instead of the memory
system. Requests are issued one at a time, so responses are naturally in order
and no memory disambiguation is needed.

### 4.3 Shared memory

`gpu_smem` is `SMEM_BANKS` banks, word interleaved exactly as
`spec/memory_model.md` 2.3 requires: beat word `w` lives in bank
`w mod SMEM_BANKS` at position `w / SMEM_BANKS`. One beat is therefore one
access to every bank in a single cycle, so a warp access that covers all banks
with distinct words is conflict free, and byte enables give sub-word writes
without a read-modify-write race. Every accepted request produces exactly one
response, writes included. An A-extension atomic on a shared-memory address is
performed at the banks: it takes one read cycle and one write cycle while
`req_ready` is low, so nothing can interleave between the two.

### 4.4 Atomics on global memory

Global atomics are executed by the memory system, not by a cache. The L2
serialises requests, so the read-modify-write at memory is atomic with respect
to every other core, and the same invalidation as for a store keeps the caches
from holding the pre-atomic value. The semantics are those of the A extension
and Zacas `amocas`, including the 32-bit sign-extended result.

---

## 5. Cache hierarchy

### 5.1 L1

`gpu_cache_l1` is instantiated once per core as the instruction cache
(`READ_ONLY = 1`, `ICACHE_SETS` sets, 2 ways) and once per core as the data
cache (`READ_ONLY = 0`, `L1_SETS` sets, `L1_WAYS` ways).

* **Read-allocate.** A read miss fetches the whole line from the L2 and installs
  it.
* **No write-allocate.** Stores, atomics and non-cacheable accesses are
  forwarded to the L2 unchanged.
* **Storage.** `WAYS` independent 1R1W tag arrays and `WAYS` independent 1R1W
  data arrays, one pair per way, so every way of a set is compared in a single
  cycle. A tag entry is `{pad, tag, valid}`.
* **No reset.** An SRAM macro cannot clear itself in one cycle, so the valid bits
  are cleared by a hardware walk after reset and again on every kernel launch.
* **Replacement.** A single global round-robin counter offset by the set index
  picks the victim: `victim = (counter + set) mod WAYS`. This needs no per-set
  state and keeps replacement bits out of the tag arrays.
* **Latency.** The tag read is issued in the cycle the request is accepted and a
  new request may be accepted in the cycle the previous response is handed over,
  so a hit costs two cycles. `ST_LOOKUP` exists only for the case where an
  invalidation landed between a read and its use.

### 5.2 L2

`gpu_cache_l2` is shared by all cores and is the coherence point of the device.

* **Read-allocate** for ordinary and instruction reads.
* **Write-through, no write-allocate.** A store is forwarded to memory unchanged,
  the L2 copy of the line is dropped and every L1 copy is invalidated. Memory
  therefore always holds the newest value, which is what lets the host and the
  testbench read results without a flush, and it removes dirty-line writeback
  from this revision.
* **Non-cacheable accesses** are forwarded and never allocate.
* **Two downstream ports.** Instruction traffic leaves through the instruction
  port and everything else through the data port, chosen by the attribute of the
  request that started the transaction. This keeps the top-level memory
  interface of the device unchanged while still giving a single shared L2.
* **In-order responses.** One request at a time, which is the contract the
  arbiter in front of the L2 relies on.

### 5.3 Coherence

The L2 broadcasts `inv_valid` as a level to every L1 at once (`2*NUM_CORES`
ports) and holds it until every L1 has answered with a one-cycle ack. The
response of the store that caused the invalidation is released only after that,
so a program that synchronises through memory cannot observe a stale L1 line.

Inside an L1 the invalidation has priority over the tag arrays. The request path
never has to reason about a lookup that raced with an invalidation: it simply
redoes the lookup afterwards. An invalidation that arrives while a line is being
filled drops the install instead. A response is never presented in a cycle in
which an invalidation is being offered.

### 5.4 What the hierarchy does not do

* No dirty lines and therefore no writeback path.
* No prefetch, no victim cache, no way prediction.
* No L2-to-L2 or multi-socket protocol: one L2 is the whole coherence domain.
* The L1 and L2 process one request at a time. This is a deliberate
  simplification; the measured cost on the VecAdd regression is in
  `docs/phase6_report.md`.

---

## 6. Interconnect

`gpu_mem_arbiter` merges `N` ports into one and routes every response back to
the core that issued the corresponding request.

* Round-robin grant; the pointer advances past the core just granted.
* An owner FIFO records the core index of every granted request, and each
  response pops one entry.
* The memory system behind the arbiter must answer in request order. That is
  what lets the module route responses without a tag extension. The testbench
  memory model, the L2 of this project and any in-order memory controller
  satisfy it; an out-of-order memory system would need the core index carried in
  the request and echoed in the response.
* The master side is backpressured when the owner FIFO is full, so a request can
  never be accepted without its owner record.

---

## 7. Performance monitoring unit

`gpu_pmu` is a bank of 32-bit event counters with an indexed read port
(`pmu_sel`, `pmu_data`, `pmu_clear` on `gpu_top`). Every event carries an 8-bit
increment, so a counter can either count occurrences or accumulate a value such
as the number of resident warps in a cycle. The counters wrap.

| `pmu_sel` | Event |
|---:|---|
| 0 | cycles |
| 1 | cycles in which every core is idle |
| 2 | resident warps, summed over the cycle |
| 3 / 4 | L1 instruction cache hits / misses |
| 5 / 6 | L1 data cache hits / misses |
| 7 | L1 invalidations applied |
| 8 | L1 lines installed |
| 9 / 10 / 11 | L2 hits / misses / lines installed |
| 12 | stores and atomics forwarded by the L2 |
| 13 / 14 | read / write beats at the device memory ports |
| 15 | accesses that bypassed a cache |

The counters are device state, not core state, so they deliberately do not live
in the per-core CSR file. A memory-mapped view for software belongs to the host
interface and is not part of this revision.

---

## 8. Parameterisation

| Parameter | minimal | standard | performance |
|---|---:|---:|---:|
| `NUM_CORES` | 1 | 2 | 4 |
| `NUM_WARPS` | 4 | 8 | 8 |
| `NUM_LANES` | 4 | 8 | 16 |
| `SLICES` | 8 | 4 | 2 |
| `MEMORY_DATA_WIDTH` | 256 | 256 | 512 |
| `L1_SETS` x `L1_WAYS` | 128 x 2 | 128 x 4 | 256 x 4 |
| `L2_SETS` x `L2_WAYS` | 256 x 4 | 512 x 4 | 512 x 8 |
| `ICACHE_SETS` | 32 | 64 | 128 |
| `SMEM_BANKS` | 4 | 8 | 16 |

Derived values (set index width, tag width, beats per line, register file
depth) are computed by `scripts/gen_config.py`, not by hand.

---

## 9. Known limitations

* The caches process one request at a time; a pipelined miss path is the obvious
  next step.
* The L2 is write-through without write-allocate, so every store costs a memory
  round trip.
* Global atomics are executed at memory rather than inside the L2.
* Cross-core coherence is guaranteed for programs that synchronise through
  memory. A read that is genuinely concurrent with a write from another core
  may see either value, as in any weakly ordered memory system.
* LR/SC reservations are core local.
* `vx_wgather` and `vx_tex` are not implemented; `CUSTOM1` (`0x2B`) is illegal;
  the `aq` and `rl` bits of the A extension are ignored. See
  `docs/phase4_report.md` for the full list of unconfirmed items.
* The functional reference model (`tools/refmodel/gpgpu_ref.py`) runs the CTAs of
  a grid one after the other. That matches parallel execution only for kernels
  whose CTAs do not race on shared memory.
