# =============================================================================
# v80_platform.tcl -- Vivado configuration TEMPLATE for the real GPU platform.
#
# This file is a template.  It is NOT runnable yet: the GPU RTL does not exist
# and the platform still has to be assembled.  It documents the shape of the
# build that the FPGA phase (project spec section 11) needs.
#
# Two integration options are supported by the flow:
#
#  (a) AVED platform (recommended, vendor IP)
#      Reuse the AMD "AVED" (Alveo Versal Example Design) platform that ships
#      PCIe Gen5 x8 + NoC + 2x DDR4 + PS9 for the V80, and attach the GPU core
#      to it over AXI/NoC.  The platform is third party vendor IP: see
#      fpga/xilinx/THIRD_PARTY_NOTICES.md.
#      Set BOARD_REPO to the V80 board repository and BOARD_PART to
#      xilinx.com:v80:part0:1.0, then point RTL_FILES at the GPU top level
#      and IP_REPO_PATHS at the platform IP repository.
#
#  (b) Self-built platform
#      Build the PCIe/DDR4/clocking block design from scratch.  Much more
#      work and it needs a PCIe IP licence; keep (a) as the baseline.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

set PROJECT_NAME "gpgpu_v80"
set FPGA_PART    "xcv80-lsva4737-2MHP-e-S"
set TOP_MODULE   "gpgpu_top"

# --- sources ---------------------------------------------------------------
# RTL_FILES must contain the GPU top level and every leaf module.
set RTL_FILES [list \
  ../../rtl/top/gpgpu_top.sv \
]

# IP repositories that hold the platform IP (AVED) and any project specific IP.
if {![info exists IP_REPO_PATHS]} { set IP_REPO_PATHS [list] }

# --- constraints -----------------------------------------------------------
# The V80 board pin file is large (281 pins).  Keep the project local copy in
# fpga/xilinx/constraints/ and point XDC_FILES at it, plus a project specific
# XDC with the clock and the GPU specific SLR / pblock constraints.
set XDC_FILES [list \
  ../constraints/v80_smoke.xdc \
]

# --- board -----------------------------------------------------------------
set BOARD_PART "xilinx.com:v80:part0:1.0"
set BOARD_REPO ""

# --- build -----------------------------------------------------------------
set RUN_JOBS 16
set OUT_DIR     [file normalize [file join [file dirname [info script]] .. build]]
set PROJECT_DIR [file join $OUT_DIR vivado_project]
