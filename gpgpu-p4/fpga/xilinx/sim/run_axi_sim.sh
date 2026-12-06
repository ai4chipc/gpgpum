#!/bin/bash
# Build and run the Verilator simulation of gpgpu_fpga_top with the AXI4
# device memory backend (MEM_BACKEND_AXI=1).  That is the configuration the
# AVED build flashes on the Alveo V80, and it is the only configuration the
# board can use: the on-chip URAM backend has no path to the host.
#
# The GPU testbench (sim/verilator/tb/gpu_tb.sv) drives gpu_top directly
# against a behavioural memory model, so it never exercises gpgpu_fpga_csr or
# gpgpu_mem_to_axi4.  This flow does.
#
# Usage:
#   VERILATOR=/path/to/verilator fpga/xilinx/sim/run_axi_sim.sh <config> [plusargs...]
#
# The plusargs are the ones a board artefact carries in launch.args:
#   +SPARSE_IMAGE= +MAPFILE= +ENTRY= +KARGS= +GRID_X= +GRID_Y= +GRID_Z=
#   +BLOCK_X= +BLOCK_Y= +BLOCK_Z= +LMEM= +ENTRY_WARPS= +DUMP_FILE=
#   +DUMP_ADDR= +DUMP_BYTES= +DUMP2_FILE= +DUMP2_ADDR= +DUMP2_BYTES=
#   +MAX_CYCLES=
#
# Environment:
#   VERILATOR  verilator binary (default: verilator on PATH)
#   BUILD      build root (default: <repo>/build/sim_axi)
#   JOBS       parallel build jobs (default: 4)
#   FPGA_MEM   set to 1 to take the on-chip memories from rtl/technology/fpga,
#              which is the mapping the flashed bitstream uses
set -u

CFG="${1:-minimal}"
if [ $# -ge 1 ]; then shift; fi

ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT" || exit 1

VERILATOR="${VERILATOR:-verilator}"
BUILD="${BUILD:-$ROOT/build/sim_axi}"
JOBS="${JOBS:-4}"

if ! command -v "$VERILATOR" >/dev/null 2>&1 && [ ! -x "$VERILATOR" ]; then
  echo "ERROR: verilator not found (VERILATOR=$VERILATOR)" >&2
  exit 3
fi

# A Verilator install configured with ccache emits "ccache g++" in the
# generated Makefile.  When ccache is not installed, an empty OBJCACHE keeps
# the default assignment from kicking in.
if ! command -v ccache >/dev/null 2>&1; then
  export OBJCACHE=""
fi

mkdir -p "$BUILD" || exit 1
python3 scripts/gen_config.py "$CFG" --outdir "$BUILD" || exit 1
PKG="$BUILD/$CFG/rtl/gpu_config_pkg.sv"

RTL="$(find rtl -name '*.sv' | sort)"
RTL="$RTL $(find fpga/xilinx/rtl -name '*.sv' | sort)"

DEFS=()
OBJ="obj_$CFG"
if [ "${FPGA_MEM:-0}" = "1" ]; then
  # the FPGA wrappers reuse the module names of the behavioural and the ASIC
  # ones, so those four files have to leave the compile list
  for f in rtl/technology/generic/gpu_sram_1rw.sv rtl/technology/generic/gpu_sram_1r1w.sv rtl/technology/asic/gpu_sram_1rw.sv rtl/technology/asic/gpu_sram_1r1w.sv; do
    RTL="$(echo "$RTL" | grep -v -F -x "$f")"
  done
  DEFS+=("-DGPGPU_FPGA_MEM")
  OBJ="obj_${CFG}_fpga"
  echo "=== on-chip memory wrappers: FPGA inference mapping (FPGA_MEM=1) ==="
fi

echo "=== $("$VERILATOR" --version) config=$CFG build=$BUILD backend=axi4 ==="
VARGS=(--binary -j "$JOBS" -Wno-fatal --top-module gpgpu_fpga_axi_tb
        --Mdir "$BUILD/$OBJ" -o gpgpu_fpga_axi_tb)
"$VERILATOR" "${VARGS[@]}" "${DEFS[@]}" "$PKG" $RTL fpga/xilinx/sim/tb/gpgpu_fpga_axi_tb.sv
RC=$?
if [ $RC -ne 0 ]; then
  echo "ERROR: verilator build failed (exit $RC)" >&2
  exit 4
fi

SIM="$BUILD/$OBJ/gpgpu_fpga_axi_tb"
if [ ! -x "$SIM" ]; then
  echo "ERROR: simulator binary not produced: $SIM" >&2
  exit 5
fi

"$SIM" "$@"
exit $?
