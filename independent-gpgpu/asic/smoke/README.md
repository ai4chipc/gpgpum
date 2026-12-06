# ASIC flow smoke design

A small design of our own, written only to validate the Yosys + OpenROAD
flow environment before the GPU RTL exists.  It is **not** part of the GPU
and it is **not** a performance reference for the GPU.

```text
asic/smoke/
├── rtl/
│   ├── smoke_top.sv        registered datapath (accumulate + rotate)
│   └── gpgpu_sram_1rw.sv   1RW SRAM wrapper (macro or flip-flop)
├── nangate45/{config.mk,constraint.sdc}
├── asap7/{config.mk,constraint.sdc}
└── run*/                   flow output (results, logs, reports, objects)
```

The top level contains one SRAM instance and a small registered datapath so
that the critical path is a real combinational path rather than a wire.

## Running it

```bash
./asic/openroad/run_orfs.sh \
  --platform nangate45 \
  --config asic/smoke/nangate45/config.mk \
  --design-home asic/smoke \
  --target all --jobs 8
```

```bash
./asic/openroad/run_orfs.sh \
  --platform asap7 \
  --config asic/smoke/asap7/config.mk \
  --design-home asic/smoke \
  --work asic/smoke/run_asap7 \
  --target all --jobs 8
```

## The SRAM macro in this design

The RAM is mapped to a FakeRAM macro, not to flip-flops:

| platform  | macro               | geometry | size (um)     | area (um2) |
|-----------|---------------------|----------|---------------|------------|
| nangate45 | `fakeram45_64x32`   | 64 x 32  | 20.14 x 61.60 | 1240.624   |
| asap7     | `fakeram7_256x32`   | 256 x 32 | 8.36 x 42.00  | 343.985    |

The mapping works because `gpgpu_sram_1rw.sv` instantiates the macro module
directly when `GPGPU_SRAM_MACRO` is defined, and because the macro liberty is
listed in `ADDITIONAL_LIBS` so that Yosys treats it as a black box and
OpenROAD links it against the liberty and LEF views.

FakeRAM is a **modelling** device: it has no GDS view, so the final GDSII
contains an empty cell for the macro.  See `asic/macros/README.md`.
