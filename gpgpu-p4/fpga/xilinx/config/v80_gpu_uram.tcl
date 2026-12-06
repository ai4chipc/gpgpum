# =============================================================================
# v80_gpu_uram.tcl -- Vivado configuration of the GPU bring-up build.
#
# Target  : AMD/Xilinx Alveo V80 (Versal AI Core VC1902)
# Part    : xcv80-lsva4737-2MHP-e-S
# Backend : on-chip URAM device memory (gpgpu_devmem)
# Host    : on-chip stand-in (gpgpu_host_stub); no PCIe in this configuration
#
# Run it through scripts/build_fpga.sh, which generates the RTL configuration
# package first and passes its path in GPGPU_CFG_PKG.
#
#   scripts/build_fpga.sh --config minimal --platform uram --stage all
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

set PROJECT_NAME "gpgpu_v80_gpu"
set FPGA_PART    "xcv80-lsva4737-2MHP-e-S"
set TOP_MODULE   "gpgpu_platform_top"

set GPGPU_ROOT [file normalize [file join [file dirname [info script]] .. .. ..]]

proc gpgpu_find_sv {dir} {
  set out [list]
  foreach f [lsort [glob -nocomplain -directory $dir *]] {
    if {[file isdirectory $f]} {
      lappend out {*}[gpgpu_find_sv $f]
    } elseif {[string match "*.sv" $f]} {
      lappend out $f
    }
  }
  return $out
}

# --- generated configuration package --------------------------------------
if {[info exists ::env(GPGPU_CFG_PKG)] && $::env(GPGPU_CFG_PKG) ne ""} {
  set CFG_PKG $::env(GPGPU_CFG_PKG)
} else {
  error "GPGPU_CFG_PKG is not set - use scripts/build_fpga.sh, which generates the configuration package"
}
if {![file exists $CFG_PKG]} {
  error "configuration package not found: $CFG_PKG"
}

# --- RTL -------------------------------------------------------------------
# rtl/technology/fpga/ reuses the module names of the behavioural arrays in
# rtl/technology/generic/ and of the ASIC wrappers in rtl/technology/asic/, so
# those four files have to leave the list.  The FPGA wrappers are guarded by
# GPGPU_FPGA_MEM, which is what keeps the simulation, ASIC and FPGA flows on
# the same RTL.
set SKIP [list \
  [file join $GPGPU_ROOT rtl technology generic gpu_sram_1rw.sv] \
  [file join $GPGPU_ROOT rtl technology generic gpu_sram_1r1w.sv] \
  [file join $GPGPU_ROOT rtl technology asic gpu_sram_1rw.sv] \
  [file join $GPGPU_ROOT rtl technology asic gpu_sram_1r1w.sv]]

set RTL_GEN [list]
foreach f [gpgpu_find_sv [file join $GPGPU_ROOT rtl]] {
  if {[lsearch -exact $SKIP $f] < 0} { lappend RTL_GEN $f }
}

set RTL_FILES [concat [list $CFG_PKG] $RTL_GEN [list \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_fpga_csr.sv] \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_devmem.sv] \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_mem_to_axi4.sv] \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_fpga_top.sv] \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_host_stub.sv] \
  [file join $GPGPU_ROOT fpga xilinx rtl gpgpu_platform_top.sv]]]

set VERILOG_DEFINES [list GPGPU_FPGA_MEM]

# --- constraints -----------------------------------------------------------
set XDC_FILES [list ../constraints/v80_gpu_bringup.xdc]

# --- platform --------------------------------------------------------------
# Block design that instantiates the Versal CIPS (mandatory on Versal).
set BD_TCL "../bd/gpgpu_bd.tcl"
set BOARD_PART ""
set BOARD_REPO ""

# --- build -----------------------------------------------------------------
set RUN_JOBS 16
set OUT_DIR     [file normalize [file join [file dirname [info script]] .. build gpu_uram]]
set PROJECT_DIR [file join $OUT_DIR vivado_project]
