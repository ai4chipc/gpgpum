# OpenROAD flow wrappers

This directory holds the reusable Yosys + OpenROAD Flow Scripts (ORFS)
templates that the GPU RTL will be dropped into.

```text
asic/openroad/
├── run_orfs.sh          container wrapper around ORFS
├── common.mk            shared knobs for the per-platform Makefiles
├── nangate45/           Nangate45 (45 nm open source PDK) template
│   ├── config.mk        ORFS design configuration
│   ├── constraint.sdc   timing constraints (spec section 16)
│   └── Makefile         wrapper
└── asap7/               ASAP7 (predictive 7 nm PDK) template
    ├── config.mk
    ├── constraint.sdc
    └── Makefile
```

## Usage

```bash
cd asic/openroad/nangate45
make DESIGN_NAME=gpu_top \
     RTL_FILES="$(pwd)/../../../../rtl/top/gpu_top.sv" \
     CLOCK_PERIOD=2.0 \
     TARGET=all
```

`TARGET` accepts the ORFS make targets (`synth`, `floorplan`, `place`, `cts`,
`route`, `finish`, `gds`, `drc`, `lvs`, `all`).  The flow is written to
`asic/work/<platform>/<design>/`:

```text
asic/work/<platform>/<design>/
├── results/   netlists, ODB databases, DEF, GDS, SPEF
├── logs/      per stage logs
├── reports/   timing, area and DRC reports
└── objects/   intermediate files
```

## Container invocation

`run_orfs.sh` runs the pinned image `openroad/orfs:26Q3-52-gc90beac09`:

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

Two details matter and are handled by the script:

* the image is read-only for a non-root user, so `WORK_HOME` must point at a
  writable directory (ORFS otherwise defaults it to the read-only flow
  directory);
* `make` is run with `-j1`.  ORFS declares a dependency of `2_floorplan.sdc` on
  `2_1_floorplan.sdc`, a file that is produced as a side effect of the
  floorplan step instead of by a rule of its own.  A parallel make resolves
  that dependency before the side effect exists and aborts with
  `No rule to make target`.  The real parallelism is `NUM_CORES`, which ORFS
  passes to OpenROAD as `-threads`.

## Clock period and units

The clock period lives in `constraint.sdc` and is expressed in the liberty time
unit of the platform: nanoseconds for Nangate45, picoseconds for ASAP7.  The
synthesis delay target (`ABC_CLOCK_PERIOD_IN_PS`) is derived from it by
`run_orfs.sh`, because Yosys' `abc` pass expects picoseconds while ORFS
derives the value straight from the SDC, which is 1000x off on the
nanosecond platforms.

## Verified behaviour

See `docs/asic_flow_environment.md` for the verified tool versions, the smoke
flow results and the known limitations.
