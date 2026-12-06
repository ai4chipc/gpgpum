# =============================================================================
# v80_gpu_bringup.xdc -- constraints of the GPU bring-up build (Alveo V80).
#
# What this file deliberately does NOT contain:
#
#   * no create_clock.  The only clock of this configuration is the PL
#     reference clock of the Versal PS (CIPS pl0_ref_clk, 100 MHz), and IP
#     Integrator writes the create_clock for it when the block design is
#     generated.  Declaring a second clock on the same net would be a
#     constraint conflict, not a tighter target.
#   * no PACKAGE_PIN / IOSTANDARD.  The design drives no board pin: the V80
#     board part installed on this machine exposes no user LED and this
#     configuration has no PCIe, so every signal of the design is internal.
#   * no set_clock_groups.  The GPU, the register block, the device memory and
#     the stand-in host all run on that single PS clock, so there is exactly
#     one clock domain and nothing to declare asynchronous.
#
# That is the honest state of the bring-up configuration: the clock and reset
# plan in fpga/xilinx/plan/clock_reset_plan.md describes three domains
# (100 MHz control, 500 MHz core, 200 MHz memory) produced by a platform
# Clocking Wizard.  That plan is NOT implemented here, because it needs the
# vendor clocking IP plus a CDC analysis of every crossing, and neither is
# needed to prove that the GPU synthesises, places, routes and produces a
# device image on this device.  The production constraints are in
# v80_gpu_aved.xdc.
#
# Original work for the independent CUDA-compatible GPGPU project.
# =============================================================================

# The design is fully synchronous to the PS clock; nothing to constrain.
