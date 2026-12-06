# Clock and Reset Plan (Alveo V80 / Versal AI Core)

Status of this document: **plan** (工程准备完成 / project-prepared).  No GPU RTL
exists yet; the clock sources below were read off the vendor AVED platform and
the AMD V80 board part on the FPGA server.

## 1. Clock sources available on this board

| Source | Where | Frequency | Evidence |
|--------|-------|-----------|----------|
| DDR4 system clock 0 (differential) | `ddr4_c0_sysclk_p/n` = BY9 / BY8, LVDS15 | 200 MHz | AMD V80 board part 1.0 `part0_pins.xml`; AVED sets `MC_INPUTCLK0_PERIOD = 5000` ps |
| DDR4 system clock 1 (differential) | `ddr4_c1_sysclk_p/n` = CB15 / CB16, LVDS15 | 200 MHz | same |
| PS9 (CIPS) reference clock | MIO / PMC pin | 33.333333 MHz | AVED `create_bd_design.tcl`: `PMC_REF_CLK_FREQMHZ {33.333333}` |
| Clocking Wizard outputs (PL) | internal | 100 MHz and 500 MHz | AVED: `CLKOUT_REQUESTED_OUT_FREQUENCY {100,500}` |
| GT reference clocks (QSFP / MCIO) | `qsfp*_322mhz_clk_p`, `mcio*_100mhz_clk_p` | 322 MHz / 100 MHz | AVED `impl.pins.xdc` |

## 2. Clock plan for the GPU

Three domains, all derived from the 200 MHz board clock (or from the PS clock
tree) so that no PLL is owned by us:

1. **`clk_cfg` (100 MHz)** - command / status register block, work queue
   descriptors, interrupt status.  Sits in SLR0 next to the PCIe management
   logic, exactly where AVED places `top_i/clock_reset` and the PCIe
   management shell (see AVED `impl.xdc`, pblock `pblock_SLR0`).
2. **`clk_core` (500 MHz)** - SM datapath, scheduler, register file.  Target
   SLR1/SLR2 with pblocks, mirroring the AVED `pblock_SLR1` / `pblock_SLR2`
   structure so that the NoC-attached HBM/DDR traffic stays local.
3. **`clk_mem` (200 MHz)** - local memory / shared memory interfaces.

All three are produced by the platform Clocking Wizard (vendor IP).  The GPU
RTL itself must not instantiate a clock primitive: it takes `clk`/`rst_n` as
ports.  That keeps the RTL portable to the ASIC flow (Yosys) unchanged.

## 3. Reset plan

| Reset | Source | Scope |
|-------|--------|-------|
| `rst_n` (peripheral) | PS9 `peripheral_aresetn` / platform reset | whole design |
| PCIe hot reset | PCIe FLR + DMA reset detection | re-loads the PDI (see below) |
| Local soft reset | register bit in the command block | GPU core only, not the platform |

* AVED re-wires the DMA reset detection signal to `PMCPLIRQ[4]` so that a PCIe
  hot reset triggers a **full PDI reload** (AVED `place.pre.tcl`).  Reuse this:
  it is what makes a board level test recoverable without a host reboot.
* Every reset that crosses a clock domain is released synchronously:
  `always_ff @(posedge clk) rst_sync <= rst_sync[1:0] & {2{rst_in}};`
* The smoke design has no external reset pin (the V80 board part does not
  expose one), so it uses a counter based power-on reset (`smoke_top.sv`).
  This is a bring-up artefact only - the real platform uses the PS reset.

## 4. Clock domain crossing rules for the GPU

* All host visible registers are written and read in `clk_cfg` only.
* Kernel completion is signalled with an **interrupt**, never with a polled
  register write.  (The previous work on this machine documented the same
  pitfall: `mmio_control_new.py` needs the interrupt path, a plain MMIO write
  can miss the `kernel_done` pulse.)
* Work queue entries are written with a release fence before the doorbell
  register is written.
* Any signal crossing `clk_cfg` -> `clk_core` uses a 2 flip-flop synchroniser
  and is then re-synchronised to the destination clock domain.
