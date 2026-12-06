# -----------------------------------------------------------------------------
# ORFS flow wrapper -- Nangate45.
#
#   make DESIGN_NAME=gpu_top RTL_FILES="..." CLOCK_PERIOD=2.0 [TARGET=all]
#
# TARGET accepts the ORFS make targets, e.g. all, synth, floorplan, place,
# cts, route, finish, gds, drc, lvs.
# -----------------------------------------------------------------------------

PLATFORM := nangate45

include $(dir $(lastword $(MAKEFILE_LIST)))../common.mk

.PHONY: all run clean help

all: run

run:
	@$(RUN_ORFS) \
	  --platform $(PLATFORM) \
	  --config $(GPGPU_ROOT)/asic/openroad/$(PLATFORM)/config.mk \
	  --design-home $(GPGPU_ROOT)/asic/openroad/$(PLATFORM) \
	  --work $(WORK) \
	  --target $(TARGET) \
	  --jobs $(NUM_CORES)

clean:
	rm -rf $(WORK)

help:
	@echo "make DESIGN_NAME=<top> RTL_FILES=\"<files>\" [CLOCK_PERIOD=<value>] [TARGET=<orfs target>]"
	@echo "  PLATFORM   = $(PLATFORM)"
	@echo "  WORK       = $(WORK)"
	@echo "  NUM_CORES  = $(NUM_CORES) OpenROAD threads"
