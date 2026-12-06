# =============================================================================
# smoke_bd.tcl -- block design for the FPGA bring-up design (Alveo V80).
#
# On Versal the PL only exists when the design contains a CIPS IP instance
# (Vivado DRC CIPS-1: "Versal designs must contain a CIPS IP in the netlist
# hierarchy to function properly").  Without it place_design fails with
# "ERROR: [Place 30-494] The design is empty".
#
# The block design therefore contains only the vendor CIPS and exports the
# PL clock and the PL reset as ports.  The RTL top level (smoke_platform_top)
# instantiates the generated wrapper and our own core.
#
#   cips (versal_cips) --- pl_clk  (m_axi_lpd_aclk / pl0_ref_clk) --> pl_clk
#                      --- pl_rstn (pl0_resetn)                   --> pl_rstn
#
# The clock is generated inside the PS, so no board pin is used and IP
# Integrator creates the clock constraint automatically.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

set here [file dirname [file normalize [info script]]]
source [file join $here versal_cips_config.tcl]

set bd_name smoke_bd

create_bd_design $bd_name
current_bd_design $bd_name

set cips [create_versal_cips [current_bd_instance .] cips]

if {[llength [get_bd_pins -quiet cips/m_axi_lpd_aclk]] == 0} {
  error "CIPS has no m_axi_lpd_aclk output - the PL reference clock cannot be generated"
}

# PL clock and PL reset as block design output ports
create_bd_port -dir O -type clk pl_clk
create_bd_port -dir O -type rst pl_rstn

connect_bd_net -net pl_clk [get_bd_pins cips/m_axi_lpd_aclk] \
                           [get_bd_pins cips/pl0_ref_clk] \
                           [get_bd_ports pl_clk]
connect_bd_net -net pl_rstn [get_bd_pins cips/pl0_resetn] \
                            [get_bd_ports pl_rstn]

validate_bd_design
save_bd_design

add_files -norecurse [make_wrapper -files [get_files "$bd_name.bd"] -top]
puts "BD_OK $bd_name"
