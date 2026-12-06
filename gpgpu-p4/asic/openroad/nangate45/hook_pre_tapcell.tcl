# ---------------------------------------------------------------------------
# PRE_TAPCELL hook for the minimal GPU floorplan on nangate45.
#
# Problem
#   The 318 FakeRAM macros are placed by rtl_macro_placer with a 6 um base
#   halo, so the macro array sits 5.87-6.01 um from every core edge.  The
#   PDN grid keeps a 2.0 um halo around each macro, which leaves a ~4 um
#   channel between that halo and the core boundary.  metal4 straps do not
#   fit in it, and pdngen cannot repair it either: repairing a channel means
#   growing the macro halo until the channel disappears, and pdngen refuses
#   to grow a halo over a standard-cell row (PDN-0008).  The run then stops
#   with PDN-0179 "Unable to repair all channels".
#
#   Rows are not cut by flow/scripts/tapcell.tcl here, because the nangate45
#   platform sets TAPCELL_TCL; they are cut by the tapcell command itself
#   with its default 2 um halo, which is exactly why they block the repair.
#
# Fix
#   Re-cut the rows with a halo slightly larger than the macro placement
#   halo, before tapcell insertion.  No row is then left inside a
#   macro-to-boundary channel, so pdngen can grow the halo and close it.
#   Between two macros the row area removed here is the same area the
#   placement halo already keeps empty, so the loss is limited to the
#   boundary channels.
#
# This hook changes the floorplan only.  It does not touch the RTL, the
# netlist, the SDC or the PDN grid definition.
# ---------------------------------------------------------------------------

set cut_margin_um 0.2

set block [ord::get_db_block]

set halo_x 6.0
set halo_y 6.0
if { [info exists ::env(MACRO_PLACE_HALO)] } {
  lassign $::env(MACRO_PLACE_HALO) env_x env_y
  if { $env_x ne "" } { set halo_x $env_x }
  if { $env_y ne "" } { set halo_y $env_y }
}
set cut_x [expr {$halo_x + $cut_margin_um}]
set cut_y [expr {$halo_y + $cut_margin_um}]

set rows_before [llength [$block getRows]]
puts "PRE_TAPCELL hook: cut_rows -halo_width_x $cut_x -halo_width_y $cut_y (rows before: $rows_before)"
cut_rows -halo_width_x $cut_x -halo_width_y $cut_y
set rows_after [llength [$block getRows]]
puts "PRE_TAPCELL hook: rows after: $rows_after"
