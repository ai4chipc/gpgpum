#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# build_fpga.sh -- FPGA build entry point (project spec section 24).
#
# Usage:
#   scripts/build_fpga.sh [--config minimal|standard|performance]
#                         [--platform uram|aved]
#                         [--stage synth|impl|bitstream|all]
#                         [--out DIR] [--vivado VERSION] [--jobs N]
#
#   --config    hardware configuration; the RTL configuration package is
#               generated from configs/<name>.json by scripts/gen_config.py
#   --platform  uram  on-chip URAM device memory, on-chip stand-in host; this
#                     is the configuration that can be built to a device image
#                     without any board resource (default)
#               aved  AMD AVED platform, PCIe Gen5 x8 + NoC + 2x DDR4, the GPU
#                     device memory on the board DDR through an AXI4 master
#   --stage     synth | impl | bitstream | all   (default all)
#
# The heavy lifting is done by fpga/xilinx/scripts/build.sh, which drives
# fpga/xilinx/scripts/vivado_flow.tcl.  This wrapper only generates the
# configuration package and picks the Vivado configuration file.
#
# Nothing in this script programs a board.  Producing a device image is the
# last step it can take; flashing the card needs sudo, a host reboot and the
# explicit approval of the owner of the shared board.
# -----------------------------------------------------------------------------
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

CFG="minimal"
PLATFORM="uram"
STAGE="all"
OUT_DIR=""
VIVADO_VERSION="${VIVADO_VERSION:-2024.1}"
RUN_JOBS="${RUN_JOBS:-16}"

while [ $# -gt 0 ]; do
  case "$1" in
    --config)   CFG="$2"; shift 2 ;;
    --platform) PLATFORM="$2"; shift 2 ;;
    --stage)    STAGE="$2"; shift 2 ;;
    --out)      OUT_DIR="$2"; shift 2 ;;
    --vivado)   VIVADO_VERSION="$2"; shift 2 ;;
    --jobs)     RUN_JOBS="$2"; shift 2 ;;
    -h|--help)  sed -n '2,30p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done

case "$PLATFORM" in
  uram|aved) ;;
  *) echo "error: --platform must be uram or aved" >&2; exit 2 ;;
esac

case "$CFG" in
  minimal|standard|performance) ;;
  *) echo "error: --config must be minimal, standard or performance" >&2; exit 2 ;;
esac

CONFIG="$ROOT/fpga/xilinx/config/v80_gpu_${PLATFORM}.tcl"
if [ ! -f "$CONFIG" ]; then
  echo "error: no Vivado configuration for platform '$PLATFORM'." >&2
  echo "       expected $CONFIG" >&2
  exit 3
fi

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="$ROOT/fpga/xilinx/build/gpu_${PLATFORM}_${CFG}"
fi
mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

python3 "$ROOT/scripts/gen_config.py" "$CFG" --outdir "$OUT_DIR/gen" > /dev/null

export GPGPU_CFG_PKG="$OUT_DIR/gen/$CFG/rtl/gpu_config_pkg.sv"
if [ ! -f "$GPGPU_CFG_PKG" ]; then
  echo "error: no configuration package at $GPGPU_CFG_PKG" >&2
  exit 2
fi

echo "platform               : $PLATFORM"
echo "hardware configuration : $CFG"
echo "configuration package  : $GPGPU_CFG_PKG"
echo "vivado configuration   : $CONFIG"
echo "stage                  : $STAGE"
echo "output directory       : $OUT_DIR"

exec bash "$ROOT/fpga/xilinx/scripts/build.sh" \
     --config "$CONFIG" \
     --stage  "$STAGE" \
     --out    "$OUT_DIR" \
     --vivado "$VIVADO_VERSION" \
     --jobs   "$RUN_JOBS"
