#!/usr/bin/env tcl
# =============================================================================
# vivado_flow.tcl -- parameterised synthesis / implementation / device image.
#
# Usage:
#   vivado -mode batch -source vivado_flow.tcl -tclargs <config.tcl> <stage>
#
#   stage:  synth      run synthesis only
#           impl       synthesis + place & route (route_design)
#           bitstream  synthesis + place & route + device image (PDI)
#           all        alias of bitstream
#
# The config file is a Tcl fragment that may set:
#   PROJECT_NAME, FPGA_PART, TOP_MODULE, RTL_FILES, XDC_FILES, OUT_DIR,
#   PROJECT_DIR, RUN_JOBS, BOARD_PART, BOARD_REPO, CLOCK_PERIOD_NS,
#   VERILOG_DEFINES, BD_TCL, DONT_TOUCH_FILTER
#
# Relative paths in RTL_FILES / XDC_FILES are resolved against the directory
# that contains the config file, so a checkout is relocatable.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

proc usage {} {
  puts "usage: vivado -mode batch -source vivado_flow.tcl -tclargs <config.tcl> <stage>"
  puts "  stage: synth | impl | bitstream | all"
}

if {[llength $::argv] < 2} {
  usage
  exit 1
}

set CONFIG_FILE [lindex $::argv 0]
set STAGE       [lindex $::argv 1]
if {![file exists $CONFIG_FILE]} {
  puts "ERROR: config file not found: $CONFIG_FILE"
  exit 1
}
set CONFIG_DIR [file dirname [file normalize $CONFIG_FILE]]
source $CONFIG_FILE

# ---------------------------------------------------------------- defaults ---
if {![info exists PROJECT_NAME]} { set PROJECT_NAME "gpgpu_fpga" }
if {![info exists FPGA_PART]}    { set FPGA_PART    "xcv80-lsva4737-2MHP-e-S" }
if {![info exists TOP_MODULE]}   { set TOP_MODULE   "smoke_top" }
if {![info exists RUN_JOBS]}     { set RUN_JOBS     16 }
if {![info exists BOARD_PART]}   { set BOARD_PART   "" }
if {![info exists BOARD_REPO]}   { set BOARD_REPO   "" }
if {![info exists RTL_FILES]}    { set RTL_FILES    [list] }
if {![info exists XDC_FILES]}    { set XDC_FILES    [list] }
if {![info exists BD_TCL]}      { set BD_TCL      "" }
if {![info exists DONT_TOUCH_FILTER]} { set DONT_TOUCH_FILTER "" }
if {![info exists VERILOG_DEFINES]} { set VERILOG_DEFINES [list] }
if {![info exists OUT_DIR]}      { set OUT_DIR      [file join $CONFIG_DIR build] }
if {![info exists PROJECT_DIR]}  { set PROJECT_DIR  [file join $OUT_DIR vivado_project] }

# The bash driver exports the output directory so that logs and reports land
# in the same place as the device image.
if {[info exists ::env(GPGPU_OUT_DIR)]} {
  set OUT_DIR $::env(GPGPU_OUT_DIR)
  # A configuration file may pin PROJECT_DIR, so it has to follow the override
  # as well.  Otherwise two builds that differ only in --out share one project
  # directory and the second one wipes the first with create_project -force.
  set PROJECT_DIR [file join $OUT_DIR vivado_project]
}

proc resolve_path {base p} {
  if {[file pathtype $p] eq "relative"} { return [file normalize [file join $base $p]] }
  return [file normalize $p]
}

set rtl_abs [list]
foreach f $RTL_FILES { lappend rtl_abs [resolve_path $CONFIG_DIR $f] }
set xdc_abs [list]
foreach f $XDC_FILES { lappend xdc_abs [resolve_path $CONFIG_DIR $f] }

file mkdir $OUT_DIR
file mkdir $PROJECT_DIR

set LOG_DIR [file join $OUT_DIR logs]
file mkdir $LOG_DIR

puts "=========================================================="
puts " config      : $CONFIG_FILE"
puts " part        : $FPGA_PART"
puts " top         : $TOP_MODULE"
puts " stage       : $STAGE"
puts " out dir     : $OUT_DIR"
puts "=========================================================="

# AMD board parts are not shipped with the Vivado installation; the board
# repository has to be registered explicitly when one is used.
if {$BOARD_REPO ne ""} {
  puts "board repo  : $BOARD_REPO"
  set_param board.repoPaths $BOARD_REPO
}

create_project -force $PROJECT_NAME $PROJECT_DIR -part $FPGA_PART
if {$BOARD_PART ne ""} { set_property board_part $BOARD_PART [current_project] }
if {[llength $rtl_abs] > 0} { add_files -norecurse $rtl_abs }

# Verilog defines.  They have to be attached to the sources fileset before the
# compile order is computed, otherwise the GPGPU_FPGA_MEM guard in
# rtl/technology/fpga/ leaves both FPGA memory wrappers empty and every
# instantiation of gpu_sram_1rw / gpu_sram_1r1w fails with Synth 8-439.
proc apply_verilog_defines {} {
  global VERILOG_DEFINES
  if {[llength $VERILOG_DEFINES] == 0} { return }
  set_property verilog_define $VERILOG_DEFINES [get_filesets sources_1]
  puts "verilog defines: [get_property verilog_define [get_filesets sources_1]]"
}
apply_verilog_defines

set_property top $TOP_MODULE [current_fileset]
if {[llength $xdc_abs] > 0} { add_files -norecurse -fileset constrs_1 $xdc_abs }
update_compile_order -fileset sources_1
update_compile_order -fileset constrs_1

# ----------------------------------------------------------------- block design --
# On Versal the PL only exists when the design contains a CIPS IP instance, so
# the bring-up design and the GPU platform are assembled as block designs.
if {$BD_TCL ne ""} {
  set bd_file [resolve_path $CONFIG_DIR $BD_TCL]
  puts "block design script: $bd_file"
  source $bd_file
  # make_wrapper may change the top - restore the configured top level
  set_property top $TOP_MODULE [current_fileset]
  # generating the block design can reset fileset properties; re-apply
  apply_verilog_defines
  update_compile_order -fileset sources_1
}

# --------------------------------------------------------------- dont touch --
# Project owned cells that have no observable output (the V80 board part has no
# user LED) are deleted by the optimiser.  The hook marks them so that the
# resource and timing reports of the bring-up design are meaningful.
if {$DONT_TOUCH_FILTER ne ""} {
  set hook_file [file join $LOG_DIR dont_touch.tcl]
  set fh [open $hook_file w]
  puts $fh "# generated by vivado_flow.tcl - do not edit"
  puts $fh "set cells \[get_cells -hierarchical -filter {NAME =~ *$DONT_TOUCH_FILTER*}\]"
  puts $fh "if {\[llength \$cells\] > 0} { set_property DONT_TOUCH true \$cells }"
  close $fh
  set_property STEPS.OPT_DESIGN.TCL.PRE $hook_file [get_runs impl_1]
  puts "dont_touch hook: $hook_file (filter $DONT_TOUCH_FILTER)"
}

proc check_run {run} {
  set st [get_property STATUS [get_runs $run]]
  puts "run $run status: $st"
  if {[string match "*Error*" $st] || [string match "*Canceled*" $st] || [string match "*OutOfMemory*" $st]} {
    error "run $run failed: $st"
  }
}

proc do_synth {} {
  global RUN_JOBS
  launch_runs synth_1 -jobs $RUN_JOBS
  wait_on_run synth_1
  check_run synth_1
}

set HAVE_IMPL 0
switch -- $STAGE {
  synth {
    do_synth
  }
  impl {
    do_synth
    launch_runs impl_1 -to_step route_design -jobs $RUN_JOBS
    wait_on_run impl_1
    check_run impl_1
    set HAVE_IMPL 1
  }
  bitstream -
  all {
    do_synth
    launch_runs impl_1 -to_step write_device_image -jobs $RUN_JOBS
    wait_on_run impl_1
    check_run impl_1
    set HAVE_IMPL 1
  }
  default {
    usage
    exit 1
  }
}

# ------------------------------------------------------------- reporting ---
# Project spec section 11 asks for LUT / FF / BRAM / URAM / DSP, the achieved
# frequency and WNS / TNS.  Vivado only writes those into free-form reports,
# so the numbers are read back out of the report text and written to
# fpga_metrics_<stage>.txt next to the raw reports.  A row that cannot be
# parsed is recorded as n/a; nothing is guessed.
#
# extract_metrics.tcl reuses the procs between the two markers below, so keep
# the markers intact and keep the region self-contained.

# --- metrics procs begin ---
proc report_cell {file labels} {
  if {![file exists $file]} { return "n/a" }
  set fh [open $file r]
  set val "n/a"
  while {[gets $fh line] >= 0} {
    if {![regexp {^\|\s*([^|]+?)\s*\|\s*([0-9][0-9.,]*)\s*\|} $line -> name num]} { continue }
    foreach l $labels {
      if {[string match "*$l*" $name]} { set val $num; break }
    }
    if {$val ne "n/a"} { break }
  }
  close $fh
  return $val
}

proc report_wns_tns {file} {
  if {![file exists $file]} { return {n/a n/a} }
  set fh [open $file r]
  set lines [split [read $fh] "\n"]
  close $fh
  set wns "n/a"
  set tns "n/a"
  for {set i 0} {$i < [llength $lines]} {incr i} {
    if {![string match "WNS(ns)*" [string trimleft [lindex $lines $i]]]} { continue }
    for {set j [expr {$i + 1}]} {$j < [llength $lines] && $j <= $i + 8} {incr j} {
      set l [string trim [lindex $lines $j]]
      if {[regexp {^(-?[0-9]+\.[0-9]+|-?[0-9]+)\s+(-?[0-9]+\.[0-9]+|-?[0-9]+)\s+([0-9]+)\s+([0-9]+)} $l -> a b c d]} {
        set wns $a
        set tns $b
        break
      }
    }
    break
  }
  return [list $wns $tns]
}

proc write_metrics {run_name stage out_dir part} {
  global LOG_DIR
  set util_file [file join $LOG_DIR "utilization_$stage.rpt"]
  set tmg_file  [file join $LOG_DIR "timing_summary_$stage.rpt"]
  catch {report_utilization -file $util_file}
  catch {report_timing_summary -file $tmg_file}
  # each label list has to be built with [list]; a brace-quoted group would be
  # re-split into single words by foreach and match far too much
  set luts [report_cell $util_file [list "CLB LUTs" "LUTs"]]
  # Versal names the row "Registers" (with "Register as Flip Flop" and
  # "Register as Latch" underneath); 7 series and UltraScale name it
  # "Slice Registers" / "CLB Registers".  "Registers" is listed first so that
  # the Versal row wins; it also matches the other two spellings.
  set ffs  [report_cell $util_file [list "Registers" "CLB Registers" "Slice Registers"]]
  set bram [report_cell $util_file [list "Block RAM Tile"]]
  set uram [report_cell $util_file [list "URAM"]]
  set dsps [report_cell $util_file [list "DSPs" "DSP"]]
  lassign [report_wns_tns $tmg_file] wns tns
  set clk "n/a"
  set per "n/a"
  set fmax "n/a"
  set clks [get_clocks -quiet]
  if {[llength $clks] > 0} {
    set c [lindex $clks 0]
    set clk [get_property NAME $c]
    set per [get_property PERIOD $c]
    if {[string is double -strict $per] && [string is double -strict $wns]} {
      # slack = period - WNS (WNS is negative when the design misses the
      # constraint), so the achievable period is period - WNS
      set fmax [format "%.3f" [expr {1000.0 / ($per - $wns)}]]
    }
  }
  set out_file [file join $out_dir "fpga_metrics_$stage.txt"]
  set fh [open $out_file w]
  puts $fh "stage             : $stage"
  puts $fh "run               : $run_name"
  puts $fh "part              : $part"
  puts $fh "clock             : $clk"
  puts $fh "clock_period_ns   : $per"
  puts $fh "luts              : $luts"
  puts $fh "flip_flops        : $ffs"
  puts $fh "block_ram_tiles   : $bram"
  puts $fh "uram              : $uram"
  puts $fh "dsps              : $dsps"
  puts $fh "wns_ns            : $wns"
  puts $fh "tns_ns            : $tns"
  puts $fh "achieved_freq_mhz : $fmax"
  puts $fh "utilization_rpt   : $util_file"
  puts $fh "timing_rpt        : $tmg_file"
  close $fh
  puts "metrics ($stage): luts=$luts ff=$ffs bram=$bram uram=$uram dsp=$dsps wns=$wns tns=$tns fmax=$fmax"
}
# --- metrics procs end ---

# synthesis always runs, so its reports are always produced
if {[catch {open_run synth_1} err]} {
  puts "WARNING: could not open synth_1: $err"
} else {
  write_metrics synth_1 synth $OUT_DIR $FPGA_PART
}

if {$HAVE_IMPL} {
  if {[catch {open_run impl_1} err]} {
    puts "WARNING: could not open impl_1: $err"
  } else {
    catch {report_drc -file [file join $LOG_DIR drc.rpt]}
    catch {report_clock_utilization -file [file join $LOG_DIR clock_utilization.rpt]}
    write_metrics impl_1 impl $OUT_DIR $FPGA_PART
    catch {write_hw_platform -force -fixed -minimal [file join $OUT_DIR "$TOP_MODULE.xsa"]}
  }
  set img_dir [file join $PROJECT_DIR "$PROJECT_NAME.runs" impl_1]
  foreach f [glob -nocomplain -directory $img_dir *.pdi *.bit *.mcs] {
    puts "device image: $f"
    file copy -force $f $OUT_DIR
  }
}

puts "FLOW_OK stage=$STAGE"
exit 0
