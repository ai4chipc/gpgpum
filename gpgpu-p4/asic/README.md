# ASIC implementation

This directory holds the ASIC (Yosys + OpenROAD) side of the project.

```text
asic/
├── openroad/        ORFS flow wrappers and per-platform templates
├── synthesis/       standalone Yosys synthesis (spec section 13)
├── constraints/     timing constraint templates (spec section 16)
├── macros/          SRAM / register file wrappers (spec section 7)
├── smoke/           small design used to validate the flow environment
├── floorplan/       structured floorplan scripts for the GPU
├── hierarchical/    hierarchical flow support (spec section 15)
└── physical_verification/  DRC / LVS drivers (spec section 19)
```

Start with `docs/asic_flow_environment.md` for the verified tool versions, the
exact commands and the honest status of every stage.

## Status vocabulary

The statuses used in this directory follow spec section 19 and are not
interchangeable:

```text
RTL-verified
Synthesis-passed
Floorplan-completed
Placement-completed
CTS-completed
Routing-completed
Timing-closed
GDSII-generated
DRC-clean
LVS-clean
Tapeout-ready
```

Generating a GDSII does not mean that timing closed, that DRC or LVS passed,
or that the design is ready for tape-out.
