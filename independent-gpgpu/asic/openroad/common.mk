# -----------------------------------------------------------------------------
# Shared configuration for the per-platform ORFS wrappers.
#
# Included by asic/openroad/<pdk>/Makefile.  Override the design inputs on
# the command line, for example:
#
#   make DESIGN_NAME=gpu_top \
#        RTL_FILES="$(pwd)/rtl/top/gpu_top.sv $(pwd)/rtl/core/core.sv" \
#        CLOCK_PERIOD=2.0
# -----------------------------------------------------------------------------

# Repository root (asic/openroad/common.mk -> ../../ )
GPGPU_ROOT ?= $(abspath $(dir $(lastword $(MAKEFILE_LIST)))/../..)

# Pinned container image that holds Yosys, OpenROAD and ORFS.
ORFS_IMAGE ?= openroad/orfs:26Q3-52-gc90beac09

RUN_ORFS ?= $(GPGPU_ROOT)/asic/openroad/run_orfs.sh

# Number of OpenROAD worker threads (ORFS NUM_CORES -> "-threads").  The EDA
# server is shared, so keep this modest.
NUM_CORES ?= 8

# --- design inputs ---------------------------------------------------------
DESIGN_NAME  ?= gpu_top
RTL_FILES    ?=
# Clock period in the platform liberty time unit (ns for nangate45, ps for
# asap7).  When empty the value baked into constraint.sdc is used.
CLOCK_PERIOD ?=
TARGET       ?= all
WORK         ?= $(GPGPU_ROOT)/asic/work/$(PLATFORM)/$(DESIGN_NAME)

export ORFS_IMAGE
export GPGPU_DESIGN_NAME = $(DESIGN_NAME)
ifneq ($(strip $(RTL_FILES)),)
export GPGPU_RTL_FILES = $(RTL_FILES)
endif
ifneq ($(strip $(CLOCK_PERIOD)),)
export GPGPU_CLK_PERIOD = $(CLOCK_PERIOD)
endif
