#!/usr/bin/env bash
# =============================================================================
# smoke/build.sh -- build the FPGA bring-up smoke design.
#
# Usage:
#   fpga/xilinx/smoke/build.sh [stage] [out_dir]
#
#   stage  : synth | impl | bitstream | all   (default: bitstream)
#
# This is the reference invocation of the generic flow driver
# fpga/xilinx/scripts/build.sh; the smoke design is the vehicle that proves
# the flow works on the target device.
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XILINX_DIR="$(cd "$HERE/.." && pwd)"

STAGE="${1:-bitstream}"
OUT_DIR="${2:-$HERE/build}"

exec "$XILINX_DIR/scripts/build.sh" \
     --config "$XILINX_DIR/config/v80_smoke.tcl" \
     --stage  "$STAGE" \
     --out    "$OUT_DIR"
