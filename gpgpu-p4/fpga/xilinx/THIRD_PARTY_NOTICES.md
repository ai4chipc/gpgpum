# Third party notices - FPGA / Xilinx track

Everything listed here is **third party vendor IP or vendor tooling**.  None of
it is part of the original work of this project and none of it may be counted
as project output (project spec section 2).  This file is the FPGA track's
contribution to the project wide `THIRD_PARTY_NOTICES.md` / `IP_PROVENANCE.md`
/ `SBOM.spdx.json` that the spec requires.

## 1. Tooling (not redistributed, not part of the repository)

| Item | Version | Licence | Provenance |
|------|---------|---------|------------|
| AMD/Xilinx Vivado | 2024.1 (`v2024.1_AR000037032`, build 5076996, 2024-05-22) | proprietary, node/host licensed | `/opt/Xilinx/Vivado/2024.1` on FPGA server build-host.example.invalid |
| AMD/Xilinx Vivado | 2024.2 (also installed) | proprietary | `/opt/Xilinx/Vivado/2024.2` |
| AMD/Xilinx Vitis | 2024.1 / 2024.2 | proprietary | `/opt/Xilinx/Vitis/...` |
| FlexNet licence server (xilinxd) | 11.17.2 | host licensed | configure through XILINXD_LICENSE_FILE |
| `ami_tool` (Versal AMI, flash programming) | - | proprietary AMD | `/usr/local/bin/ami_tool` |

The recorded Vivado flow used synthesis and implementation licences for xcv80.

## 2. Platform / board IP that the FPGA phase intends to reuse

| Item | Licence | Provenance | Intended use |
|------|---------|------------|--------------|
| AMD "AVED" (Alveo Versal Example Design) platform, `amd_v80_gen5x8_24.1_20241002` | MIT style header in the platform scripts (`build_all.sh`, `create_design.tcl`) | AMD/Xilinx, `xilinx.github.io/AVED/` | platform for the GPU: PCIe Gen5 x8, NoC, 2x DDR4, PS9 |
| AMD V80 board part `xilinx.com:v80:part0:1.0` (`part0_pins.xml`, 281 pins) | proprietary AMD board files | board repository `~/V80_design/v80board_repo/boards` | pin assignments for the smoke design and the platform |
| Xilinx/AMD PCIe Gen5 x8 IP, NoC IP, DDR4 memory controller IP, `versal_cips` | licensed Xilinx/AMD IP (covered by the host licence, **not** free) | AVED platform `src/bd`, `src/iprepo` | transport and global memory for the GPU |
| Xilinx/AMD Clocking Wizard, Reset Utility | free with Vivado | Vivado IP catalogue | clock and reset generation (plan doc) |
| Xilinx primitive library (`IBUFDS`, `RAMB36`, `URAM`, ...) | part of Vivado, no separate licence, **not portable to ASIC** | Vivado unisim / versal libraries | clock buffer only (see note below) |
| `dma_ip_drivers-master` (XRT host drivers: QDMA, XDMA, XVSEC) | Apache License 2.0 | `~/V80_ENV/dma_ip_drivers-master` | source of the running `qdma_pf` kernel driver |
| `qdma_pf` kernel module (running) | Apache License 2.0 (from dma_ip_drivers) | loaded in the running kernel | DMA path for the host driver |

Note on the primitive library: `smoke_top.sv` instantiates `IBUFDS` for the
differential board clock.  This is a *primitive* of the Vivado library, not a
licensed IP block, but it is still FPGA specific.  The GPU RTL proper will
not contain any Xilinx primitive - see the memory wrapper plan.
