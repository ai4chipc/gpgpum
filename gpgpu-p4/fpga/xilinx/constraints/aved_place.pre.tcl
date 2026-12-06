# ----------------------------------------------------------------------------
# aved_place.pre.tcl -- place_design pre-hook of the AVED GPU build.
#
# The AVED shell ships a place.pre.tcl that does two things: it rewires the PMC
# PL IRQ so that a PCIe hot reset can trigger a full PDI reload, and it creates
# a pblock for the mha_concurrent_kernel HLS application kernel.  This build
# replaces that kernel with gpgpu_aved_kernel, so the pblock part is dropped.
# The GPU is deliberately left unconstrained: the AVED impl.xdc already pins
# base_logic and clock_reset into SLR0 with IS_SOFT FALSE, and an unconstrained
# GPU is placed by Vivado in whatever SLR space is left.  Adding a pblock here
# would only risk a placement failure if the URAM the GPU needs is not inside
# the chosen SLRs.
#
# Original work for the independent CUDA-compatible GPGPU project.  The IRQ
# rewiring below is taken from the AVED platform (AMD, MIT licence); see
# ../../THIRD_PARTY_NOTICES.md.
# ----------------------------------------------------------------------------

set PS9_IRQ_pin [get_pins -of [get_cells -hierarchical PS9_inst -filter { PARENT =~ "top_i/cips*"}] -filter { REF_PIN_NAME =~ "PMCPLIRQ[4]"}]
if {[llength ${PS9_IRQ_pin}] == 1} {
    disconnect_net -objects ${PS9_IRQ_pin}
    connect_net -hierarchical -net [get_nets -of [get_pins top_i/clock_reset/pcie_mgmt_pdi_reset/and_0/Res]] -objects ${PS9_IRQ_pin}
} else {
    puts "Unable to get PMCPLIRQ pin for Force Reset rewiring."
}

set gpu_cells [get_cells -hier -filter {NAME =~ "*gpgpu_gpu_0*"}]
puts "INFO: gpgpu_gpu_0 cells found: [llength $gpu_cells] (left unconstrained)"