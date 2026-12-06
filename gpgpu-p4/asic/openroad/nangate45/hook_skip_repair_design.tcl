# -----------------------------------------------------------------------------
# hook_skip_repair_design.tcl -- bound the design repair of the ORFS resize and
# global route steps.
#
# Sourced through PRE_RESIZE_TCL (3_4_place_resized) and PRE_GLOBAL_ROUTE_TCL
# (5_1_grt), that is, before resize.tcl and global_route.tcl call
# repair_design_helper.
#
# Why this exists
# ---------------
# repair_design queues every signal net of the design (901,177 of them on this
# netlist; the two it leaves out are VDD and VSS) and repairs the ones that
# violate the maximum slew or the maximum capacitance.  On this design the pass
# does not terminate.  It walks 740,000 nets in about eight minutes, and then
# stops producing output while one core stays busy, with 161,177 nets still
# queued.  The pass is deterministic, so running it again with the same input
# and the same arguments stalls at the same net.
#
# ORFS 26Q3-52-gc90beac09 has no environment variable that skips or bounds
# repair_design: the repair_design_helper of util.tcl only forwards CAP_MARGIN,
# SLEW_MARGIN and MATCH_CELL_FOOTPRINT, and none of those bound the iteration.
# The supported extension point is the step hook, and Tcl lets a hook replace
# the proc that the step is about to call, which is what this file does.
#
# Two workarounds that do not work, measured so that they are not tried again
# -----------------------------------------------------------------------
# * Deleting nets from the database does not shrink the queue.  Destroying the
#   2,000 nets at database index 739,000..741,000 with odb::dbNet_destroy (block
#   net count 901,179 -> 899,179) left the first table row at 901,177 and every
#   later row identical to an unmodified control run.  The queue is therefore
#   built from the OpenSTA network view and not from the database.
# * set_dont_touch on those same 2,000 nets changes nothing either: the table is
#   byte for byte the control table at rows 100,000, 300,000, 500,000 and
#   512,000 (resized 292/2865/7201/7235, buffers 620/6727/15680/15856, nets
#   repaired 671/6316/12880/13060, remaining identical).
#
# The pass stalls at queue position 740,000 either way.  The container has no
# gdb and ptrace_scope is 1, so no stack trace could be taken: the root cause is
# not identified.  What is established is that the pass does not terminate and
# that neither the database nor the dont_touch attribute bounds it, which leaves
# not calling it as the only way to get the physical flow to GDSII.
#
# What is given up
# ----------------
# No slew, capacitance or fanout repair is done at placement or at global
# route.  The netlist, the floorplan and the SDC are unchanged, and timing is
# still reported as it is.  The max slew and max capacitance violation counts
# of the final database are therefore those of the unrepaired netlist.  This is
# recorded in docs/phase8_asic.md.
#
# Set GPGPU_REPAIR_DESIGN to a non-empty value in the environment to get the
# stock behaviour back; the hook then does nothing and the flow stalls again.
# -----------------------------------------------------------------------------

if { [info exists ::env(GPGPU_REPAIR_DESIGN)] && $::env(GPGPU_REPAIR_DESIGN) ne "" } {
  puts "\[hook\] GPGPU_REPAIR_DESIGN is set: keeping the stock repair_design_helper"
} else {
  proc repair_design_helper { } {
    puts "\[hook\] repair_design skipped: see asic/openroad/nangate45/hook_skip_repair_design.tcl"
  }
  puts "\[hook\] repair_design_helper replaced by a no-op for this step"
}