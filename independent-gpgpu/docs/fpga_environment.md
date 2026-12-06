# FPGA environment - verified facts

These FPGA bring-up results were recorded on 2026-12-04. See section 9 for reproduction commands.

## 1. Machine

| Item | Value |
|------|-------|
| OS | Ubuntu 22.04, kernel 5.15.0-161 |
| CPU / RAM | 96 cores, 125 GB |
| Disks | `/home` 7.3 TB (3.0 TB free), `/` 1.8 TB NVMe (370 GB free) |
| Vivado | 2024.1 (`v2024.1_AR000037032`, SW build 5076996, 2024-05-22) and 2024.2, under `/opt/Xilinx/Vivado/<ver>` - **not on PATH** |
| Vitis | 2024.1 and 2024.2, under `/opt/Xilinx/Vitis/<ver>` |
| Docker | client 29.1.5 present, **daemon unreachable**: `permission denied while trying to connect to the docker API at unix:///var/run/docker.sock` |

## 2. Vivado licensing

Configure licensing for the local installation through XILINXD_LICENSE_FILE. The recorded flow checked out synthesis and implementation features for xcv80.

## 3. Measured flow times (bring-up design, Vivado 2024.1)

| Step | Wall clock |
|------|------------|
| trivial non-project synthesis (4 bit counter) | 39 s |
| full project: synthesis + place + route + device image | **727 s** (12 min 7 s), `-jobs 16` |
| of which `write_device_image` | 198 s elapsed |
| xsim functional check of the AXI-Lite register block (`smoke/sim.sh`) | 9 s, result `SMOKE_TB_PASS` |

## 4. Board situation

### 4.1 What is on the PCI bus

```text
15:00.0 Processing accelerators: Xilinx Corporation Device 50b4   (10ee:50b4)
15:00.1 Processing accelerators: Xilinx Corporation Device 50b5   (10ee:50b5)
```

This is the Alveo V80 (Versal AI Core) board.

### 4.2 XRT is **not** installed

| Item | State |
|------|-------|
| `xbutil`, `xbmgmt` | **absent** (not on PATH, no `/opt/Xilinx/xrt`) |
| `xclbinutil` | present: `/opt/Xilinx/Vitis/2024.1/bin/xclbinutil` (and 2024.2) |
| `/dev/xocl*` | **absent** |
| `lsmod \| grep xocl` | **absent** |
| `qdma_pf` kernel module | **loaded** (`lsmod`), sysfs tree at `/sys/bus/pci/devices/0000:15:00.1/qdma/` |
| `/dev/qdma15001-MM-0` | **present** (character device, QDMA MM queue) |

Consequence: the classic XRT flow (`xbutil program`, xclbin loading) cannot be
used here.  The path that demonstrably worked on this machine before is the
AMD Versal AMI flow:

```text
sudo ami_tool cfgmem_program -d 15:00.0 -t primary -i <design>.pdi -p 0   # flash the card
reboot the host                                                          # the card boots the PDI
```

(documented in `~/V80_design/readme.txt`, items 7-8).  MMIO is done by mmapping
the PCIe BAR through `/dev/mem` (needs root, see `mmio_control_new.py`), bulk
transfers through the QDMA character device (`qdma_test_mt.py`).

### 4.3 Platform and board files

| Item | Path | Notes |
|------|------|-------|
| AMD AVED platform | `~/V80_design/AVED-amd_v80_gen5x8_24.1_20241002` | PCIe Gen5 x8 + NoC + 2x DDR4 + PS9, MIT style header in the scripts |
| V80 board part | `~/V80_design/v80board_repo/boards/Xilinx/v80/1.0` | `xilinx.com:v80:part0:1.0`, 281 pins, **only CIPS and NoC enabled** |
| Board part in Vivado | **not installed** in `/opt/Xilinx/Vivado/2024.1/data/parts` | it lives in the board repository above and has to be registered with `set_param board.repoPaths` |
| Board DDR4 system clocks | `ddr4_c0_sysclk_p/n` = BY9/BY8, `ddr4_c1_sysclk_p/n` = CB15/CB16, LVDS15, 200 MHz | AVED: `MC_INPUTCLK0_PERIOD = 5000` ps |
| `dma_ip_drivers-master` | `~/V80_ENV/dma_ip_drivers-master` | XRT host driver sources (QDMA, XDMA, XVSEC), Apache 2.0 |
| `ami_tool` | `/usr/local/bin/ami_tool` | AMD Versal AMI, flash programming |
| Prior board work | `~/V80_design/p2*_board_*`, `p34_board_20261201` | the card has been programmed before, through the AMI/flash path |

### 4.4 Board level verification of *our* design

**Feasible in principle, blocked in practice.**  What is ready:

* the card is visible and its QDMA driver is loaded with a usable character
  device,
* the flash programming tool (`ami_tool`) is installed,
* our flow produces a Versal device image (`.pdi`) for the target device.

What is missing / needs a decision:

1. **A PDI for the GPU design** - blocked until the GPU RTL exists.
2. **Explicit approval from the lead to flash the card.**  Flashing is
   `sudo ami_tool cfgmem_program ...` on a shared board and requires a host
   reboot; it affects other people's work on this machine.  It was **not** done.
3. The four mandatory board tests (Vector Addition, Reduction, Shared Memory,
   GEMM) and their host programs - they belong to the software track.

## 5. What was actually achieved

| Spec level | Result |
|------------|--------|
| 工程准备完成 / project prepared | **achieved** | `fpga/xilinx/` scaffolding, parameterised flow, plans, vendor IP record |
| 综合通过 / synthesis passed | **achieved** | `synth_1` finished, 0 errors, licence obtained for device `xcv80` |
| 布局布线通过 / place & route passed | **achieved** | `place_design`, `phys_opt_design`, `route_design` completed; DRC 0 errors |
| Bitstream 生成 / device image generated | **achieved** | `smoke_platform_top.pdi` (3.8 MB) produced by `write_device_image` / bootgen |
| 实体板卡验证 / board verified | **not achieved** | the card was never programmed; no approval was given and no GPU PDI exists |

The design that was built is the bring-up design in `fpga/xilinx/smoke/` (our own
AXI-Lite register block, host stub and inferred RAM on a Versal CIPS platform).
It is **not** the GPU.

## 6. Bring-up design results

See `fpga/xilinx/smoke/logs/` for the raw evidence.

| Metric | Value |
|--------|-------|
| Part | `xcv80-lsva4737-2MHP-e-S` (speed file -2MHP, production 2.03) |
| Clocks | `clk_pl_0` 100.000 MHz (10.000 ns, used by the design), `clk_pl_1` 33.333 MHz, `clk_pl_2` 250.000 MHz - all generated by the PS |
| Device image | `smoke_platform_top.pdi`, 3 807 616 bytes (`write_device_image` + bootgen: "Bitgen Completed Successfully") |
| Hardware platform | `smoke_platform_top.xsa`, 2 818 286 bytes |
| DRC | 0 errors (1 methodology warning: `AVAL-344 Design_needs_USER_RAM_AVERAGE_ACTIVITY_set`) |
| Timing | **WNS +8.091 ns, TNS 0.000 ns** on `clk_pl_0` (100 MHz), 88 endpoints, 0 failing; WHS +0.105 ns, THS 0.000 ns; WPWS +3.571 ns.  "All user specified timing constraints are met." |
| CLB LUTs | 60 |
| CLB Registers | 56 |
| Block RAM Tile | 0.5 (one RAMB18) - the inferred RAM of the bring-up design mapped to a real block RAM, exactly what the memory wrapper plan requires |
| URAM | 0 |
| DSP | 0 |
| Bonded IOB | 0 (the design drives no board pin) |
| Build time | 727 s wall clock, `-jobs 16` |

## 7. Vendor IP that the FPGA phase intends to reuse

Full record with licences and provenance: `fpga/xilinx/THIRD_PARTY_NOTICES.md`.

* AMD/Xilinx Vivado / Vitis / AMI tool - proprietary, host licensed, not
  redistributed.
* AMD **AVED** platform (`amd_v80_gen5x8_24.1`) - MIT style header, used as the
  platform layer for the GPU.
* AMD **versal_cips** IP - licensed Xilinx/AMD IP.  Its configuration string is
  reproduced in `fpga/xilinx/smoke/bd/versal_cips_config.tcl` (marked as vendor
  configuration).
* AMD V80 board part and board pin file - proprietary board files.
* Xilinx/AMD PCIe Gen5 x8, NoC, DDR4 controller IP - to be used with the real
  platform.
* `dma_ip_drivers-master` / `qdma_pf` - Apache 2.0, source of the running
  kernel driver.

None of this is original work of the project and none of it may be counted as
project output.

## 8. Risks and open points

* The **PL clock of the real platform** has to be planned (100 MHz `clk_pl_0`
  for the control path, a clock wizard output for the SM datapath); see
  `fpga/xilinx/plan/clock_reset_plan.md`.
* The `keep` / `dont_touch` mechanism is a bring-up artefact.  The real design
  must be observable (status registers read over PCIe) so that the optimiser
  cannot delete it.
* The board part in the machine has **no user LED**, so a board test that only
  toggles an LED is not possible; the status has to be read over PCIe.
* Docker is unusable on this machine (no socket permission), so the
  reproducibility requirement of the spec has to be met with the plain Vivado
  installation plus the pinned configuration files.
* Two different Vivado releases are installed; the flow pins 2024.1 (the one
  the AVED platform was generated with).

## 9. How to reproduce

```bash
# environment
source fpga/xilinx/scripts/vivado_env.sh 2024.1

# bring-up design: synthesis + implementation + device image
fpga/xilinx/smoke/build.sh bitstream

# functional check of the register block
fpga/xilinx/smoke/sim.sh
```
