# IP Provenance

Status: draft v1.0 (Specification Agent). **This document is a factual inventory, not a legal
opinion.** Nothing here is a clearance, a legal conclusion, or a warranty about patent or
copyright status. The compliance agent owns the final audit; every row below marked
*to be verified* must be confirmed against the pinned artifact's own LICENSE file before any
redistribution of this repository.

## 1. Originality statement

* **All GPU RTL in this project is original.** No third-party GPU RTL is used, copied, vendored
  or linked. In particular, **no Vortex hardware RTL (`vortex/hw/**`) and no SimX simulator
  source (`vortex/sim/**`) is present in this repository or was read while producing it.**
* The upstream Vortex checkout under `third_party/` is deliberately sparse: it contains
  `docs/`, `sw/`, `ci/` and `tests/` only.
* Vortex and the other third-party projects are consumed **as specification sources and as
  software toolchain**, i.e. through their public interfaces, headers, documentation and
  compiled artifacts.
* Where a fact from a third-party source is used, the source path and line range are recorded
  in `docs/analysis/cupbop_abi_sources.md`.
* This is a clean-room-style separation of concerns, not a legal opinion about the boundaries
  between an independent implementation and the upstream design. The compliance agent must
  perform the source-provenance audit (project spec section 2, acceptance item 16).

## 2. Third-party components

Legend for *Verification*: **verified** = the license text was read in this workspace from the
checked-out file; **to verify** = the component is planned/used but its pinned artifact was
not present in this workspace, so the license must be read from that artifact before release.

### 2.1 Software toolchain (the CuPBoP-Vortex path)

| Component | Repository | Version / commit | License (SPDX) | Verification | How we use it |
|---|---|---|---|---|---|
| Vortex (software only) | `vortexgpgpu/vortex` | pinned `50cb174546ec69a3869b42b8871e932e4440511f`; also consulted master `26e042b4f41d7f66dcb0f8beaba24fdc45381889` | `Apache-2.0` | verified (`LICENSE` read in the checkout) | **Specification source only**: public headers (`vx_intrinsics.h`, `vx_spawn.h`, `vx_spawn2.h`, `vx_barrier.h`), `vx_start.S`, `vx_spawn.c`, `vxbin.py`, `VX_types.toml`, `VX_config.toml` and the runtime sources were read to derive the ISA/ABI/memory specs. No code is copied into our RTL. |
| CuPBoP_Vortex | `cupbop/CuPBoP_Vortex` | `e0f6607f18a6628af57fe97791a8367eacada781` (release *Volt v1.1*) | `Apache-2.0` | verified (`LICENSE` contains *Apache License*) | Target software stack: CUDA front end, host/device translation, runtime linking. Submodules `cupbop`, `llvm`, `pocl`, `vortex` are consumed as upstream checkouts; the pin table is recorded in `spec/abi.md` section 1.1. |
| CuPBoP | `cupbop/CuPBoP` | submodule pin `d289d365f3863dcf87ed196514ab75911a24c7c6` (branch `vortex3.0`) | `Apache-2.0` (upstream LICENSE) | to verify | CUDA-to-device translation passes used by CuPBoP_Vortex. |
| LLVM (Vortex fork) | `vortexgpgpu/llvm` | `ca6791f23d06f042741bfe3f437e894c818ea0b3` (branch `vortex_3.x`) | `Apache-2.0 WITH LLVM-exception` | verified (per-file headers) | The RISC-V backend that emits the kernels our RTL executes; also the base for our own compiler adapter. |
| LLVM (upstream) | `llvm/llvm-project` | to be pinned | `Apache-2.0 WITH LLVM-exception` | to verify | Our own compiler work (CUDA front end, Vortex target feature plumbing). |
| PoCL (Vortex fork) | `vortexgpgpu/pocl` | `5e06f2f44c94b86aac94690af0631317954321cc` (branch `vortex_3.x`) | to verify (upstream ships a LICENSE file) | to verify | OpenCL front end (out of the CUDA critical path). |
| RISC-V GNU toolchain (GCC + binutils) | `riscv-collab/riscv-gnu-toolchain` | to be pinned | `GPL-3.0-or-later WITH GCC-exception-3.1` (binutils parts `GPL-3.0-or-later WITH Bison-exception-2.2`) | to verify | Assembles the runtime library and the kernel support code; the `-march=rv64imafd -mabi=lp64d` pair is fixed by `spec/isa.md` section 6. |
| Newlib | `sourceware/newlib` | to be pinned | `BSD-3-Clause` (with `libgloss` exceptions) | to verify | C runtime used by the kernel support library (`vx_intrinsics.h` includes `newlib.h`). |

### 2.2 Verification and implementation tools

| Component | Repository | Version / commit | License (SPDX) | Verification | How we use it |
|---|---|---|---|---|---|
| Verilator | `verilator/verilator` | to be pinned | `LGPL-3.0-or-later` or `BSD-3-Clause` (dual) | to verify | RTL simulation of our original RTL. Not installed on the EDA server at the time of writing. |
| Icarus Verilog (optional) | `steveicarus/iverilog` | to be pinned | `GPL-2.0-or-later` | to verify | optional lightweight RTL simulation only. |
| Yosys | `YosysHQ/yosys` | to be pinned | `ISC` | to verify | Logic synthesis to the ASIC netlist. |
| OpenROAD | `The-OpenROAD-Project/OpenROAD` | to be pinned | `BSD-3-Clause` | to verify | Physical implementation (floorplan to GDSII). |
| OpenROAD-flow-scripts (ORFS) | `The-OpenROAD-Project/OpenROAD-flow-scripts` | to be pinned | `BSD-3-Clause` (some components `Apache-2.0`) | to verify | Reproducible RTL-to-GDSII flow; `asic/openroad/run_orfs.sh` already exists in this repository. |
| OpenTimer / OpenSTA | `The-OpenROAD-Project/OpenSTA` | to be pinned | `BSD-3-Clause` | to verify | Static timing analysis inside the ORFS flow. |

### 2.3 FPGA vendor tools and IP

| Component | Vendor | Version | License | Verification | How we use it |
|---|---|---|---|---|---|
| Vivado / Vitis | AMD (Xilinx) | to be pinned | proprietary AMD EULA | to verify | FPGA synthesis, place and route, bitstream generation. |
| AMD vendor IP (PCIe, DDR, BRAM/URAM controller, clocking) | AMD (Xilinx) | to be pinned | proprietary AMD EULA | to verify | Board-level bring-up only; **not** used inside the GPU core. |
| Component notices | AMD (Xilinx) | — | — | — | A component-level notice file already exists at `fpga/xilinx/THIRD_PARTY_NOTICES.md` and is maintained by the FPGA workstream. |

### 2.4 SDKs, reference material and models

| Component | Vendor | Version | License | Verification | How we use it |
|---|---|---|---|---|---|
| CUDA headers / CUDA Toolkit | NVIDIA | to be pinned | proprietary NVIDIA CUDA Toolkit EULA (redistribution restricted) | to verify | Only the **API headers** for the CUDA-compatible runtime interface (`cudaMalloc`, kernel launch syntax, `__shared__`, `__syncthreads`, warp primitives). No NVIDIA GPU binary is executed, and no NVIDIA driver/runtime library is linked into the shipped GPU stack. |
| ASAP7 PDK | ASAP7 consortium / academia | to be pinned | academic/research terms - to verify | to verify | Predictive PPA evaluation only; explicitly **not** a commercial 7 nm sign-off claim (project spec section 12). |
| SkyWater sky130 PDK | SkyWater / community | to be pinned | `Apache-2.0` (as packaged by the skywater-pdk repo) - to verify | to verify | Optional open PDK target for the ASIC flow. |
| Nangate45 PDK | NanGate / academia | to be pinned | free academic license - to verify | to verify | Open PDK target for the ASIC flow. |
| RISC-V ISA manuals | RISC-V International | ratified versions | free to read | verified | Normative reference for RV64I/M/A/F/D, Zicsr, Zifencei semantics. |

## 3. Items deliberately **not** used

| Item | Reason |
|---|---|
| Vortex GPU RTL (`vortex/hw/**`) | excluded by the clean-room rule; our RTL is original |
| Vortex SimX simulator source (`vortex/sim/**`) | excluded by the clean-room rule |
| Any NVIDIA GPU or CUDA execution backend | project spec section 3 forbids depending on an NVIDIA GPU to execute CUDA kernels |
| Any other third-party GPU RTL (any vendor) | project spec section 2 |

## 4. Maintenance rules

1. Every entry in section 2 must carry a **pinned commit/version** before the first release.
2. The `licenses/` directory must contain a verbatim copy of each component's LICENSE file
   (the project spec requires `licenses/` to exist; it is created by the compliance workstream).
3. `THIRD_PARTY_NOTICES.md` must list every component whose code is actually redistributed with
   this repository, with its attribution text.
4. `SBOM.spdx.json` must be generated from the same table (project spec section 2).
5. The originality audit (`scripts/audit_ip.sh`, project spec section 24) must verify that no
   file under `rtl/` matches any Vortex RTL file.

## 5. Facts that are still open

| ID | Open item | Owner |
|---|---|---|
| OQ-IP-1 | The PoCL, upstream LLVM and RISC-V GNU toolchain pins are not fixed yet | toolchain workstream |
| OQ-IP-2 | The exact PDK licensing terms for ASAP7 / sky130 / Nangate45 have not been read | compliance agent |
| OQ-IP-3 | The AMD/Xilinx EULA terms for the FPGA flow and vendor IP have not been read | compliance agent / FPGA workstream |
| OQ-IP-4 | The CUDA headers redistribution terms have not been read | compliance agent |
