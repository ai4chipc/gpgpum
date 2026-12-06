# GPGPU M

The project started with a single file, `spec.md`. All other files in this repository were generated from that specification, including the RTL, software, build and verification scripts, benchmarks, test artifacts, and documentation. The specification defines an independent CUDA-compatible RISC-V GPGPU and its path from SystemVerilog RTL to simulation, FPGA verification, and ASIC implementation. [Read the project specification](spec.md).

## Repository layout

- The independent implementation and its verification sources are in [independent-gpgpu](independent-gpgpu/).
- The phase 4 RTL, simulation, benchmarks, and FPGA and ASIC flows are in [gpgpu-p4](gpgpu-p4/).
- The AMD Versal CIPS block configuration is in [cips_block.tcl](cips_block.tcl).

Both work trees include toolchain setup instructions, tests, and third-party notices. The VecAdd ELF and VXBin fixtures support host-side tests. The ASIC and FPGA guides give commands for regenerating local run outputs.

## AI conversation record

The redacted conversation with AI documents the Phase 3 SIMT Core verification work and preserves all 2,481 original timestamps in order. [Read the AI conversation transcript](docs/phase3-session.md).
