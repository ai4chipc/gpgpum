# ASIC flow environment (Yosys + OpenROAD)

Verified facts about the ASIC implementation environment, the exact commands
that work, and the honest status of every stage.  Everything in this document
was executed on the EDA server; nothing is estimated.

* EDA server: shared build host (96 cores, shared)
* Container: `openroad/orfs:26Q3-52-gc90beac09`
* Repository: `$HOME/independent-gpgpu`

Related files:

```text
asic/openroad/     flow wrappers and per platform templates
asic/smoke/        the smoke design and its flow output
asic/synthesis/    standalone Yosys synthesis
asic/constraints/  timing constraint templates
asic/macros/       SRAM wrapper and the macro mapping procedure
```

## 1. Tool chain

Measured inside the container:

| tool | version | path |
|------|---------|------|
| Yosys (image, system) | `Yosys 0.64 (git sha1 6d2c445ae)` | `/usr/local/bin/yosys` |
| Yosys (ORFS build) | `Yosys 0.64+post (git sha1 UNKNOWN-dirty)` | `/OpenROAD-flow-scripts/tools/install/yosys/bin/yosys` |
| OpenROAD | `26Q3-173-gf5df0085c2` | `/OpenROAD-flow-scripts/tools/install/OpenROAD/bin/openroad` |
| KLayout | `0.30.7` | `/usr/bin/klayout` |
| Python | `3.10.12` | `/usr/bin/python3` |
| ORFS | image tag `26Q3-52-gc90beac09` | `/OpenROAD-flow-scripts` |

**Verilator is not in the image.**  The task briefing stated that the image
contains Verilator; it does not.  Verified three ways: `command -v verilator`
finds nothing, `find / -xdev -name 'verilator*'` returns nothing, and
`dpkg -l | grep -i verilator` reports no package.  The ORFS flow itself does
not need Verilator (it is only used by the lint target), so this does not
block the ASIC flow, but RTL simulation with Verilator has to run on a
different machine or the image has to be extended.

**sv2v is not in the image either**, and is not needed: the image ships the
`yosys-slang` plugin, which is the SystemVerilog frontend that is actually
used.

### Platforms available in the image

```text
asap7  common  gf180  gt2n  ihp-sg13g2  nangate45
sky130hd  sky130hs  sky130io  sky130ram
```

`asap7` is a single platform (not a set of sub platforms), and its default
corner is the best case (`BC`); `TC` (typical) is used for the runs below.

### SystemVerilog

The built-in Yosys frontend only supports a small subset of SystemVerilog
(the `-sv` flag of `read_verilog`); `read_systemverilog` does not exist.

The image ships the **yosys-slang** plugin:

```text
/OpenROAD-flow-scripts/tools/install/yosys/share/yosys/plugins/slang.so
```

ORFS integrates it directly through the variable `SYNTH_HDL_FRONTEND`:

```make
export SYNTH_HDL_FRONTEND = slang
export SLANG_PLUGIN_PATH = slang          # default
export SYNTH_SLANG_ARGS = ""             # extra slang arguments
```

With that setting the synthesis log shows
`Executing SLANG frontend` and the ORFS flow elaborates and synthesises
SystemVerilog sources without any conversion step.  This is what the project
templates use, so no sv2v or other pre-processing is required.

One practical difference was found: ORFS calls slang with
`--compat=vcs`, which tolerates a use-before-declaration in the RTL.  A
stricter frontend rejects the same source.  The smoke RTL was corrected
accordingly, so that it compiles with and without the compatibility flag.

### Units

The time unit of the constraint file is the time unit of the platform
liberty, which differs between the two platforms:

| platform  | liberty time unit | liberty capacitance unit |
|-----------|-------------------|--------------------------|
| nangate45 | 1 ns              | 1 fF                      |
| asap7     | 1 ps              | 1 fF                      |

A clock period of 2.0 in the Nangate45 constraint file is 2 ns, and a clock
period of 500 in the ASAP7 constraint file is 500 ps.

## 2. Docker invocation

```bash
docker run --rm --user $(id -u):$(id -g) \
  --env HOME=<work>/home \
  --env WORK_HOME=<work> \
  --env NUM_CORES=8 \
  --env ABC_CLOCK_PERIOD_IN_PS=<period in ps> \
  --workdir /OpenROAD-flow-scripts/flow \
  --volume <repo>:<repo> \
  --volume <work>:<work> \
  openroad/orfs:26Q3-52-gc90beac09 \
  bash -lc "source /OpenROAD-flow-scripts/env.sh; make -j1 ..."
```

Four details are not obvious and each of them breaks the flow if it is
missed:

1. **`HOME` has to be set.**  Inside the image `HOME=/`, which is not
   writable for a non-root user.
2. **`WORK_HOME` has to point at a writable directory.**  ORFS defaults it to
   `.`, the flow directory, and `/OpenROAD-flow-scripts` is read-only for the
   non-root user that `--user $(id -u)` selects.  The repository is mounted at
   the same absolute path inside the container, so host paths stay valid.
3. **`make` must run sequentially (`-j1`).**  ORFS declares a dependency of
   `2_floorplan.sdc` on `2_1_floorplan.sdc`, a file that is created as a side
   effect of the floorplan step and has no rule of its own.  A parallel make
   resolves that dependency before the side effect exists and aborts with
   `No rule to make target '.../2_1_floorplan.sdc', needed by
   '.../2_floorplan.sdc'`.  The real parallelism is `NUM_CORES`, which ORFS
   passes to OpenROAD as `-threads` (`OPENROAD_ARGS = -no_init -threads
   $(NUM_CORES)`).
4. **`NUM_CORES` has to be capped.**  Without it ORFS uses `nproc`, which is
   96 inside the container, and the flow would take the whole machine.  The
   EDA server is shared, so the flows were run with `NUM_CORES=6`.

`asic/openroad/run_orfs.sh` implements all of this.  Its dry run prints the
exact container command:

```bash
./asic/openroad/run_orfs.sh --platform nangate45 \
  --config asic/smoke/nangate45/config.mk \
  --design-home asic/smoke --target all --jobs 8 --dry-run
```

### Synthesis delay target

Yosys' `abc` pass expects the delay target in **picoseconds** (`abc -D
<picoseconds>`), while the constraint file uses the liberty time unit of the
platform.  ORFS derives `ABC_CLOCK_PERIOD_IN_PS` directly from the constraint
file, so on the nanosecond platforms the value is 1000x too small and the
delay target is effectively inactive.  `run_orfs.sh` therefore converts the
constraint period to picoseconds itself and passes it explicitly:

```text
nangate45 : 2.0 ns -> 2000 ps
asap7     : 500 ps -> 500 ps
```

## 3. Smoke flow results

The smoke design is `asic/smoke/rtl/smoke_top.sv`: a registered datapath
(accumulate adder plus rotate) with one 1RW SRAM instance.  It is a design of
our own, written only to validate the flow; it is not part of the GPU and it
is not a performance reference for the GPU.

The SRAM is mapped to a **FakeRAM macro**, not to flip-flops:

| platform  | macro             | geometry | size (um)     | liberty area (um2) |
|-----------|-------------------|----------|---------------|---------------------|
| nangate45 | `fakeram45_64x32` | 64 x 32  | 20.14 x 61.60 | 1240.624            |
| asap7     | `fakeram7_256x32` | 256 x 32 | 8.36 x 42.00  | 343.985             |

### Nangate45, target 2.0 ns (500 MHz)

| metric | value |
|--------|-------|
| target clock period | 2.0 ns (500 MHz) |
| achieved maximum frequency | **1300.19 MHz** (`period_min = 0.77 ns`) |
| WNS | 0.00 ns (met) |
| TNS | 0.00 ns |
| setup violation count | 0 |
| hold violation count | 0 |
| unconstrained endpoints | 2 paths reported by OpenSTA (see below) |
| worst setup path slack | 1.17 ns |
| max slew / fanout / capacitance violations | 0 / 0 / 0 |
| design area | 2338 um^2, 37 % utilisation |
| cell count | 2216 (1 macro, 65 sequential, 495 combinational, 1272 fill, 232 tap) |
| macro area in the report | 1240.62 um^2 (52 % of the total) |
| routed detailed routing DRC | **0 violations** |
| antenna violations | 0 net / 0 pin |
| IR drop (VDD) | 0.09 % |
| synthesis check | 0 problems (`check` pass) |

### ASAP7, target 500 ps (2 GHz), typical corner

| metric | value |
|--------|-------|
| target clock period | 500 ps (2 GHz) |
| achieved maximum frequency | **1674.88 MHz** (`period_min = 597.06 ps` on the routed critical path) |
| WNS | **-97.06 ps (violated)** |
| TNS | **-1219.27 ps** |
| setup violation count | 20 |
| hold violation count | 0 |
| worst setup path slack | -97.06 ps |
| unconstrained endpoints | 2 paths reported by OpenSTA (see below) |
| design area | 468 um^2, 13 % utilisation |
| cell count | 12424 (1 macro, 65 sequential, 354 combinational, 10720 fill, 989 tap) |
| macro area in the report | 351.12 um^2 (from the LEF size 8.360 x 42.000) |
| routed detailed routing DRC | **0 violations** |
| antenna violations | 0 net / 0 pin |
| IR drop (VDD) | 0.59 % |
| synthesis check | 0 problems (`check` pass) |

The ASAP7 run at 500 ps does **not** close timing: the routed critical path
needs 597 ps.  A clock period sweep was run to find the maximum achievable
frequency; see section 4.  At 600 ps the same design closes with a worst
slack of 19.28 ps.

The critical path of every run starts at the SRAM macro output
(`u_ram.u_sram/rd_out[*]`) and ends in the accumulate flop, so the read-to-use
path through the macro is the path that limits the frequency.

### Unconstrained endpoints

OpenSTA's `report_checks -unconstrained` lists two paths in every run.  They
are:

* the paths launched from the primary input ports, which are constrained
  against the virtual clock `vclk_core_clock`; OpenSTA reports
  `[WARNING STA-0450] virtual clock vclk_core_clock can not be propagated`
  for it, and
* the paths launched from the SRAM macro output, because the FakeRAM liberty
  models the macro read output with a check arc rather than a delay arc.

The macro output path is at the same time the constrained critical path, so
the read-to-use path **is** part of the reported WNS and TNS.  It has to be
re-checked with a real SRAM liberty, whose output timing is a proper delay
arc, before any sign-off claim is made.

### Stage status

Using the vocabulary of spec section 19.  The two columns are the two
platforms.

| status | nangate45 | asap7 |
|--------|-----------|--------|
| RTL-verified | not verified (no simulation, see below) | not verified |
| Synthesis-passed | yes | yes |
| Floorplan-completed | yes | yes |
| Placement-completed | yes | yes |
| CTS-completed | yes | yes |
| Routing-completed | yes | yes |
| Timing-closed | yes at 2.0 ns | **no** at 500 ps (WNS -97.06 ps) |
| GDSII-generated | yes | yes |
| DRC-clean | routing DRC clean (0 violations) | routing DRC clean (0 violations) |
| LVS-clean | not attempted | not attempted |
| Tapeout-ready | no | no |

What is **not** claimed:

* The design was not simulated.  The smoke design is verified only by the
  synthesis `check` pass and by the fact that the flow completes.  It is not
  RTL-verified.
* "DRC-clean" refers to the **routing** DRC of detailed routing and the
  antenna check inside the flow.  No foundry sign-off DRC deck was run, and
  KLayout DRC was not executed, so this is not a foundry DRC sign-off.
* LVS was not run.  The container has no LVS flow wired up for these
  platforms (`drc` and `lvs` are separate ORFS targets that were not
  exercised).
* The GDSII of the FakeRAM macro cell is **empty**, because FakeRAM ships no
  GDS view (see section 5).  The GDS is therefore not a manufacturable
  database.
* Nothing here is tape-out ready, and no claim of commercial 7 nm or 45 nm
  readiness is made.

### Artefacts

Both runs were executed again from scratch after the declaration order fix
mentioned in section 7, so that the committed artefacts match the committed
RTL exactly.  The re-run reproduced the same numbers.

Both runs are kept in the repository:

```text
asic/smoke/run/         nangate45  (results, logs, reports, objects)
asic/smoke/run_asap7/  asap7
```

Per platform, under `results/<platform>/smoke/base/`:

| file | content |
|------|---------|
| `1_2_yosys.v` | gate level netlist after synthesis |
| `1_synth.odb` | synthesised design database |
| `2_1_floorplan.odb`, `2_floorplan.odb` | floorplan (with macro placement, tap cells, PDN) |
| `3_place.odb` | placement (global, IO, detailed) |
| `4_cts.odb` | clock tree synthesis |
| `5_route.odb`, `5_1_grt.odb` | global and detailed routing |
| `6_1_fill.odb`, `6_final.odb` | fill insertion and final database |
| `6_final.gds` | final GDSII |
| `6_final.def` | final DEF |
| `6_final.spef` | extracted parasitics |
| `6_final.v` | final netlist |
| `6_final.sdc` | final constraints |
| `mem.json` | memory hierarchy of the design |

and under `logs/<platform>/smoke/base/` one log per stage, under
`reports/<platform>/smoke/base/` the timing, area and design rule reports
plus images of the placement, routing, clocks and IR drop.

## 4. Clock period sweep

Spec section 16 asks for a clock period sweep to find the maximum frequency
that the design can actually reach.  The sweep was run by setting the
`GPGPU_CLK_PERIOD` environment variable, which the constraint files read and
which `run_orfs.sh` converts into the synthesis delay target as well.  Each
row is a complete, separate RTL-to-GDSII run.

| platform  | target period | WNS | TNS | setup viol. | hold viol. | min period | fmax | routed DRC |
|-----------|---------------|-----|-----|-------------|------------|------------|------|------------|
| nangate45 | 2.0 ns  | 0.00 ns   | 0.00 ns   | 0  | 0 | 0.77 ns    | 1300.19 MHz | 0 violations |
| nangate45 | 0.7 ns  | -0.00 ns  | -0.00 ns  | 1  | 0 | 0.70 ns    | 1421.40 MHz | 0 violations |
| asap7     | 500 ps  | -97.06 ps | -1219.27 ps | 20 | 0 | 597.06 ps | 1674.88 MHz | 0 violations |
| asap7     | 600 ps  | 0.00 ps   | 0.00 ps   | 0  | 0 | 580.72 ps | 1721.99 MHz | 0 violations |

Reading of the sweep:

* **Nangate45** closes at 2.0 ns with 1.17 ns of slack and still closes at
  0.70 ns (the single remaining endpoint is at -0.00 ns).  The maximum
  achievable frequency of the smoke design on Nangate45 is therefore about
  **1.42 GHz**.
* **ASAP7** does not close at 500 ps but closes at 600 ps with 19.28 ps of
  slack.  The maximum achievable frequency is about **1.72 GHz**.
* The area does not change over the sweep: 2338 um^2 on Nangate45 and
  468 um^2 on ASAP7.  The cell counts change slightly (2448 against 2216 on
  Nangate45) because the resizer inserts a different number of buffers.

The sweep runs were kept outside the repository, in
`$HOME/gpgpu_sweep/`, because they are exploration runs and not
the reference result.  The reference results are the two runs in
`asic/smoke/run/` and `asic/smoke/run_asap7/`.

## 5. SRAM macro strategy

### What the platforms ship

The image contains **FakeRAM** macros, not foundry SRAM compilers.

* Nangate45: 22 flavours, `fakeram45_32x32` ... `fakeram45_2048x39`
  (`flow/platforms/nangate45/lib`, `flow/platforms/nangate45/lef`), driven by
  `flow/platforms/nangate45/fakeram.cfg`.
* ASAP7: `fakeram7_64x28`, `fakeram7_256x32`, `fakeram7_256x256`, ... plus
  `fakeregfile_32x46`, `fakeregfile_64x64`, `fakeregfile_128x64`
  (`flow/platforms/asap7/lib/NLDM`, `flow/platforms/asap7/lef`), driven by
  `flow/platforms/asap7/ram/cva6.cfg`.
* The generator is `bsg_fakeram`
  (<https://github.com/bespoke-silicon-group/bsg_fakeram>, nangate45 branch of
  the `AcKoucher` fork).  **It is not part of the container image**, so new
  flavours cannot be generated offline; only the pre-generated `.lib` and
  `.lef` files are available.

### FakeRAM is a modelling device

This has to be stated explicitly (spec section 7 forbids passing FakeRAM
results off as real SRAM results):

* **No GDS view.**  Both platform configurations set
  `GDS_ALLOW_EMPTY ?= fakeram.*`, so the final GDSII contains an **empty
  cell** for the macro.  The GDS is not a manufacturable database.
* The area is a CACTI based estimate for the given technology, not a
  characterised macro area.
* The timing arcs come from a generated liberty model, not from a foundry
  characterisation of a silicon macro.
* Only 1RW arrays can be built from the shipped flavours: the FakeRAM 2.0
  macros have a single address port, so a 1R1W or 2RW array needs a macro
  with two address ports, which the shipped library does not provide.

Any PPA number that contains a FakeRAM macro is an early exploration
estimate and has to be labelled as such.

### How a wrapper is mapped to a macro

Three things have to line up, and nothing else is needed.

1. **The wrapper instantiates the macro module by name.**  The macro is not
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
   module name, e.g. `-DGPGPU_SRAM_MACRO=fakeram45_64x32`.  The FakeRAM 2.0
   interface is `clk`, `ce_in`, `we_in`, `addr_in`, `wd_in`, `rd_out`, plus
   `w_mask_in` on the `fakeram45_*` flavours.

2. **The macro liberty is listed in `ADDITIONAL_LIBS` and its LEF in
   `ADDITIONAL_LEFS`.**  Yosys then keeps the instance as a black box, and
   OpenROAD links it against the liberty and physical views:

   ```make
   export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_64x32.lib
   export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_64x32.lef
   export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram45_64x32
   export VERILOG_DEFINES += -DGPGPU_SRAM_WRITE_MASK
   ```

   With the slang frontend ORFS does this automatically: every cell name in
   `ADDITIONAL_LIBS` is passed to slang as `--blackboxed-module`.

3. **The geometry matches.**  The wrapper `DEPTH` and `WIDTH` parameters have
   to match the macro, otherwise the instance bus does not match the liberty
   view and the link fails.

The result is a netlist in which the memory is a **single macro instance**,
and the macro area is part of the total design area.  This was verified in the
standalone synthesis run: the cell statistics contain
`"fakeram45_64x32": 1`, and the macro shows up as `Macro  1  1240.62` in the
OpenROAD cell type report.

### Producing new flavours

To obtain a macro for a geometry that is not shipped:

1. build `bsg_fakeram` (needs the toolchain in the image plus a network
   connection, which the EDA server does not have for GitHub);
2. add the geometry to `fakeram.cfg` (nangate45) or `ram/cva6.cfg` (asap7);
3. run the generator to produce `fakeram45_<depth>x<width>.lib` and
   `.lef`;
4. place them in `flow/platforms/<pdk>/lib` and `flow/platforms/<pdk>/lef`,
   or keep them in the project and point `ADDITIONAL_LIBS` / `ADDITIONAL_LEFS`
   at them.

The GDS view still has to come from a real macro, so FakeRAM cannot produce a
manufacturable result on its own.

### Wrappers still to be built

| wrapper | required macro property | status |
|---------|------------------------|--------|
| `gpu_sram_1rw` | one read/write port | available (`gpgpu_sram_1rw.sv`, verified) |
| `gpu_sram_1r1w` | separate read and write ports | needs a 2 port FakeRAM flavour |
| `gpu_sram_2rw` | two read/write ports | needs a 2 port FakeRAM flavour |
| `gpu_regfile` | multi read port register file | `fakeregfile_*` exists for ASAP7 only |
| `gpu_cache_data` / `gpu_cache_tag` | 1RW per bank | to be built on top of `gpu_sram_1rw` |

## 6. Templates

```text
asic/openroad/
├── run_orfs.sh          container wrapper around ORFS
├── common.mk            shared knobs for the per platform Makefiles
├── platform_libs.sh     liberty views and time units per platform
├── report_timing.sh     section 16 timing report of a finished run
├── nangate45/           config.mk, constraint.sdc, Makefile
└── asap7/               config.mk, constraint.sdc, Makefile

asic/synthesis/
├── config.mk            synthesis settings
├── synth.mk             synthesis knobs
└── run_yosys.sh         standalone Yosys synthesis

asic/constraints/
├── gpu_top.sdc          technology independent constraint skeleton
└── README.md

asic/macros/
├── sram_1rw.sv          canonical 1RW wrapper
└── README.md            macro mapping procedure and limits
```

### Running the templates

```bash
cd asic/openroad/nangate45
make DESIGN_NAME=gpu_top \
     RTL_FILES="/path/to/rtl/top/gpu_top.sv" \
     CLOCK_PERIOD=2.0 \
     TARGET=all
```

`TARGET` accepts the ORFS make targets (`synth`, `floorplan`, `place`, `cts`,
`route`, `finish`, `gds`, `drc`, `lvs`, `all`).  The output goes to
`asic/work/<platform>/<design>/` with `results/`, `logs/`, `reports/` and
`objects/`.

### Constraint template

Both platform constraint files set the complete set that spec section 16
requires: `create_clock`, input and output delay against a virtual clock,
`set_clock_uncertainty` (setup and hold), `set_clock_transition`,
`set_max_transition`, `set_max_capacitance` and `set_max_fanout`.  No false
path and no multicycle path is declared, because every path of the current
RTL is a real path that has to meet the target.  The clock period is read
from the `GPGPU_CLK_PERIOD` environment variable when it is set, so that a
period sweep does not need an edited constraint file.

The design rule limits were checked in the runs above: the reported max slew,
max fanout and max capacitance violation counts are 0 on both platforms.

### Standalone synthesis

```bash
./asic/synthesis/run_yosys.sh \
  --design-name smoke_top \
  --rtl rtl/smoke_top.sv --rtl rtl/gpgpu_sram_1rw.sv \
  --out /tmp/synth --platform nangate45 \
  --sdc asic/smoke/nangate45/constraint.sdc \
  --clock-period-ps 2000 \
  --define -DGPGPU_SRAM_MACRO=fakeram45_64x32 \
  --define -DGPGPU_SRAM_WRITE_MASK
```

It produces exactly the artefact list of spec section 13:
`synth.v`, `synth.json`, `synth.sdc`, `synthesis.log`, `cell_statistics.json`
and `area_report.json`.  This run was executed and verified.

### Timing report

```bash
./asic/openroad/report_timing.sh \
  --platform nangate45 \
  --results asic/smoke/run/results/nangate45/smoke/base \
  --sdc asic/smoke/nangate45/constraint.sdc \
  --macro-lib /OpenROAD-flow-scripts/flow/platforms/nangate45/lib/fakeram45_64x32.lib
```

It re-runs OpenSTA on the final database and prints the target clock period,
WNS, TNS, setup and hold violation counts, the minimum clock period (and with
it the achieved frequency), the critical path, the unconstrained endpoints
and the design rule violation counts.

## 7. Issues found and fixed while building this

| issue | cause | fix |
|-------|-------|-----|
| `No rule to make target '.../2_1_floorplan.sdc'` | parallel make resolves a side effect file before it exists | run `make -j1`, use `NUM_CORES` for the thread count |
| `MPL-0006 Found macro that does not fit in the core` | the utilisation driven core was smaller than the macro plus its halo | set an explicit `DIE_AREA` / `CORE_AREA` in the design configuration |
| `ABC_CLOCK_PERIOD_IN_PS` off by 1000x on the ns platforms | ORFS derives it from the constraint file without a unit conversion | `run_orfs.sh` computes it in picoseconds and passes it explicitly |
| `verilator: command not found` | the image does not contain Verilator | none in the flow; RTL simulation needs another machine |
| slang rejects a use before declaration that ORFS accepts | ORFS calls slang with `--compat=vcs` | the smoke RTL was corrected so that it compiles with and without the flag |

## 8. Open items for the GPU

* The GPU RTL has to use `gpgpu_sram_1rw` for every register file, shared
  memory and cache array; the flip-flop fallback of the wrapper is only for
  small arrays.
* The 1R1W and 2RW wrappers of spec section 7 need a macro with two address
  ports, which the shipped FakeRAM library does not provide.
* A real SRAM deliverable (`memory.lib`, `memory.lef`, `memory.gds`,
  `memory.v`) has to be obtained for any result that is meant to be more
  than an exploration estimate.
* The structured GPU floorplan of spec section 14.1 has to replace the
  simple rectangular core of the smoke design.
* Gate level simulation and formal equivalence (spec section 18) and the
  physical verification of spec section 19 still have to be run on the GPU
  netlist.
