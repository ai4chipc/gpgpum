# Makefile -- host side driver, board probe and board test for the Alveo V80.
#
#   make            build the library, the probe and the board test (sim)
#   make mmio       build them with the /dev/mem backend enabled
#   make qdma       build them with the QDMA backend enabled (the AVED shell)
#   make selftest   build and run the four board tests in the sim backend
#   make clean      remove the build directory
#
# The mmio and qdma targets need Linux; the sim target builds everywhere a
# C11 compiler exists.

# GNU make predefines CC as "cc"; only override that built-in default so
# that an explicit `make CC=clang` or a CC in the environment still wins.
ifeq ($(origin CC),default)
CC       := gcc
endif
AR       ?= ar
CSTD     ?= -std=c11
WARN     ?= -Wall -Wextra -Werror -pedantic
OPT      ?= -O2
CPPFLAGS ?= -D_POSIX_C_SOURCE=200809L
BUILD    ?= build

CFLAGS   ?= $(OPT) $(CSTD) $(WARN)
LDFLAGS  ?=
LDLIBS   ?=

SIM_DIR   = $(BUILD)/sim
MMIO_DIR  = $(BUILD)/mmio
QDMA_DIR  = $(BUILD)/qdma
SIM_CPPFLAGS  = $(CPPFLAGS)
MMIO_CPPFLAGS = $(CPPFLAGS) -DGPGPU_FPGA_MMIO
QDMA_CPPFLAGS = $(CPPFLAGS) -DGPGPU_FPGA_QDMA

PROGS = gpgpu_board_test gpgpu_board_probe

.PHONY: all mmio qdma clean selftest

all: $(SIM_DIR)/libgpgpu_fpga.a $(addprefix $(SIM_DIR)/,$(PROGS))

mmio: $(MMIO_DIR)/libgpgpu_fpga.a $(addprefix $(MMIO_DIR)/,$(PROGS))

qdma: $(QDMA_DIR)/libgpgpu_fpga.a $(addprefix $(QDMA_DIR)/,$(PROGS))

# One rule per backend directory: the object, the archive and the two programs
# only differ in the preprocessor flags.
define backend_rules
$(1)/gpgpu_fpga_host.o: gpgpu_fpga_host.c gpgpu_fpga_host.h
	@mkdir -p $$(@D)
	$$(CC) $(2) $$(CFLAGS) -c $$< -o $$@

$(1)/gpgpu_board_test.o: gpgpu_board_test.c gpgpu_fpga_host.h
	@mkdir -p $$(@D)
	$$(CC) $(2) $$(CFLAGS) -c $$< -o $$@

$(1)/gpgpu_board_probe.o: gpgpu_board_probe.c gpgpu_fpga_host.h
	@mkdir -p $$(@D)
	$$(CC) $(2) $$(CFLAGS) -c $$< -o $$@

$(1)/libgpgpu_fpga.a: $(1)/gpgpu_fpga_host.o
	$$(AR) rcs $$@ $$^

$(1)/gpgpu_board_test: $(1)/gpgpu_board_test.o $(1)/libgpgpu_fpga.a
	$$(CC) $$(CFLAGS) $$(LDFLAGS) -o $$@ $(1)/gpgpu_board_test.o \
	    $(1)/libgpgpu_fpga.a $$(LDLIBS)

$(1)/gpgpu_board_probe: $(1)/gpgpu_board_probe.o $(1)/libgpgpu_fpga.a
	$$(CC) $$(CFLAGS) $$(LDFLAGS) -o $$@ $(1)/gpgpu_board_probe.o \
	    $(1)/libgpgpu_fpga.a $$(LDLIBS)
endef

$(eval $(call backend_rules,$(SIM_DIR),$(SIM_CPPFLAGS)))
$(eval $(call backend_rules,$(MMIO_DIR),$(MMIO_CPPFLAGS)))
$(eval $(call backend_rules,$(QDMA_DIR),$(QDMA_CPPFLAGS)))

# ---- self test -------------------------------------------------------------

selftest: all
	./selftest.sh

clean:
	rm -rf $(BUILD)