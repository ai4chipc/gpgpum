# -----------------------------------------------------------------------------
# hook_global_route.tcl -- step hook of 5_1_grt.
#
# global_route.tcl calls repair_design_helper and then repair_timing_helper,
# both inside "if { !$::env(SKIP_INCREMENTAL_REPAIR) }", so 5_1 needs both hooks
# of this directory:
#
#   hook_skip_repair_design.tcl  replaces repair_design_helper with a no-op,
#                                because repair_design does not terminate on
#                                this netlist.
#   hook_cap_repair_timing.tcl   appends the -max_passes / -max_iterations
#                                bounds that ORFS does not forward.  The CTS
#                                step plateaus at WNS -53.5 ns with an endpoint
#                                TNS of -2.64e6 ns, and the same pass over
#                                global route parasitics would plateau the same
#                                way.
#
# source_step_tcl takes a single file, so this file sources the two hooks in
# the order global_route.tcl calls them.  PRE_RESIZE_TCL keeps pointing at
# hook_skip_repair_design.tcl alone, because 3_4_place_resized does not call
# repair_timing_helper while ENABLE_PLACE_REPAIR_TIMING is 0.
# -----------------------------------------------------------------------------

set _gpgpu_hook_dir [file dirname [info script]]
if { $_gpgpu_hook_dir eq "" || $_gpgpu_hook_dir eq "." } {
  if { [info exists ::env(DESIGN_HOME)] } {
    set _gpgpu_hook_dir $::env(DESIGN_HOME)
  }
}
source [file join $_gpgpu_hook_dir hook_skip_repair_design.tcl]
source [file join $_gpgpu_hook_dir hook_cap_repair_timing.tcl]
