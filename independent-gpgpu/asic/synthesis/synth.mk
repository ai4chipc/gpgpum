# -----------------------------------------------------------------------------
# Synthesis knobs for the ASIC flow (project spec section 13).
#
# This file is a make fragment.  Include it from a design configuration:
#
#   include $(GPGPU_ROOT)/asic/synthesis/synth.mk
#
# It only sets variables that are not already defined, so a design can
# override every one of them.
# -----------------------------------------------------------------------------

# Use the slang frontend for SystemVerilog sources.
SYNTH_HDL_FRONTEND ?= slang

# Repeatable synthesis: keep the build bit reproducible so that a timing or
# area regression is not caused by a random seed.
SYNTH_REPEATABLE_BUILD ?= 1

# Keep the whole design hierarchy during synthesis.  A flat GPU is synthesised
# in one go; the hierarchical flow (spec section 15) switches this off.
SYNTH_HIERARCHICAL ?= 0

# Minimum size of a module that is kept as a separate hierarchy level.
SYNTH_MINIMUM_KEEP_SIZE ?= 10000

# End the timing optimisation at 100 % of the total negative slack instead of
# the ORFS default of 80 %, so that the reported TNS is the real one.
TNS_END_PERCENT ?= 100

# Number of threads used by the OpenROAD and ABC steps.
NUM_CORES ?= 8
