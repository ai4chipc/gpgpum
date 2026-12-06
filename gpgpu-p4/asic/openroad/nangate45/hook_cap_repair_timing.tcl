# -----------------------------------------------------------------------------
# hook_cap_repair_timing.tcl -- bound the timing repair of the ORFS CTS step.
#
# Sourced through PRE_CTS_TCL (4_1_cts), that is, before cts.tcl calls
# repair_timing_helper.
#
# Why this exists
# ---------------
# With TNS_END_PERCENT = 10 the CTS step runs
#   repair_timing -setup_margin 0 -hold_margin 0 -repair_tns 10 -verbose
# and on the minimal configuration that pass plateaus far away from the 2.0 ns
# clock of constraint.sdc.  Measured on the 2026-12-06 rerun:
#
#   iteration   WNS (ns)    StTNS (ns)     EnTNS (ns)   violating endpoints
#         0   -1010.273     -210987.0    -50968516.0            120493
#        10    -404.770     -210381.6    -19623680.0            120493
#        20    -132.458     -210109.3     -5959479.0            120493
#       260     -54.556     -203880.2     -2784794.0            120493
#       430     -53.990     -202703.1     -2643937.5            120493
#       470     -53.866     -202425.3     -2643802.0            120493
#       630     -53.517     -201654.9     -2643385.8            120493
#       640     -53.536     -201695.8     -2643406.8            120493
#       650     -53.521     -201661.5     -2643389.5            120493
#
# The pass reached iteration 650 about 40 minutes after the CTS step started.
# Between iteration 260 and 650 the endpoint TNS moved by 5.1 % and the worst
# slack by about 1 ns, and the last three rows are not monotonic.  Setup timing
# does not close: closing the remaining -2.64e6 ns at that slope is out of reach.
#
# What is NOT established is where the unbounded pass would have stopped.  It
# was interrupted at iteration 960, and nothing in the log says that it would
# have run forever; the plateau is evidence about timing, not about termination.
# The bound below is therefore a deliberate limit on how much repair time the
# CTS step may spend, not a workaround for a pass that cannot terminate.
#
# Measured effect of the bound on the result
# ------------------------------------------
# -max_passes is not a plain iteration cap: it changes how the resizer partitions
# its work, so the trajectory after the bound differs from the unbounded one.
#
#   option                    row 10 WNS   row 50 WNS   endpoint TNS   cadence
#   unbounded (interrupted)   -404.770     -57.332     -2921241.8    every 10
#   -max_passes 30            -404.770     -77.497     -3434376.0    irregular
#   -max_passes 1             not printed  not printed not printed   irregular
#                             (row 46: -568.158, endpoint TNS -20898962.0)
#
# The -max_passes 1 run also had -max_iterations 500.  Its rows are 0, 2, 5, 8,
# 22, 46, 77, ... so it never prints a row 10 or a row 50; it stalls about an
# order of magnitude above the unbounded result and must not be used.
#
# Rows 0 to 30 are identical for the unbounded run and for -max_passes 30 (cloned
# gates 0 / 3 / 13 / 23); the two diverge after that.  The bounded result is
# therefore a different, and worse, repair outcome, and the report has to state
# which one it quotes.
#
# ORFS 26Q3-52-gc90beac09 does not forward the bounds that repair_timing itself
# accepts: repair_timing_helper in util.tcl forwards only SETUP_SLACK_MARGIN,
# HOLD_SLACK_MARGIN, SETUP_MOVE_SEQUENCE, TNS_END_PERCENT, the SKIP_* flags and
# MATCH_CELL_FOOTPRINT, while the command also takes -max_passes,
# -max_iterations, -max_repairs_per_pass, -max_buffer_percent and
# -max_utilization.  The step hook is the supported extension point, so this
# file wraps the proc and appends the two iteration bounds.
#
# What is given up
# ----------------
# The CTS step stops repairing earlier than it would otherwise.  The netlist,
# the clock tree and the 2.0 ns SDC are unchanged and timing is still reported
# as it is, so the report states that setup timing did not close and by how
# much.  The worst endpoints of this design are asynchronous reset pins, which
# repair_timing cannot fix while repair_design is skipped; see
# hook_skip_repair_design.tcl and docs/phase8_asic.md.
#
# The hook does nothing unless GPGPU_REPAIR_TIMING_MAX_PASSES or
# GPGPU_REPAIR_TIMING_MAX_ITERATIONS is set to a positive integer, so the stock
# behaviour stays the default.
# -----------------------------------------------------------------------------

proc _gpgpu_repair_timing_bound { name } {
  if { ![info exists ::env($name)] } { return 0 }
  set v $::env($name)
  if { ![string is integer -strict $v] } {
    puts "\[hook\] $name is not an integer, ignoring it: $v"
    return 0
  }
  if { $v <= 0 } { return 0 }
  return $v
}

set _gpgpu_rt_passes [_gpgpu_repair_timing_bound GPGPU_REPAIR_TIMING_MAX_PASSES]
set _gpgpu_rt_iters  [_gpgpu_repair_timing_bound GPGPU_REPAIR_TIMING_MAX_ITERATIONS]

if { $_gpgpu_rt_passes == 0 && $_gpgpu_rt_iters == 0 } {
  puts "\[hook\] no repair_timing bound set: keeping the stock repair_timing_helper"
} else {
  if { [info procs _gpgpu_repair_timing_helper_orig] eq "" } {
    rename repair_timing_helper _gpgpu_repair_timing_helper_orig
  }
  proc repair_timing_helper { args } {
    set extra {}
    set passes [_gpgpu_repair_timing_bound GPGPU_REPAIR_TIMING_MAX_PASSES]
    set iters  [_gpgpu_repair_timing_bound GPGPU_REPAIR_TIMING_MAX_ITERATIONS]
    if { $passes > 0 } { lappend extra -max_passes $passes }
    if { $iters  > 0 } { lappend extra -max_iterations $iters }
    puts "\[hook\] repair_timing bounded with: $extra"
    _gpgpu_repair_timing_helper_orig {*}$args {*}$extra
  }
  puts "\[hook\] repair_timing_helper wrapped for this step"
}
