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

echo "=== $("$VERILATOR" --version) config=$CFG build=$BUILD ==="
"$VERILATOR" --binary -j "$JOBS" -Wno-fatal \
  --top-module gpu_tb \
  --Mdir "$BUILD/obj_$CFG" -o gpu_tb \
  "$PKG" $RTL sim/verilator/tb/gpu_tb.sv
RC=$?
if [ $RC -ne 0 ]; then
  echo "ERROR: verilator build failed (exit $RC)" >&2
  exit 4
fi

SIM="$BUILD/obj_$CFG/gpu_tb"
if [ ! -x "$SIM" ]; then
  echo "ERROR: simulator binary not produced: $SIM" >&2
  exit 5
fi

"$SIM" "+IMAGE=$IMAGE" "$@"
exit $?
