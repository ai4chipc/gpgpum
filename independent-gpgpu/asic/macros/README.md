# Memory macros

Project spec section 7 requires a unified memory wrapper hierarchy:

```text
gpu_sram_1rw
gpu_sram_1r1w
gpu_sram_2rw
gpu_regfile
gpu_cache_data
gpu_cache_tag
```

This directory holds the canonical wrapper and the procedure that maps a
wrapper to a platform SRAM macro.

## What the available platforms ship

The ORFS image contains **FakeRAM** macros, not foundry SRAM compilers.

| platform  | liberty / LEF                              | geometry | size (um)     | area (um2) | GDS |
|-----------|-------------------------------------------|----------|---------------|------------|-----|
| nangate45 | `lib/fakeram45_*.lib`, `lef/fakeram45_*.lef` | 64 x 32 | 20.14 x 61.60 | 1240.624   | no  |
| asap7     | `lib/NLDM/fakeram7_*.lib`, `lef/fakeram7_*.lef` | 256 x 32 | 8.36 x 42.00 | 343.985  | no  |

Nangate45 ships 22 FakeRAM flavours (`fakeram45_32x32` ... `fakeram45_2048x39`)
and ASAP7 ships several (`fakeram7_64x28`, `fakeram7_256x32`, `fakeram7_256x256`,
... plus `fakeregfile_*` register file flavours).  The generator configuration
is `flow/platforms/nangate45/fakeram.cfg` and `flow/platforms/asap7/ram/cva6.cfg`;
the generator itself is `bsg_fakeram`
(<https://github.com/bespoke-silicon-group/bsg_fakeram>, nangate45 branch of the
`AcKoucher` fork), which is **not** part of the container image.  The
pre-generated `.lib` and `.lef` files are the only parts that are available
offline.

## FakeRAM is a modelling device, not a real macro

This has to be stated explicitly, because spec section 7 forbids passing
FakeRAM results off as real SRAM results:

* FakeRAM has **no GDS view**.  The platform configurations therefore set
  `GDS_ALLOW_EMPTY ?= fakeram.*`, and the final GDSII contains an **empty
  cell** for the macro.  The GDS is not a manufacturable database.
* The area is a CACTI based estimate for the given technology, not a
  characterised macro area.
* The timing arcs come from a generated liberty model, not from a foundry
  characterisation of a silicon macro.
* FakeRAM 2.0 macros have a single address port, so only 1RW arrays can be
  built from the shipped flavours.  A 1R1W or 2RW array needs a macro with two
  address ports, which the shipped library does not provide.

Any PPA number that includes a FakeRAM macro is therefore an **early
exploration estimate** and has to be labelled as such.  A flow that targets a
real SRAM has to replace the FakeRAM views with the foundry deliverable:

```text
memory.lib   liberty view of the macro
memory.lef   abstract view of the macro
memory.gds   layout view of the macro
memory.v     simulation model of the macro
```

## Mapping a wrapper to a macro

Three things have to line up, and nothing else is needed.

1. **The wrapper instantiates the macro by module name.**  The macro is not
   inferred from a behavioural array, it is a module instance:

   ```systemverilog
   `ifdef GPGPU_SRAM_MACRO
     `GPGPU_SRAM_MACRO u_sram (
       .clk(clk), .ce_in(ce), .we_in(we),
       .addr_in(addr), .wd_in(wdata), .rd_out(rdata)
     );
   `endif
   ```

   `GPGPU_SRAM_MACRO` is a preprocessor symbol whose value is the macro
   module name, for example `-DGPGPU_SRAM_MACRO=fakeram45_64x32`.

2. **The macro liberty is listed in `ADDITIONAL_LIBS`.**  Yosys reads the
   liberty, which turns the macro into a black box; the slang frontend is
   told about it as well, so that the RTL does not re-implement it:

   ```make
   export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_64x32.lib
   export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_64x32.lef
   export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram45_64x32
   export VERILOG_DEFINES += -DGPGPU_SRAM_WRITE_MASK
   ```

   ORFS does this automatically for the slang frontend: every cell name in
   `ADDITIONAL_LIBS` is passed to slang as `--blackboxed-module`.

3. **The geometry matches.**  The wrapper `DEPTH` and `WIDTH` parameters
   have to match the macro, otherwise the address or data bus of the instance
   does not match the liberty view and the link fails.

The result is a netlist in which the memory is a single macro instance, and
the macro area is part of the total design area (it is not a zero area
black box).

### Verified example

`asic/smoke/` uses exactly this mechanism:

```make
# nangate45
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_64x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_64x32.lef
export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram45_64x32
export VERILOG_DEFINES += -DGPGPU_SRAM_WRITE_MASK
export VERILOG_TOP_PARAMS = RAM_DEPTH 64 RAM_WIDTH 32 DATA_WIDTH 32
```

```make
# asap7
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/NLDM/fakeram7_256x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram7_256x32.lef
export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram7_256x32
export VERILOG_TOP_PARAMS = RAM_DEPTH 256 RAM_WIDTH 32 DATA_WIDTH 32
```

## Port flavours still to be built

The shipped FakeRAM flavours only cover 1RW.  The remaining wrappers of spec
section 7 need the following, which is not available offline today:

| wrapper        | required macro property            | status                          |
|----------------|------------------------------------|---------------------------------|
| `gpu_sram_1rw` | one read/write port                | available (FakeRAM)             |
| `gpu_sram_1r1w`| separate read and write ports      | needs a 2 port FakeRAM flavour  |
| `gpu_sram_2rw` | two read/write ports              | needs a 2 port FakeRAM flavour  |
| `gpu_regfile`  | multi read port register file      | `fakeregfile_*` exists for ASAP7 |
| `gpu_cache_data` / `gpu_cache_tag` | 1RW per bank          | build on top of `gpu_sram_1rw`  |

The `bsg_fakeram` generator can produce 1r1w and 2rw flavours, but it has to
be built and run to obtain the missing `.lib` and `.lef` files.
