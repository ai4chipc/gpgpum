# -----------------------------------------------------------------------------
# ORFS design configuration -- minimal GPU on Nangate45 (45 nm open PDK).
#
# Run it through scripts/synth_asic.sh, which generates the RTL configuration
# package first and passes its path in GPGPU_CFG_PKG.
#
#   scripts/synth_asic.sh minimal synth
#   scripts/synth_asic.sh minimal all
# -----------------------------------------------------------------------------

export DESIGN_NAME     = gpu_top
export DESIGN_NICKNAME = gpu_min
export PLATFORM        = nangate45

GPGPU_ROOT ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../../..)

# --- memory mapping --------------------------------------------------------
# GPGPU_MEM_MAPPING is set by scripts/synth_asic.sh:
#   fakeram      the real ASIC path; every array becomes a platform SRAM macro
#   behavioural  the RTL arrays stay behavioural (no macros at all).  This is
#                only a measuring stick for "how much of the area is logic"; it
#                is not a physical implementation.
GPGPU_MEM_MAPPING ?= fakeram

# --- RTL -------------------------------------------------------------------
# The ASIC wrappers in rtl/technology/asic/ reuse the module names of the
# behavioural arrays in rtl/technology/generic/, so with the fakeram mapping the
# two behavioural files have to leave the list.  Both flavours are guarded by
# GPGPU_ASIC_MEM, which is what keeps the generic flow and the ASIC flow on the
# same RTL.
RTL_ALL := $(shell find $(GPGPU_ROOT)/rtl -name '*.sv' | sort)
ifeq ($(GPGPU_MEM_MAPPING),fakeram)
RTL_GEN := $(filter-out $(GPGPU_ROOT)/rtl/technology/generic/gpu_sram_1rw.sv \
                     $(GPGPU_ROOT)/rtl/technology/generic/gpu_sram_1r1w.sv, \
                     $(RTL_ALL))
else
RTL_GEN := $(RTL_ALL)
endif

export VERILOG_FILES = $(GPGPU_CFG_PKG) $(RTL_GEN)

export SDC_FILE = $(DESIGN_HOME)/constraint.sdc

# The container image ships the yosys-slang plugin; the built-in read_verilog
# frontend only understands a small subset of SystemVerilog.
export SYNTH_HDL_FRONTEND = slang

# Select the FakeRAM mapping of the memory wrappers.
ifeq ($(GPGPU_MEM_MAPPING),fakeram)
export VERILOG_DEFINES = -DGPGPU_ASIC_MEM
endif

# Flat by default; scripts/synth_asic.sh --hier sets GPGPU_SYNTH_HIERARCHICAL=1.
GPGPU_SYNTH_HIERARCHICAL ?= 0
export SYNTH_HIERARCHICAL = $(GPGPU_SYNTH_HIERARCHICAL)

# --- SRAM macros -----------------------------------------------------------
# Every macro the minimal configuration instantiates needs a liberty view and a
# physical view.  FakeRAM has no GDS, so the final database carries an empty
# cell for each macro and is not manufacturable; see asic/macros/README.md.
#
#   fakeram45_32x64    register file bank (NUM_WARPS*SLICES rows of XLEN bits)
#   fakeram45_1024x32  shared memory bank, two per 64 bit bank
#   fakeram45_128x32   L1D tag array, two per 40 bit entry
#   fakeram45_128x256  L1D data array, two per 512 bit line
#   fakeram45_256x48   L2 tag array, one per 40 bit entry
#   fakeram45_256x96   L2 data array, five per 512 bit line
#   fakeram45_256x32   L2 data array, one per 512 bit line
export ADDITIONAL_LIBS = $(PLATFORM_DIR)/lib/fakeram45_32x64.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_1024x32.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_128x32.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_128x256.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_256x48.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_256x96.lib \
                         $(PLATFORM_DIR)/lib/fakeram45_256x32.lib

export ADDITIONAL_LEFS = $(PLATFORM_DIR)/lef/fakeram45_32x64.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_1024x32.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_128x32.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_128x256.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_256x48.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_256x96.lef \
                         $(PLATFORM_DIR)/lef/fakeram45_256x32.lef

export GDS_ALLOW_EMPTY = fakeram.*

# --- floorplan / placement -------------------------------------------------
# The macros cover about 1.23 mm2 on their own, so the platform default halo of
# 22.4 x 15.12 um would more than double the floorplan.  6 um on every side is
# enough for the pin access of these macros.
export CORE_UTILIZATION       ?= 35
export MACRO_PLACE_HALO       ?= 6 6

# --- PDN channel repair ----------------------------------------------------
# The 6 um macro placement halo leaves a ~3.8 um channel between the lowest
# macro row and the bottom core edge.  pdngen can only close such a channel
# by growing the macro halo, and it refuses to grow a halo over a standard
# cell row (PDN-0008), so the run dies with PDN-0179.  This hook deletes the
# rows inside those channels before tapcell insertion; see the header of
# hook_pre_tapcell.tcl for the full reasoning.
export PRE_TAPCELL_TCL = $(DESIGN_HOME)/hook_pre_tapcell.tcl
export PLACE_DENSITY_LB_ADDON ?= 0.20
# --- timing repair scope ----------------------------------------------------
# The 2.0 ns clock of constraint.sdc is not reachable by this design.  DC reports
# a critical path of 85.53 ns with 1744 levels of logic, and OpenSTA at the
# floorplan stage reports fmax(core_clock) = 19.53 MHz.  With the platform
# defaults (timing driven global placement, timing repair in the resize step
# and TNS_END_PERCENT = 100) the flow spends hours buffering an unreachable
# target: the timing driven resizer inside 3_3 had 836,626 nets queued and
# produced no output for 58 minutes.
#
# The three knobs below keep the netlist and the 2.0 ns SDC unchanged and only
# bound how much timing repair is attempted, so that the physical flow can
# reach GDSII.  Timing is still reported as it is, and the report states that
# it did not close.
export GPL_TIMING_DRIVEN          = 0
export ENABLE_PLACE_REPAIR_TIMING = 0
export TNS_END_PERCENT            = 10
export SYNTH_REPEATABLE_BUILD  = 1

# --- design repair scope ----------------------------------------------------
# repair_design does not terminate on this netlist: it stalls after 740,000 of
# its 901,177 queued nets with one core busy and no output.  The measurements
# and the reasoning are in the header of hook_skip_repair_design.tcl.  ORFS
# 26Q3-52-gc90beac09 has no variable that skips or bounds the pass, so the two
# step hooks below replace repair_design_helper with a no-op for
# 3_4_place_resized and 5_1_grt, which are the two steps that call it.
#
# Consequence: no slew, capacitance or fanout repair is done at placement or at
# global route.  The netlist, the floorplan and the 2.0 ns SDC are unchanged and
# timing is still reported as it is, so the report can state that the max slew
# and max capacitance violations of the final database are those of the
# unrepaired netlist.
#
# GPGPU_REPAIR_DESIGN=1 in the environment restores the stock behaviour.
export PRE_RESIZE_TCL       = $(DESIGN_HOME)/hook_skip_repair_design.tcl
# 5_1_grt calls repair_design_helper and repair_timing_helper, so it needs both
# hooks; hook_global_route.tcl sources them in the order global_route.tcl calls
# them.  PRE_RESIZE_TCL stays on hook_skip_repair_design.tcl alone because
# 3_4_place_resized does not call repair_timing_helper while
# ENABLE_PLACE_REPAIR_TIMING is 0.
export PRE_GLOBAL_ROUTE_TCL = $(DESIGN_HOME)/hook_global_route.tcl

# --- CTS timing repair scope ------------------------------------------------
# TNS_END_PERCENT = 10 still leaves repair_timing running in 4_1_cts, and on
# this netlist that pass plateaus: about 40 minutes after the step started it
# had reached iteration 650 with WNS -53.5 ns and an endpoint TNS of -2.64e6 ns,
# moving by 5.1 % over the preceding 390 iterations.  It holds the flow in CTS,
# so 6_final.gds is never produced.
#
# repair_timing itself accepts -max_passes and -max_iterations, but
# repair_timing_helper does not forward them; hook_cap_repair_timing.tcl wraps
# the proc and appends them.  The hook is inert unless one of the two variables
# below is a positive integer, so setting neither keeps the stock behaviour.
export PRE_CTS_TCL = $(DESIGN_HOME)/hook_cap_repair_timing.tcl
export GPGPU_REPAIR_TIMING_MAX_PASSES     ?= 0
export GPGPU_REPAIR_TIMING_MAX_ITERATIONS ?= 0

# --- synthesis deviation: skip the platform full-adder extraction ----------
# The nangate45 platform sets ADDER_MAP_FILE ?= $(PLATFORM_DIR)/cells_adders.v,
# which makes flow/scripts/synth.tcl run `extract_fa` + `techmap -map <adders>`.
# On the minimal configuration that pass did not finish in 75 minutes of wall
# clock on the 52,173 cell post-elaboration netlist (Yosys 0.64, constant
# ~15 GB RSS, single threaded), so it is switched off here.  Setting the
# variable empty is the supported way to do that: synth.tcl guards the whole
# block with env_var_exists_and_non_empty.
#
# Consequence, stated so it is not mistaken for a platform default: the netlist
# no longer contains the platform FA_X1/HA_X1 cells that extract_fa + techmap
# would have inferred, and adder area is whatever ABC picks from the liberty
# instead.  Nothing else in the flow changes; the RTL and the SDC are the same.
export ADDER_MAP_FILE =

# --- skip the timing repair of CTS and of global route ----------------------
# Chosen on 2026-12-06 so that the flow can reach GDSII.  Both steps are
# skipped entirely:
#   SKIP_CTS_REPAIR_TIMING   4_1_cts does not call repair_timing_helper
#   SKIP_INCREMENTAL_REPAIR  5_1_grt calls neither repair_design_helper nor
#                             repair_timing_helper
# The netlist, the clock tree, the floorplan and the 2.0 ns SDC are unchanged,
# so the report states the timing of the design as it is.  The step hooks
# above stay in place; they are simply never called while these two variables
# are 1.
export SKIP_CTS_REPAIR_TIMING  = 1
export SKIP_INCREMENTAL_REPAIR = 1

# --- global route: accept the congestion that is left ----------------------
# The congestion of this design sits on the data buses of the SRAM macros:
# the 20,000 entries of congestion-5.rpt are almost all macro_rdata,
# bank_rdata and rf_wdata nets, with a per GCell overflow of 1 to 10 tracks.
# The router does not remove it.  The run of 2026-12-06 spent 4.6 hours on
# extra iterations 1 to 14 of 30 at about 20 minutes each and was still
# congested; after the last iteration global_route errors out, so the step
# cannot finish on its own.
#
# -allow_congestion lets the step finish with the overflow that is left.  The
# guides, the netlist, the floorplan and the 2.0 ns SDC are unchanged; the
# report has to state that the global route finished with congestion and what
# the detailed route then makes of it.
export GLOBAL_ROUTE_ARGS = -allow_congestion
