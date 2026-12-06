#!/usr/bin/env tcl
# =============================================================================
# aved_create_design.tcl -- create the AVED project and insert the GPU.
#
# Driven by fpga/xilinx/scripts/aved_build.sh, which exports:
#   GPGPU_AVED_SRC   <AVED>/hw/amd_v80_gen5x8_24.1/src
#   GPGPU_AVED_WORK  work directory (mirrors the AVED hw directory layout)
#   GPGPU_CFG_PKG    generated rtl/gpu_config_pkg.sv
#   GPGPU_GPU_MHZ    clock of the GPU domain in MHz
#   GPGPU_AP0_BYTES / GPGPU_AP1_BYTES / GPGPU_AP2_BYTES   (optional)
#
# The AVED block design is sourced unmodified and then edited in place: the HLS
# application kernel and its SmartConnect are removed and gpgpu_aved_kernel is
# connected in their place.  No AVED source is copied into this repository; it
# is read from GPGPU_AVED_SRC at build time.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

proc need_env {name} {
  if {![info exists ::env($name)] || $::env($name) eq ""} {
    error "environment variable $name is not set"
  }
  return $::env($name)
}

proc opt_env {name default} {
  if {[info exists ::env($name)] && $::env($name) ne ""} { return $::env($name) }
  return $default
}

set script_dir [file dirname [file normalize [info script]]]
set fpga_dir   [file normalize [file join $script_dir ..]]
set repo_root  [file normalize [file join $fpga_dir .. ..]]

set AVED_SRC  [need_env GPGPU_AVED_SRC]
set WORK      [need_env GPGPU_AVED_WORK]
set CFG_PKG   [need_env GPGPU_CFG_PKG]
set GPU_MHZ   [need_env GPGPU_GPU_MHZ]
set AP0_BYTES [opt_env GPGPU_AP0_BYTES 8388608]
set AP1_BYTES [opt_env GPGPU_AP1_BYTES 1048576]
set AP2_BYTES [opt_env GPGPU_AP2_BYTES 2097152]
set MEM_DATA_WIDTH [opt_env GPGPU_MEM_DATA_WIDTH 256]
set MEM_BEAT_BYTES [opt_env GPGPU_MEM_BEAT_BYTES 32]
# The AVED NoC fixes the address of HBM0_PC0 on the PL side; assigning any other
# offset fails validation with BD 41-1075.
set HBM_BASE [opt_env GPGPU_HBM_BASE 0x4000000000]

set DESIGN_NAME amd_v80_gen5x8_24.1
set BD_NAME     top
set PART        xcv80-lsva4737-2MHP-e-S

# ---------------------------------------------------------------- sources ---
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

# rtl/technology/fpga/ reuses the module names of the behavioural arrays in
# rtl/technology/generic/ and of the ASIC wrappers in rtl/technology/asic/, so
# those four files have to leave the list.  The FPGA wrappers are guarded by
# GPGPU_FPGA_MEM, which is what keeps the simulation, ASIC and FPGA flows on
# the same RTL.
set SKIP [list \
  [file join $repo_root rtl technology generic gpu_sram_1rw.sv] \
  [file join $repo_root rtl technology generic gpu_sram_1r1w.sv] \
  [file join $repo_root rtl technology asic gpu_sram_1rw.sv] \
  [file join $repo_root rtl technology asic gpu_sram_1r1w.sv]]

set RTL_FILES [list $CFG_PKG]
foreach f [gpgpu_find_sv [file join $repo_root rtl]] {
  if {[lsearch -exact $SKIP $f] < 0} { lappend RTL_FILES $f }
}
lappend RTL_FILES \
  [file join $fpga_dir rtl gpgpu_fpga_csr.sv] \
  [file join $fpga_dir rtl gpgpu_devmem.sv] \
  [file join $fpga_dir rtl gpgpu_mem_to_axi4.sv] \
  [file join $fpga_dir rtl gpgpu_fpga_top.sv] \
  [file join $fpga_dir rtl gpgpu_aved_kernel.v]

foreach f $RTL_FILES {
  if {![file exists $f]} { error "missing RTL file: $f" }
}

# ---------------------------------------------------------------- project ---
file mkdir [file join $WORK build]
create_project prj [file join $WORK build] -part $PART -force
set_property ip_repo_paths [list [file join $AVED_SRC iprepo]] [current_project]
update_ip_catalog

add_files -norecurse $RTL_FILES
set_property verilog_define {GPGPU_FPGA_MEM} [get_filesets sources_1]
update_compile_order -fileset sources_1

create_bd_design $BD_NAME
current_bd_design $BD_NAME
source [file join $AVED_SRC bd create_bd_design.tcl]
create_root_design ""

# ------------------------------------------- 1. drop the HLS application ---
# The AVED shell ships an HLS application kernel and the SmartConnect that
# bridges the host BAR4 window to it.  Both are removed; the GPU takes their
# place on the same NoC slave port (M01_AXI).
foreach cell_name {mha_concurrent_kernel_0 mha_concurrent_kernel_0_smc} {
  set c [get_bd_cells -quiet $cell_name]
  if {[llength $c] != 1} {
    error "expected exactly one $cell_name in the AVED design, got [llength $c]"
  }
  foreach pin [get_bd_intf_pins -of_objects $c] {
    foreach net [get_bd_intf_nets -quiet -of_objects $pin] { delete_bd_objs $net }
  }
  delete_bd_objs $c
}

# ------------------------------------------------------- 2. GPU clock -----
# The standalone bring-up build missed 100 MHz by 30.052 ns (achieved
# 24.968 MHz), so the GPU domain is clocked at the frequency this build is
# asked to meet.  clk_usr_0 also drives the NoC aclk5 group (the HBM ports and
# M01_AXI), so the whole GPU/HBM/host-control group runs at this frequency;
# that is a deliberate simplification, it avoids a clock-domain crossing in
# front of the NoC.
# The property is a comma separated string, not a Tcl list: passing
# [list 20 500] makes the clk_wizard validation fail with
# "missing operand at _@_" even though 20 MHz is inside its 5..1070 range.
set_property CONFIG.CLKOUT_REQUESTED_OUT_FREQUENCY "$GPU_MHZ,500" \
    [get_bd_cells clock_reset/usr_clk_wiz]

# ------------------------------------------------------------- 3. the GPU -
set gpu [create_bd_cell -type module -reference gpgpu_aved_kernel gpgpu_gpu_0]
set_property -dict [list \
    CONFIG.AP0_BYTES $AP0_BYTES \
    CONFIG.AP1_BYTES $AP1_BYTES \
    CONFIG.AP2_BYTES $AP2_BYTES \
    CONFIG.MEM_DATA_WIDTH $MEM_DATA_WIDTH \
    CONFIG.MEM_BEAT_BYTES $MEM_BEAT_BYTES \
    CONFIG.AXI_BASE $HBM_BASE] $gpu
connect_bd_net [get_bd_pins clock_reset/clk_usr_0]           [get_bd_pins gpgpu_gpu_0/ap_clk]
connect_bd_net [get_bd_pins clock_reset/resetn_usr_0_periph] [get_bd_pins gpgpu_gpu_0/ap_rst_n]

# ------------------------------------- 4. control path: host BAR4 -> GPU ---
set ctrl [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect gpgpu_ctrl_smc]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1] $ctrl
connect_bd_net [get_bd_pins clock_reset/clk_usr_0]           [get_bd_pins $ctrl/aclk]
connect_bd_net [get_bd_pins clock_reset/resetn_usr_0_periph] [get_bd_pins $ctrl/aresetn]
connect_bd_intf_net [get_bd_intf_pins axi_noc_cips/M01_AXI]  [get_bd_intf_pins $ctrl/S00_AXI]
connect_bd_intf_net [get_bd_intf_pins $ctrl/M00_AXI]         [get_bd_intf_pins gpgpu_gpu_0/S_AXI]

# -------------------------------------- 5. memory path: GPU -> NoC HBM ----
set mem [create_bd_cell -type ip -vlnv xilinx.com:ip:smartconnect gpgpu_mem_smc]
set_property -dict [list CONFIG.NUM_SI 1 CONFIG.NUM_MI 1] $mem
connect_bd_net [get_bd_pins clock_reset/clk_usr_0]           [get_bd_pins $mem/aclk]
connect_bd_net [get_bd_pins clock_reset/resetn_usr_0_periph] [get_bd_pins $mem/aresetn]
connect_bd_intf_net [get_bd_intf_pins gpgpu_gpu_0/M_AXI]     [get_bd_intf_pins $mem/S00_AXI]
set_property CONFIG.DATA_WIDTH 256 [get_bd_intf_pins axi_noc_cips/HBM00_AXI]
set_property CONFIG.ID_WIDTH   4   [get_bd_intf_pins axi_noc_cips/HBM00_AXI]
connect_bd_intf_net [get_bd_intf_pins $mem/M00_AXI]          [get_bd_intf_pins axi_noc_cips/HBM00_AXI]

# ------------------------------------------ 5b. interface frequencies ---
# The AXI interfaces of a module reference keep the 100 MHz default of an
# unknown RTL module, and a SmartConnect only learns the frequency of the clock
# net that drives it while the design is validated: before the first validation
# pass its ports read 100000000 as well, afterwards they read the frequency the
# clk_wizard actually generates (19999799 Hz for a 20 MHz request).  Copying the
# value before the first pass therefore copies the stale default, which is why
# the sync runs between two validation passes; see section 7.
proc gpgpu_sync_freq {} {
  foreach {src dst} [list \
      gpgpu_ctrl_smc/M00_AXI gpgpu_gpu_0/S_AXI \
      gpgpu_mem_smc/S00_AXI  gpgpu_gpu_0/M_AXI] {
    set src_pin [get_bd_intf_pins $src]
    set dst_pin [get_bd_intf_pins $dst]
    set f [get_property CONFIG.FREQ_HZ $src_pin]
    set_property CONFIG.FREQ_HZ $f $dst_pin
    set now [get_property CONFIG.FREQ_HZ $dst_pin]
    if {$now != $f} {
      error "FREQ_HZ of $dst did not take the value $f (it reads $now)"
    }
    puts "FREQ_SYNC_OK $src=$f -> $dst"
  }
}

# --------------------------------------------------------- 6. addressing --
# Control: the 64 KiB register block plus host window sits at the same
# CPM_PCIE_NOC_0 offset the AVED shell used for the application kernel, which
# is BAR4 offset 0 as seen by the host.
set ctrl_segs [get_bd_addr_segs -of_objects [get_bd_intf_pins gpgpu_gpu_0/S_AXI]]
if {[llength $ctrl_segs] != 1} {
  error "unexpected number of control segments: [llength $ctrl_segs]"
}
assign_bd_address -offset 0x020200000000 -range 0x00010000 \
    -target_address_space [get_bd_addr_spaces cips/CPM_PCIE_NOC_0] $ctrl_segs -force

# Device memory: the GPU addresses the concatenated aperture space from 0, so
# its master address 0 is mapped onto HBM0_PC0.  The host reaches the same
# bytes through the QDMA window at 0x004000000000 + offset.
set mem_spaces [get_bd_addr_spaces -of_objects [get_bd_intf_pins gpgpu_gpu_0/M_AXI]]
if {[llength $mem_spaces] != 1} {
  error "unexpected number of memory address spaces: [llength $mem_spaces]"
}
set hbm_seg [get_bd_addr_segs axi_noc_cips/HBM00_AXI/HBM0_PC0]
if {[llength $hbm_seg] != 1} {
  error "HBM0_PC0 segment not found on axi_noc_cips/HBM00_AXI"
}
assign_bd_address -offset $HBM_BASE -range 0x40000000 \
    -target_address_space $mem_spaces $hbm_seg -force

# --------------------------------- 7. validate, wrapper, constraints ------
save_bd_design
# First pass: it reports the expected BD 41-237 frequency mismatch, and it is
# what makes the SmartConnect derive FREQ_HZ from clk_usr_0 so that the value
# can be copied onto the GPU interfaces.  The second pass is the one that has to
# be clean.
if {[catch {validate_bd_design} first_pass_err]} {
  puts "FREQ_SYNC: first validation pass reported the expected mismatch"
}
gpgpu_sync_freq
validate_bd_design

add_files -norecurse [make_wrapper -files [get_files "$BD_NAME.bd"] -top]
update_compile_order -fileset sources_1
set_property top top_wrapper [current_fileset]

set AVED_CONSTR [file join $AVED_SRC constraints]
import_files -fileset constrs_1 -norecurse [file join $AVED_CONSTR impl.xdc]
import_files -fileset constrs_1 -norecurse [file join $AVED_CONSTR impl.pins.xdc]
set_property -dict {used_in_synthesis false processing_order NORMAL} [get_files *impl.xdc]
set_property -dict {used_in_synthesis false processing_order NORMAL} [get_files *impl.pins.xdc]

import_files -fileset utils_1 -norecurse [file join $AVED_CONSTR opt.post.tcl]
import_files -fileset utils_1 -norecurse [file join $AVED_CONSTR write_device_image.pre.tcl]
import_files -fileset utils_1 -norecurse [file join $fpga_dir constraints aved_place.pre.tcl]

set_property STEPS.OPT_DESIGN.TCL.POST        [get_files *opt.post.tcl]               [get_runs impl_1]
set_property STEPS.PLACE_DESIGN.TCL.PRE       [get_files *aved_place.pre.tcl]        [get_runs impl_1]
set_property STEPS.WRITE_DEVICE_IMAGE.TCL.PRE [get_files *write_device_image.pre.tcl] [get_runs impl_1]

update_compile_order -fileset sources_1

# The host driver is written against this map, so it is dumped next to the
# build instead of being described only in prose.
set fp [open [file join $WORK address_segments.tsv] w]
puts $fp "segment	offset	range"
foreach seg [get_bd_addr_segs -hierarchical] {
  puts $fp "$seg	[get_property OFFSET $seg]	[get_property RANGE $seg]"
}
close $fp

puts "AVED_GPU_BD_OK gpu_mhz=$GPU_MHZ ap0=$AP0_BYTES ap1=$AP1_BYTES ap2=$AP2_BYTES hbm_base=$HBM_BASE"