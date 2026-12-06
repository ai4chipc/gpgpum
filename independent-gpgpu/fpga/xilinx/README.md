# FPGA / Xilinx track (Alveo V80, Versal AI Core)

Everything in this directory is the **FPGA environment and flow scaffolding** of
the independent CUDA-compatible GPGPU project.  It contains no GPU RTL - the GPU
core is written by the hardware track and will be attached to this flow.

Target device: **AMD/Xilinx Alveo V80**, `xcv80-lsva4737-2MHP-e-S` (Versal AI Core
VC1902).  All facts below were verified on the FPGA server
`build-host.example.invalid` on 2026-12-04; the full evidence is in
[`docs/fpga_environment.md`](../../docs/fpga_environment.md).

## 1. Status

| Level (project spec section 11) | State | Evidence |
|--------------------------------|-------|----------|
| 工程准备完成 / project prepared | **done** | this directory, `fpga/xilinx/scripts/build.sh` |
| 综合通过 / synthesis passed | **done** | `smoke/logs/vivado_bitstream.log` (`synth_1 finished`, 0 errors) |
| 布局布线通过 / place & route passed | **done** | same log, `place_design` / `route_design` / DRC 0 errors |
| Bitstream 生成 / device image generated | **done** | `smoke/build/smoke_platform_top.pdi` (Versal device image) |
| 实体板卡验证 / board verified | **not done** | blocked: needs the GPU PDI and **lead approval** to flash the shared card |
| functional check of the register block (xsim) | **done** | `smoke/logs/sim.log` -> `SMOKE_TB_PASS` |

## 2. Layout

```text
fpga/xilinx/
  README.md                  this file
  THIRD_PARTY_NOTICES.md     vendor IP, licences, provenance
  config/
    v80_smoke.tcl            configuration of the bring-up design
    v80_platform.tcl         TEMPLATE for the real GPU platform (not runnable yet)
  constraints/
    v80_smoke.xdc            constraints template (board clock pins of the V80)
  plan/
    clock_reset_plan.md      clock domains, reset strategy, CDC rules
    memory_wrapper_plan.md   BRAM / URAM inference policy for the GPU memories
    host_driver_plan.md      how the runtime talks to the card
  scripts/
    vivado_env.sh            locate Vivado, set up the licence environment
    vivado_flow.tcl          parameterised synth / impl / device image flow
    build.sh                 command line driver
  smoke/
    rtl/                     original bring-up RTL (AXI-Lite register block, stub, RAM)
    bd/                      block design: Versal CIPS + our core
    build.sh                 build script for the bring-up design
    sim.sh                   xsim functional check of the register block
    logs/                    logs of the runs that were actually executed
```

## 3. How to build

On the FPGA server:

```bash
# 1. bring-up design (synthesis + implementation + device image)
fpga/xilinx/smoke/build.sh bitstream

# 2. only synthesis / only implementation
fpga/xilinx/scripts/build.sh --config fpga/xilinx/config/v80_smoke.tcl --stage synth
fpga/xilinx/scripts/build.sh --config fpga/xilinx/config/v80_smoke.tcl --stage impl

# 3. functional check of the register block (xsim)
fpga/xilinx/smoke/sim.sh
```

The project level entry point that project spec section 24 asks for
(`./scripts/build_fpga.sh`) is owned outside this directory; it should call
`fpga/xilinx/scripts/build.sh` with `fpga/xilinx/config/v80_platform.tcl` once the
GPU RTL exists.

## 4. The one thing to know before building on Versal

**A Versal design must contain a CIPS IP instance.**  Without it the PL does not
exist and implementation fails with:

```text
CRITICAL WARNING: [DRC CIPS-1] Versal designs must contain a CIPS IP in the netlist hierarchy
ERROR: [Place 30-494] The design is empty
```

Two more traps that cost real time and are encoded in the flow now:

1. **The CIPS IP only exposes its ports in batch mode when
   `CONFIG.PS_PMC_CONFIG_APPLIED {1}` is set.**  Without it Vivado silently
   creates a port-less stub cell (the cell looks fine in the report, it just has
   no pins).  `smoke/bd/versal_cips_config.tcl` sets it.
2. **The generated wrapper is named `<block_design_name>_wrapper`**, not
   `top_wrapper`; the RTL top level instantiates `smoke_bd_wrapper`.

## 5. Bring-up design

`smoke/` is a deliberately small, original design that exercises the parts of
the flow the GPU will need:

* an AXI4-Lite slave with a register map (CTRL / STATUS / COUNT / HEARTBEAT) -
  the skeleton of the GPU command and status block,
* a small AXI-Lite host stub so that the design is self contained,
* an inferred block RAM, to prove that the project owned memory wrapper style
  maps to a real RAM primitive on this device,
* a Versal CIPS block design, because the PL needs a PS.

It deliberately uses **no board pin**: the V80 board part that is installed on
the machine exposes no user LED, and the clock comes from the PS (`clk_pl_0`,
100 MHz).  Because nothing is observable off chip, the optimiser deletes the
logic, so the core instance carries `dont_touch` and the flow installs an
`opt_design` hook that marks the project owned cells (see
`DONT_TOUCH_FILTER` in the configuration).
