# FPGA Memory Wrapper Plan (BRAM / URAM inference vs vendor IP)

Status of this document: **plan** (工程准备完成 / project-prepared).

## 1. Policy

| Memory | Owner | Implementation |
|--------|-------|---------------|
| Global memory (host buffers, kernel arguments) | vendor IP | AVED platform: PCIe Gen5 x8 -> NoC -> DDR4 memory controller (2 channels, x16, DDR4-3200AA) |
| Shared memory (per SM scratchpad) | **ours** | URAM inference in a project owned wrapper |
| Register file / L1 cache per SM | **ours** | BRAM inference in a project owned wrapper |
| Constant / texture cache | **ours** | BRAM inference |
| Kernel code / instruction buffer | **ours** | BRAM inference |
| Host-facing register block | **ours** | Flip-flops + optional BRAM |

Rule: **we infer our own memories; we only take vendor IP for the platform**
(PCIe, NoC, DDR4 controller, clocking wizard, reset).  This keeps the FPGA
RTL portable to the ASIC flow (project spec section 6 requires the same core
RTL for FPGA and ASIC) and it keeps the third party surface small and
auditable.

## 2. Why inference and not vendor IP

* Inference keeps the RTL ASIC-clean: the same `gpgpu_smem` module has to
  synthesise with Yosys for the ASAP7 / Nangate45 flows.
* The Versal memory resources need no licence, so there is no licensing
  reason to prefer the vendor memory IP.
* Explicit URAM/BRAM primitives would tie the RTL to one FPGA family and
  would have to be replaced by a different wrapper for the ASIC flow.

## 3. Wrapper contract (project owned, `rtl/technology/fpga/`)

```text
gpgpu_mem #(
    parameter int unsigned DEPTH = 1024,     // words
    parameter int unsigned WIDTH = 32,       // bits per word
    parameter int unsigned NUM_PORTS = 2,    // 1 = simple, 2 = true dual port
    parameter string         MEM_KIND = "BRAM"   // BRAM | URAM
) (
    clk, rst_n,
    // port 0: write / read (synchronous read)
    we0, waddr0, wdata0, re0, raddr0, rdata0,
    // port 1 (optional):
    we1, waddr1, wdata1, re1, raddr1, rdata1
);
```

Rules for the coding style so that inference is predictable:

* Synchronous read only, one write port per port group.
* Registered outputs, no transparent read.
* No `initial` blocks inside the memory array.
* Depth/width chosen so that the array maps to an integer number of
  RAMB36/URAM tiles: 512x72 per RAMB36, 288x72 per URAM on Versal.
* Address and width parameters are overridden per instance, so the wrapper is
  reusable for the shared memory, the register file and the code memory.

## 4. Placement

* URAM is only available in SLR0 / SLR1 / SLR2 (Versal AI Core: URAM is in SLR1
  and SLR2, with the rest of the memory in SLR0).  The AVED platform already
  creates `pblock_SLR0 / SLR1 / SLR2` in `impl.xdc`; the GPU pblocks have to be
  merged with those, not replace them.
* Shared memory should be placed in the SLR that owns the SM.
* The first implementation step is a resource report per SLR (see
  `fpga/xilinx/smoke/logs/utilization.rpt` format) so that the shared memory
  budget of the SM array is known before the microarchitecture is frozen.
