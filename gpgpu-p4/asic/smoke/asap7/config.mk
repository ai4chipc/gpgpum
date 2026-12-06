# -----------------------------------------------------------------------------
# ORFS design configuration -- ASIC flow smoke test on ASAP7.
#
# This configuration exists to validate the Yosys + OpenROAD flow environment.
# It is NOT a GPU configuration.  The GPU uses the template in
# asic/openroad/asap7/config.mk instead.
# -----------------------------------------------------------------------------

export DESIGN_NAME     = smoke_top
export DESIGN_NICKNAME = smoke
export PLATFORM        = asap7

# Typical corner: the ASAP7 platform defaults to the best case (BC) corner,
# which is not representative for reporting.
export CORNER = TC

# Source files.  DESIGN_HOME points at asic/smoke/ (set by the wrapper).
export VERILOG_FILES = $(DESIGN_HOME)/rtl/smoke_top.sv \
                       $(DESIGN_HOME)/rtl/gpgpu_sram_1rw.sv

export SDC_FILE = $(DESIGN_HOME)/asap7/constraint.sdc

# SystemVerilog frontend (yosys-slang plugin in the container image).
export SYNTH_HDL_FRONTEND = slang

# SRAM macro: FakeRAM 2.0 modelling macro for ASAP7, 256 deep x 32 wide.
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/NLDM/fakeram7_256x32.lib
export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram7_256x32.lef

# Select the macro instantiation inside the gpgpu_sram_1rw wrapper.
export VERILOG_DEFINES = -DGPGPU_SRAM_MACRO=fakeram7_256x32

# RAM geometry of the smoke design (must match the macro geometry).
export VERILOG_TOP_PARAMS = RAM_DEPTH 256 RAM_WIDTH 32 DATA_WIDTH 32

# Synthesis delay target in picoseconds (ASAP7 liberty time unit is 1 ps).
export ABC_CLOCK_PERIOD_IN_PS = 500

# Floorplan / placement.
# The smoke design is tiny (about 0.4 k um^2 of cells) while the SRAM macro
# (fakeram7_256x32) is 8.36 x 42.00 um, so an explicit die and core area is
# used: a utilisation driven core would be too small for macro plus halo.
export DIE_AREA  = 0 0 60 70
export CORE_AREA = 2 2 58 68
export MACRO_PLACE_HALO        = 4 4
export PLACE_DENSITY_LB_ADDON = 0.20
export TNS_END_PERCENT         = 100
export SYNTH_REPEATABLE_BUILD  = 1
