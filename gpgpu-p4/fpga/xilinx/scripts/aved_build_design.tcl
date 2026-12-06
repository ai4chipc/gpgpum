#!/usr/bin/env tcl
# =============================================================================
# aved_build_design.tcl -- generate, synthesise and implement the AVED GPU
# project created by aved_create_design.tcl.
#
# Sourced in the same Vivado batch session, exactly like the AVED
# build_design.tcl:
#   vivado -mode batch -source aved_create_design.tcl -source aved_build_design.tcl
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

if {![info exists ::env(GPGPU_AVED_WORK)]} {
  error "GPGPU_AVED_WORK is not set"
}
set WORK [file normalize $::env(GPGPU_AVED_WORK)]
set JOBS [expr {[info exists ::env(GPGPU_RUN_JOBS)] && $::env(GPGPU_RUN_JOBS) ne "" ? $::env(GPGPU_RUN_JOBS) : 8}]

set DESIGN_NAME amd_v80_gen5x8_24.1
set BD_NAME     top

set build_dir [get_property DIRECTORY [current_project]]

generate_target all [get_files "$BD_NAME.bd"]
write_hw_platform -force -fixed -minimal [file join $build_dir "$DESIGN_NAME.xsa"]
file mkdir [file join $build_dir bd_gen]
write_bd_tcl -force -no_ip_version -hier_blks [get_bd_cells /] \
    [file join $build_dir bd_gen create_bd_design_final.tcl]

proc check_run {run} {
  set st [get_property STATUS [get_runs $run]]
  puts "run $run status: $st"
  if {[string match "*Error*" $st] || [string match "*Canceled*" $st] || [string match "*OutOfMemory*" $st]} {
    error "run $run failed: $st"
  }
}

launch_runs synth_1 -jobs $JOBS
wait_on_runs synth_1
check_run synth_1

launch_runs impl_1 -to_step write_device_image -jobs $JOBS
wait_on_runs impl_1
check_run impl_1

puts "AVED_GPU_BUILD_OK"