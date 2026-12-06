#!/bin/bash
# -----------------------------------------------------------------------------
# synth_asic.sh -- generate the RTL configuration package and run the OpenROAD
# Flow Scripts (ORFS) RTL-to-netlist step for the GPU top level.
#
# Usage (project spec section 24 interface):
#   scripts/synth_asic.sh --pdk nangate45 [--config minimal]
#                         [--clock-period <value in the platform time unit>]
#                         [--flat | --hier] [--memory-mapping fakeram|behavioural]
#                         [--target synth] [--jobs N] [--work DIR]
#
# The positional form used during development still works:
#   scripts/synth_asic.sh [config] [orfs-target]
#
# Options:
#   --pdk <name>            ORFS platform directory under asic/openroad/.
#                           nangate45 today; asap7 and sky130hd need their own
#                           asic/openroad/<pdk>/gpu_config.mk (Phase 11).
#   --config <name>         minimal | standard | performance (default minimal).
#   --clock-period <value>  overrides "set clk_period" in the SDC.  Used for the
#                           clock period sweep of project spec section 16.
#   --flat / --hier         synthesise flat (default) or keep the RTL hierarchy.
#   --memory-mapping <m>    fakeram     map every array onto the platform SRAM
#                                       macros; this is the real ASIC path.
#                           behavioural keep the RTL behavioural arrays, i.e. no
#                                       macros at all.  Only useful to measure
#                                       how much of the area is logic.
#   --target <t>            any ORFS make target (default synth).
#   --jobs <n>              OpenROAD threads (default NUM_CORES or 8).
#   --work <dir>            work area; defaults to asic/work/<pdk>/gpu_top, so an
#                           interrupted run resumes from the last finished stage.
#
# Environment:
#   WORK, NUM_CORES, ORFS_IMAGE, GPGPU_CLK_PERIOD
# -----------------------------------------------------------------------------
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

PDK=""
CFG=""
TARGET=""
CLK=""
HIER=""
MEMMAP=""
JOBS=""
WORK=""

# Backwards compatible positional form: scripts/synth_asic.sh [config] [target]
if [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; then
  CFG="$1"; shift
  [ $# -gt 0 ] && { TARGET="$1"; shift; }
fi

while [ $# -gt 0 ]; do
  case "$1" in
    --pdk)            PDK="$2"; shift 2 ;;
    --config)         CFG="$2"; shift 2 ;;
    --clock-period)   CLK="$2"; shift 2 ;;
    --target)         TARGET="$2"; shift 2 ;;
    --jobs)           JOBS="$2"; shift 2 ;;
    --work)           WORK="$2"; shift 2 ;;
    --memory-mapping) MEMMAP="$2"; shift 2 ;;
    --flat)           HIER=0; shift ;;
    --hier)           HIER=1; shift ;;
    -h|--help)        sed -n '2,40p' "$0"; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done

PDK="${PDK:-nangate45}"
CFG="${CFG:-minimal}"
TARGET="${TARGET:-synth}"
MEMMAP="${MEMMAP:-fakeram}"
HIER="${HIER:-0}"

case "$MEMMAP" in
  fakeram|behavioural) ;;
  *) echo "error: --memory-mapping must be fakeram or behavioural" >&2; exit 2 ;;
esac

DESIGN_DIR="$ROOT/asic/openroad/$PDK"
CONFIG_MK="$DESIGN_DIR/gpu_config.mk"
if [ ! -f "$CONFIG_MK" ]; then
  echo "error: no ORFS design configuration for PDK '$PDK'." >&2
  echo "       expected $CONFIG_MK" >&2
  echo "       nangate45 is the only platform implemented so far (Phase 8);" >&2
  echo "       asap7 and sky130hd are Phase 11." >&2
  exit 3
fi

[ -n "$WORK" ] || WORK="$ROOT/asic/work/$PDK/gpu_top"
mkdir -p "$WORK" || exit 1
WORK="$(cd "$WORK" && pwd)"

python3 "$ROOT/scripts/gen_config.py" "$CFG" --outdir "$WORK" > /dev/null || exit 1

export GPGPU_CFG_PKG="$WORK/$CFG/rtl/gpu_config_pkg.sv"
if [ ! -f "$GPGPU_CFG_PKG" ]; then
  echo "error: no configuration package at $GPGPU_CFG_PKG" >&2
  exit 2
fi

# Forwarded into the container by asic/openroad/run_orfs.sh, which passes every
# GPGPU_* variable of the calling environment through to make.
export GPGPU_MEM_MAPPING="$MEMMAP"
export GPGPU_SYNTH_HIERARCHICAL="$HIER"
[ -n "$CLK" ] && export GPGPU_CLK_PERIOD="$CLK"

echo "PDK                   : $PDK"
echo "hardware configuration: $CFG"
echo "configuration package : $GPGPU_CFG_PKG"
echo "memory mapping        : $MEMMAP"
if [ "$HIER" = 1 ]; then echo "synthesis hierarchy   : hierarchical"; else echo "synthesis hierarchy   : flat"; fi
[ -n "$CLK" ] && echo "clock period override : $CLK"
echo "work area             : $WORK"

exec bash "$ROOT/asic/openroad/run_orfs.sh" \
  --platform "$PDK" \
  --config "$CONFIG_MK" \
  --design-home "$DESIGN_DIR" \
  --work "$WORK" \
  --target "$TARGET" \
  --jobs "${JOBS:-${NUM_CORES:-8}}"
