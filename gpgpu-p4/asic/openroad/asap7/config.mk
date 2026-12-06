# -----------------------------------------------------------------------------
# ORFS design configuration template -- ASAP7 (predictive 7 nm PDK).
#
# Copy this file next to the design and adapt it, or keep it here and drive it
# through the environment.  Inputs:
#
#   GPGPU_DESIGN_NAME  top module name            (required)
#   GPGPU_RTL_FILES    space separated RTL files   (required)
#   GPGPU_CLK_PERIOD   clock period in ps          (optional, see constraint.sdc)
#
# Run it with:
#   asic/openroad/run_orfs.sh --platform asap7 \
#       --config asic/openroad/asap7/config.mk \
#       --design-home asic/openroad/asap7
# -----------------------------------------------------------------------------

export DESIGN_NAME     = $(GPGPU_DESIGN_NAME)
export DESIGN_NICKNAME = $(GPGPU_DESIGN_NAME)
export PLATFORM        = asap7

# The ASAP7 platform defaults to the best case (BC) corner.  Use the typical
# corner for representative reporting.
export CORNER = TC

export VERILOG_FILES = $(GPGPU_RTL_FILES)

export SDC_FILE = $(DESIGN_HOME)/constraint.sdc

# SystemVerilog frontend (yosys-slang plugin in the container image).
export SYNTH_HDL_FRONTEND = slang

# --- SRAM macros -----------------------------------------------------------
# FakeRAM 2.0 modelling macro for ASAP7: 256 deep x 32 wide, 2 banks.
# Liberty + LEF only, no GDS (GDS_ALLOW_EMPTY=fakeram.* on this platform).
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/NLDM/fakeram7_256x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram7_256x32.lef

# Wrapper selection: -DGPGPU_SRAM_MACRO=<module> makes gpgpu_sram_1rw
# instantiate the macro instead of inferring a flip-flop memory.
export VERILOG_DEFINES = -DGPGPU_SRAM_MACRO=fakeram7_256x32

# --- floorplan / placement -------------------------------------------------
export CORE_UTILIZATION       ?= 50
export PLACE_DENSITY_LB_ADDON = 0.20
export TNS_END_PERCENT         = 100
export SYNTH_REPEATABLE_BUILD  = 1
