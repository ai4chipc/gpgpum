# =============================================================================
# v80_smoke.xdc -- constraints template for the Alveo V80 (Versal AI Core).
#
# Target device : xcv80-lsva4737-2MHP-e-S
# Board         : AMD/Xilinx Alveo V80, PCIe Gen5 x8
# Pin source    : AMD V80 board part 1.0, part0_pins.xml
#                 (board repository: <repo>/boards/Xilinx/v80/1.0)
#
# The smoke design has exactly one external input: the differential system
# clock of the board.  The V80 board part exposes two of them:
#   ddr4_c0_sysclk_p / n   BY9  / BY8    (LVDS15)
#   ddr4_c1_sysclk_p / n   CB15 / CB16   (LVDS15)
# The AVED platform configures the memory controller with
# MC_INPUTCLK0_PERIOD = 5000 ps, i.e. 200 MHz.
#
# For the full platform add the PCIe / DDR4 / NoC pin constraints from the
# AMD AVED platform (impl.pins.xdc) -- those are vendor board files and must
# stay marked as third party (see fpga/xilinx/THIRD_PARTY_NOTICES.md).
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

# --- clock input -----------------------------------------------------------
set_property -dict { PACKAGE_PIN CB15 IOSTANDARD LVDS15 } [get_ports sys_clk_p]
set_property -dict { PACKAGE_PIN CB16 IOSTANDARD LVDS15 } [get_ports sys_clk_n]

# 200 MHz (5.000 ns) board system clock.
create_clock -name sys_clk -period 5.000 -waveform {0.000 2.500} [get_ports sys_clk_p]
