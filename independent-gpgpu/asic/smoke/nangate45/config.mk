# -----------------------------------------------------------------------------
# ORFS design configuration -- ASIC flow smoke test on Nangate45.
#
# This configuration exists to validate the Yosys + OpenROAD flow environment.
# It is NOT a GPU configuration.  The GPU uses the template in
# asic/openroad/nangate45/config.mk instead.
# -----------------------------------------------------------------------------

export DESIGN_NAME     = smoke_top
export DESIGN_NICKNAME = smoke
export PLATFORM        = nangate45

# Source files.  DESIGN_HOME points at asic/smoke/ (set by the wrapper).
export VERILOG_FILES = $(DESIGN_HOME)/rtl/smoke_top.sv \
                       $(DESIGN_HOME)/rtl/gpgpu_sram_1rw.sv

export SDC_FILE = $(DESIGN_HOME)/nangate45/constraint.sdc

# SystemVerilog frontend.  The container ships the yosys-slang plugin, so the
# native Yosys read_verilog frontend (which only understands a small subset of
# SystemVerilog) is not needed.
export SYNTH_HDL_FRONTEND = slang

# SRAM macro: FakeRAM 2.0 modelling macro for Nangate45, 64 deep x 32 wide.
# ADDITIONAL_LIBS/ADDITIONAL_LEFS make Yosys treat the macro as a black box
# and OpenROAD link it against the liberty / physical views.
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_64x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_64x32.lef

# Select the macro instantiation inside the gpgpu_sram_1rw wrapper.
export VERILOG_DEFINES  = -DGPGPU_SRAM_MACRO=fakeram45_64x32
# fakeram45_* exposes a per-bit write mask input.
export VERILOG_DEFINES += -DGPGPU_SRAM_WRITE_MASK

# RAM geometry of the smoke design (must match the macro geometry).
export VERILOG_TOP_PARAMS = RAM_DEPTH 64 RAM_WIDTH 32 DATA_WIDTH 32

# Synthesis delay target in picoseconds.  ORFS derives this from the SDC, but
# the SDC period for Nangate45 is in nanoseconds, so set it explicitly.
export ABC_CLOCK_PERIOD_IN_PS = 2000

# Floorplan / placement.
# The smoke design is tiny (about 2.2 k um^2 of cells) but the SRAM macro is
# 20.14 x 61.60 um, so an explicit die and core area is used: a utilisation
# driven core would be too small to hold the macro plus its halo.
export DIE_AREA  = 0 0 70 100
export CORE_AREA = 2 2 68 98
export MACRO_PLACE_HALO        = 4 4
export PLACE_DENSITY_LB_ADDON = 0.20
export TNS_END_PERCENT         = 100
export SYNTH_REPEATABLE_BUILD  = 1
