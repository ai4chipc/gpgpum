# =============================================================================
# v80_smoke.tcl -- Vivado configuration for the FPGA bring-up smoke design.
#
# Target  : AMD/Xilinx Alveo V80 (Versal AI Core VC1902)
# Part    : xcv80-lsva4737-2MHP-e-S
# Status  : project-prepared + synthesis-passed + place-and-route-passed +
#           device image generated  (see docs/fpga_environment.md)
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

set PROJECT_NAME "gpgpu_smoke"
set FPGA_PART    "xcv80-lsva4737-2MHP-e-S"
set TOP_MODULE   "smoke_platform_top"

set RTL_FILES [list \
  ../smoke/rtl/smoke_axi_lite.sv \
  ../smoke/rtl/smoke_host_stub.sv \
  ../smoke/rtl/smoke_mem.sv \
  ../smoke/rtl/smoke_core.sv \
  ../smoke/rtl/smoke_platform_top.sv \
]

# The bring-up design uses no board pin: the clock and the reset come
# from the Versal PS (CIPS), so IP Integrator creates the clock constraint.
# The board pin template is kept in ../constraints/v80_smoke.xdc for designs
# that do drive the board DDR4 system clock directly.
set XDC_FILES [list]

# Keep the project owned cells: they have no observable output on this board.
set DONT_TOUCH_FILTER "smoke_core"

set RUN_JOBS   16
# Block design that instantiates the Versal CIPS (mandatory on Versal).
set BD_TCL "../smoke/bd/smoke_bd.tcl"

set BOARD_PART ""
set BOARD_REPO ""

set OUT_DIR     [file normalize [file join [file dirname [info script]] .. smoke build]]
set PROJECT_DIR [file join $OUT_DIR vivado_project]
