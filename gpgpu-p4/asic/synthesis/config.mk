# -----------------------------------------------------------------------------
# Synthesis settings for the ASIC flow (project spec section 13).
#
# Include this file from an ORFS design configuration to get a consistent
# synthesis setup on every platform:
#
#   include $(GPGPU_ROOT)/asic/synthesis/config.mk
#
# The variables below are the ones that matter for the logical synthesis
# stage.  The technology specific cell names stay in the platform
# configuration (asic/openroad/<pdk>/config.mk and the ORFS platform files).
# -----------------------------------------------------------------------------

# --- HDL frontend ----------------------------------------------------------
# The container image ships the yosys-slang plugin, so SystemVerilog is parsed
# by slang.  The built-in Yosys read_verilog frontend only understands a small
# subset of SystemVerilog and must not be used for the GPU sources.
#   SYNTH_HDL_FRONTEND = slang

# --- SRAM macro handling ---------------------------------------------------
# A macro is mapped by instantiating the macro module in the memory wrapper
# and by listing its liberty view in ADDITIONAL_LIBS.  Yosys then keeps the
# instance as a black box and OpenROAD links it against the physical view.
# The wrapper must never rely on memory inference for a register file, shared
# memory or cache (spec section 7).

# --- technology mapping ----------------------------------------------------
# ABC is driven with a delay target in picoseconds.  ORFS derives
# ABC_CLOCK_PERIOD_IN_PS from the SDC, which is wrong by 1000x on the
# nanosecond platforms, so asic/openroad/run_orfs.sh sets it explicitly.
#   ABC_CLOCK_PERIOD_IN_PS = <period in ps>

# --- synthesis checks ------------------------------------------------------
# The synthesis log must show, for the design under test:
#   * no unresolved module (hierarchy -check passes),
#   * no illegal combinational loop,
#   * no unintended latch,
#   * no multiple driver,
#   * no unmapped logic (all cells mapped to the standard cell library),
#   * correct reset and clock enable behaviour.
# ORFS runs the "check" pass at the end of synthesis; the log of that pass is
# the evidence.
