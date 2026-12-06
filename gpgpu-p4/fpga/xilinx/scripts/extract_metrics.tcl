#!/usr/bin/env tcl
# =============================================================================
# extract_metrics.tcl -- rewrite fpga_metrics_<stage>.txt for a finished
# project, without re-running synthesis or implementation.
#
# Usage:
#   vivado -mode batch -source extract_metrics.tcl -tclargs \
#       <out_dir> <project_dir> <project_name> <fpga_part> [<top_module>]
#
# The metric procs are not duplicated here.  They are read out of
# vivado_flow.tcl, from the region between the "metrics procs begin" and
# "metrics procs end" markers, and evaluated, so there is exactly one
# implementation of the report parsing rules.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

if {[llength $::argv] < 4} {
  puts "usage: vivado -mode batch -source extract_metrics.tcl -tclargs \\
  puts "       <out_dir> <project_dir> <project_name> <fpga_part> [<top_module>]"
  exit 1
}

set OUT_DIR      [lindex $::argv 0]
set PROJECT_DIR  [lindex $::argv 1]
set PROJECT_NAME [lindex $::argv 2]
set FPGA_PART    [lindex $::argv 3]
set TOP_MODULE   [expr {[llength $::argv] > 4 ? [lindex $::argv 4] : ""}]

set SCRIPT_DIR [file dirname [file normalize [info script]]]
set FLOW_FILE  [file join $SCRIPT_DIR vivado_flow.tcl]
if {![file exists $FLOW_FILE]} {
  puts "ERROR: cannot find $FLOW_FILE"
  exit 1
}

set fh [open $FLOW_FILE r]
set flow_text [read $fh]
close $fh

if {![regexp {# --- metrics procs begin ---(.*?)# --- metrics procs end ---} $flow_text -> proc_body]} {
  puts "ERROR: metric proc markers not found in $FLOW_FILE"
  exit 1
}
eval $proc_body

set LOG_DIR [file join $OUT_DIR logs]
file mkdir $LOG_DIR

set xpr [file join $PROJECT_DIR "$PROJECT_NAME.xpr"]
if {![file exists $xpr]} {
  puts "ERROR: no project at $xpr"
  exit 1
}
open_project $xpr

foreach {run_name stage} {synth_1 synth impl_1 impl} {
  if {[catch {open_run $run_name} err]} {
    puts "WARNING: could not open $run_name: $err"
    continue
  }
  write_metrics $run_name $stage $OUT_DIR $FPGA_PART
}

set img_dir [file join $PROJECT_DIR "$PROJECT_NAME.runs" impl_1]
foreach f [glob -nocomplain -directory $img_dir *.pdi *.bit *.mcs] {
  puts "device image: $f"
  file copy -force $f $OUT_DIR
}

puts "EXTRACT_OK"
exit 0
