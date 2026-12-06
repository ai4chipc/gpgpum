# =============================================================================
# v80_gpu_aved.tcl -- Vivado configuration of the production platform.
#
# STATUS: prepared, NOT built and NOT verified.
#
# This configuration attaches the GPU to the AMD AVED platform
# (amd_v80_gen5x8_24.1): PCIe Gen5 x8, NoC, two DDR4 channels and the PS9.
# The GPU device memory then lives on the board DDR and is reached through the
# AXI4 master of gpgpu_mem_to_axi4.sv, and the control / status register block
# is reachable from the host over the PCIe BAR, driven by the host driver in
# fpga/xilinx/host/ instead of the on-chip stand-in.
#
# What is missing before this configuration can be built:
#
#   1. the AVED platform is assembled by its own Makefile driven flow
#      (hw/amd_v80_gen5x8_24.1/src/bd/create_bd_design.tcl), not by
#      fpga/xilinx/scripts/vivado_flow.tcl.  The GPU has to be added to that
#      block design, which means writing an AVED patch rather than a
#      self-contained Vivado project;
#   2. the board part has to be registered from the board repository on the
#      machine (~/V80_design/v80board_repo) with set_param board.repoPaths;
#   3. the vendor pin and clock constraints of the platform (impl.pins.xdc,
#      impl.xdc) have to be used as they are; they are vendor files and are
#      not copied into this repository;
#   4. the three GPU clock domains of fpga/xilinx/plan/clock_reset_plan.md
#      need a Clocking Wizard and a CDC analysis of every crossing.
#
# Until those exist this file documents the intended shape and is not runnable.
# scripts/build_fpga.sh --platform aved therefore fails with a clear message.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

error "v80_gpu_aved.tcl is prepared but not runnable: the AVED platform is assembled by its own flow and the GPU has to be patched into its block design.  Build the bring-up configuration instead: scripts/build_fpga.sh --platform uram"
