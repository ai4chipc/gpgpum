# =============================================================================
# v80_gpu_aved.xdc -- constraints of the production configuration (AVED).
#
# STATUS: prepared, not applied.  The production configuration wires the GPU
# to the AMD AVED platform (PCIe Gen5 x8 + NoC + 2x DDR4 + PS9).  The board pin
# and clock constraints of that platform ship with it (impl.pins.xdc and
# impl.xdc of hw/amd_v80_gen5x8_24.1) and are vendor files; they must stay
# marked as third party (see fpga/xilinx/THIRD_PARTY_NOTICES.md) and must not
# be copied into this repository.
#
# This file therefore only carries what is ours: the clock groups of the
# domains the GPU adds on top of the platform, and the false paths of the
# reset synchronisers.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

# --- the three GPU clock domains ------------------------------------------
# clk_cfg  100 MHz  command / status register block, host AXI4-Lite
# clk_core 500 MHz  SM datapath, scheduler, register file
# clk_mem  200 MHz  device memory interfaces
#
# All three are produced by the platform Clocking Wizard from the 200 MHz board
# DDR4 system clock; the GPU RTL itself instantiates no clock primitive.
#
# create_clock -name clk_core -period 2.000 [get_pins u_clk_wiz/clk_out1]
# create_clock -name clk_mem  -period 5.000 [get_pins u_clk_wiz/clk_out2]
#
# set_clock_groups -asynchronous \
#     -group [get_clocks clk_cfg] \
#     -group [get_clocks clk_core] \
#     -group [get_clocks clk_mem]
#
# --- reset synchronisers --------------------------------------------------
# Every reset that crosses a domain is released through a two flip-flop
# synchroniser in gpgpu_fpga_csr.sv; the deassertion edge is therefore the only
# timing-critical path of the reset tree.
#
# set_false_path -to [get_pins -hierarchical *rst_sync_q_reg*/D]
