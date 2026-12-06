#!/bin/bash
# Build and run the Verilator simulation of the GPU RTL.
#
# Usage:
#   VERILATOR=/path/to/verilator scripts/run_sim.sh <config> <image.hex> [plusargs...]
#
# Environment:
#   VERILATOR  verilator binary (default: verilator on PATH)
#   BUILD      build root (default: <repo>/build/sim)
#   JOBS       parallel build jobs (default: 4)
#   ASIC_MEM   set to 1 to elaborate the memory wrappers against the Nangate45
#              FakeRAM mapping in rtl/technology/asic/ instead of the
#              behavioural arrays in rtl/technology/generic/.  The FakeRAM
#              macros themselves have no Verilog model, so asic/sim/
#              fakeram45_models.sv supplies a deliberately pessimistic one.
#   FPGA_MEM   set to 1 to elaborate the memory wrappers against the FPGA
#              inference mapping in rtl/technology/fpga/.  Those wrappers are
#              plain RTL (no vendor primitive), so this flow needs no model
#              file; it exists so that the mapping the FPGA build uses can be
#              regression tested against the same benchmarks as the generic and
#              the ASIC mapping.
set -u

CFG="${1:-minimal}"
IMAGE="${2:-}"
if [ -z "$IMAGE" ]; then
  echo "usage: $0 <config> <image.hex> [plusargs...]" >&2
  exit 2
fi
shift 2 || true

ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1

VERILATOR="${VERILATOR:-verilator}"
BUILD="${BUILD:-$ROOT/build/sim}"
JOBS="${JOBS:-4}"

if ! command -v "$VERILATOR" >/dev/null 2>&1 && [ ! -x "$VERILATOR" ]; then
  echo "ERROR: verilator not found (VERILATOR=$VERILATOR)" >&2
  exit 3
fi

# A Verilator install configured with ccache emits "ccache g++" in the
# generated Makefile. When ccache is not installed, an empty OBJCACHE in the
# environment keeps the default assignment from kicking in.
if ! command -v ccache >/dev/null 2>&1; then
  export OBJCACHE=""
fi

mkdir -p "$BUILD" || exit 1
python3 scripts/gen_config.py "$CFG" --outdir "$BUILD" || exit 1
PKG="$BUILD/$CFG/rtl/gpu_config_pkg.sv"
RTL="$(find rtl -name '*.sv' | sort)"

DEFS=()
OBJ="obj_$CFG"
if [ "${ASIC_MEM:-0}" = "1" ]; then
  # the ASIC wrappers reuse the module names of the behavioural ones, so the
  # behavioural files have to leave the compile list
  RTL="$(echo "$RTL" | grep -v -e 'rtl/technology/generic/gpu_sram_1rw.sv' \
                              -e 'rtl/technology/generic/gpu_sram_1r1w.sv')"
  RTL="$RTL asic/sim/fakeram45_models.sv"
  DEFS+=("-DGPGPU_ASIC_MEM")
  OBJ="obj_${CFG}_asic"
  echo "=== memory wrappers: Nangate45 FakeRAM mapping (ASIC_MEM=1) ==="
fi

if [ "${FPGA_MEM:-0}" = "1" ]; then
  # the FPGA wrappers reuse the module names of the behavioural and the ASIC
  # ones, so all four of those files have to leave the compile list
  RTL="$(echo "$RTL" | grep -v -e 'rtl/technology/generic/gpu_sram_1rw.sv' \
                             -e 'rtl/technology/generic/gpu_sram_1r1w.sv' \
                             -e 'rtl/technology/asic/gpu_sram_1rw.sv' \
                             -e 'rtl/technology/asic/gpu_sram_1r1w.sv')"
  DEFS+=("-DGPGPU_FPGA_MEM")
  OBJ="obj_${CFG}_fpga"
  echo "=== memory wrappers: FPGA inference mapping (FPGA_MEM=1) ==="
fi

echo "=== $("$VERILATOR" --version) config=$CFG build=$BUILD ==="
"$VERILATOR" --binary -j "$JOBS" -Wno-fatal \
  --top-module gpu_tb \
  --Mdir "$BUILD/$OBJ" -o gpu_tb \
  "${DEFS[@]}" "$PKG" $RTL sim/verilator/tb/gpu_tb.sv
RC=$?
if [ $RC -ne 0 ]; then
  echo "ERROR: verilator build failed (exit $RC)" >&2
  exit 4
fi

SIM="$BUILD/$OBJ/gpu_tb"
if [ ! -x "$SIM" ]; then
  echo "ERROR: simulator binary not produced: $SIM" >&2
  exit 5
fi

# "-" as the image means there is no flat image: the caller supplies a
# +SPARSE_IMAGE plusarg instead.
if [ "$IMAGE" = "-" ]; then
  "$SIM" "$@"
else
  "$SIM" "+IMAGE=$IMAGE" "$@"
fi
exit $?
