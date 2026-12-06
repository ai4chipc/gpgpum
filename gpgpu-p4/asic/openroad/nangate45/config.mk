# -----------------------------------------------------------------------------
# ORFS design configuration template -- Nangate45 (45 nm open source PDK).
#
# Copy this file next to the design and adapt it, or keep it here and drive it
# through the environment.  Inputs:
#
#   GPGPU_DESIGN_NAME  top module name            (required)
#   GPGPU_RTL_FILES    space separated RTL files   (required)
#   GPGPU_CLK_PERIOD   clock period in ns          (optional, see constraint.sdc)
#
# Run it with:
#   asic/openroad/run_orfs.sh --platform nangate45 \
#       --config asic/openroad/nangate45/config.mk \
#       --design-home asic/openroad/nangate45
# -----------------------------------------------------------------------------

export DESIGN_NAME     = $(GPGPU_DESIGN_NAME)
export DESIGN_NICKNAME = $(GPGPU_DESIGN_NAME)
export PLATFORM        = nangate45

export VERILOG_FILES = $(GPGPU_RTL_FILES)

export SDC_FILE = $(DESIGN_HOME)/constraint.sdc

# SystemVerilog frontend.  The container image ships the yosys-slang plugin
# (slang.so), so SystemVerilog sources are parsed by slang.  The built-in
# Yosys read_verilog frontend only understands a small subset of
# SystemVerilog and is not used for the GPU sources.
export SYNTH_HDL_FRONTEND = slang

# --- SRAM macros -----------------------------------------------------------
# Every SRAM macro used by the design needs a liberty view (ADDITIONAL_LIBS),
# a physical view (ADDITIONAL_LEFS) and a GDS view when a real macro exists.
# FakeRAM ships liberty + LEF only: there is no GDS, so ORFS is configured with
# GDS_ALLOW_EMPTY=fakeram.* for this platform.  See asic/macros/README.md.
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_64x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_64x32.lef

# Wrapper selection: -DGPGPU_SRAM_MACRO=<module> makes gpgpu_sram_1rw
# instantiate the macro instead of inferring a flip-flop memory.
export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram45_64x32
# fakeram45_* exposes a per-bit write mask input.
export VERILOG_DEFINES += -DGPGPU_SRAM_WRITE_MASK

# --- floorplan / placement -------------------------------------------------
export CORE_UTILIZATION       ?= 50
export PLACE_DENSITY_LB_ADDON = 0.20
export TNS_END_PERCENT         = 100
export SYNTH_REPEATABLE_BUILD  = 1
