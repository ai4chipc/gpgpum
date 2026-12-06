#!/usr/bin/env bash
# =============================================================================
# build.sh -- FPGA build driver for the independent CUDA-compatible GPGPU.
#
# Usage:
#   fpga/xilinx/scripts/build.sh [--config FILE] [--stage STAGE] [--out DIR]
#                                  [--vivado VERSION] [--jobs N]
#
#   stage: synth | impl | bitstream | all          (default: all)
#
# Example:
#   fpga/xilinx/scripts/build.sh --config fpga/xilinx/config/v80_smoke.tcl \
#                                 --stage bitstream --out fpga/xilinx/smoke/build
#
# This is the implementation behind the project level entry point
# ./scripts/build_fpga.sh (that wrapper lives outside fpga/ and is owned by
# the repository integrator).
# =============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG=""
STAGE="all"
OUT_DIR=""
VIVADO_VERSION="${VIVADO_VERSION:-2024.1}"
RUN_JOBS="${RUN_JOBS:-16}"

while [ $# -gt 0 ]; do
  case "$1" in
    --config)  CONFIG="$2"; shift 2 ;;
    --stage)   STAGE="$2"; shift 2 ;;
    --out)     OUT_DIR="$2"; shift 2 ;;
    --vivado)  VIVADO_VERSION="$2"; shift 2 ;;
    --jobs)    RUN_JOBS="$2"; shift 2 ;;
    -h|--help)
      sed -n '2,25p' "${BASH_SOURCE[0]}"
      exit 0 ;;
    *) echo "ERROR: unknown argument: $1" >&2; exit 2 ;;
  esac
done

if [ -z "$CONFIG" ]; then
  echo "ERROR: --config is required (see --help)" >&2
  exit 2
fi
if [ ! -f "$CONFIG" ]; then
  echo "ERROR: config not found: $CONFIG" >&2
  exit 2
fi

if [ -z "$OUT_DIR" ]; then
  OUT_DIR="$(cd "$(dirname "$CONFIG")" && pwd)/../build"
fi
mkdir -p "$OUT_DIR/logs"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

# shellcheck disable=SC1091
. "$SCRIPT_DIR/vivado_env.sh" "$VIVADO_VERSION"

export GPGPU_OUT_DIR="$OUT_DIR"
export RUN_JOBS

LOG_FILE="$OUT_DIR/logs/vivado_$STAGE.log"
echo "log file: $LOG_FILE"
START="$(date +%s)"
set +e
vivado -mode batch -nojournal -log "$LOG_FILE" \
       -source "$SCRIPT_DIR/vivado_flow.tcl" \
       -tclargs "$CONFIG" "$STAGE"
RC=$?
set -e
END="$(date +%s)"
echo "vivado exit code : $RC"
echo "elapsed seconds  : $((END-START))"
{
  echo "stage           : $STAGE"
  echo "config          : $CONFIG"
  echo "vivado version  : $VIVADO_VERSION"
  echo "date            : $(date -Is)"
  echo "exit code       : $RC"
  echo "elapsed seconds : $((END-START))"
} > "$OUT_DIR/logs/${STAGE}_summary.txt"

if [ "$RC" -ne 0 ]; then
  echo "BUILD FAILED (rc=$RC), see $LOG_FILE" >&2
  exit "$RC"
fi
echo "BUILD OK, see $OUT_DIR"
