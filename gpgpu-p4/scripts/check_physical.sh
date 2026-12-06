#!/bin/bash
# -----------------------------------------------------------------------------
# check_physical.sh -- run the platform physical verification on the finished
# database: KLayout DRC and, when the platform ships an LVS ruledeck, LVS.
#
# Usage:
#   scripts/check_physical.sh [--pdk nangate45] [--work DIR] [--skip-lvs]
#
# What the result does and does not mean
# ---------------------------------------
# The SRAM macros of the open platforms are FakeRAM models: they have a liberty
# view and a LEF view, but no GDS.  ORFS therefore writes an empty cell for each
# macro into the merged GDSII (GDS_ALLOW_EMPTY).  Consequences, stated here so
# that no report overclaims:
#
#   * DRC covers the standard cell area, the routing and the macro boundaries.
#     It does not look inside a macro, because there is nothing there to look at.
#   * LVS cannot be clean: the macro cells contain no devices, so the extracted
#     netlist is missing every memory bit.  The script reports the LVS result as
#     it is, and never as "LVS clean".
#   * The database is not manufacturable and is not a tapeout candidate.
#
# Exit status is 0 when both checks ran and DRC is clean, 1 when DRC reports
# violations, 2 when a check could not be run at all.
# -----------------------------------------------------------------------------
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

PDK="nangate45"
WORK=""
RUN_LVS=1

while [ $# -gt 0 ]; do
  case "$1" in
    --pdk)      PDK="$2"; shift 2 ;;
    --work)     WORK="$2"; shift 2 ;;
    --skip-lvs) RUN_LVS=0; shift ;;
    -h|--help)  sed -n '2,30p' "$0"; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done

[ -n "$WORK" ] || WORK="$ROOT/asic/work/$PDK/gpu_top"
DESIGN_DIR="$ROOT/asic/openroad/$PDK"
CONFIG_MK="$DESIGN_DIR/gpu_config.mk"
BASE_RES="$WORK/results/$PDK/gpu_min/base"
BASE_RPT="$WORK/reports/$PDK/gpu_min/base"

if [ ! -s "$BASE_RES/6_final.gds" ]; then
  echo "error: no final GDSII at $BASE_RES/6_final.gds" >&2
  echo "       run scripts/build_asic.sh --pdk $PDK first" >&2
  exit 2
fi

run_target() {
  bash "$ROOT/asic/openroad/run_orfs.sh" \
    --platform "$PDK" \
    --config "$CONFIG_MK" \
    --design-home "$DESIGN_DIR" \
    --work "$WORK" \
    --target "$1" \
    --jobs "${NUM_CORES:-8}"
}

echo "=== KLayout DRC ==="
run_target drc
DRC_RC=$?

DRC_COUNT="n/a"
if [ -s "$BASE_RPT/6_drc_count.rpt" ]; then
  DRC_COUNT="$(cat "$BASE_RPT/6_drc_count.rpt")"
fi
echo "DRC violations: $DRC_COUNT (make rc=$DRC_RC)"
echo "DRC report    : $BASE_RPT/6_drc.lyrdb"

LVS_STATE="not run"
LVS_RC=0
if [ "$RUN_LVS" -eq 1 ]; then
  echo
  echo "=== KLayout LVS ==="
  run_target lvs
  LVS_RC=$?
  if [ -s "$BASE_RES/6_lvs.lvsdb" ]; then
    LVS_STATE="ran, see $BASE_RES/6_lvs.lvsdb"
  else
    LVS_STATE="no result file (platform may ship no LVS ruledeck)"
  fi
  echo "LVS: $LVS_STATE (make rc=$LVS_RC)"
fi

echo
echo "=== summary ==="
echo "DRC violations : $DRC_COUNT"
echo "LVS            : $LVS_STATE"
echo "Macro internals: NOT verified (FakeRAM has no GDS)"
echo "Tapeout ready  : NO"

if [ "$DRC_RC" -ne 0 ] || [ "$LVS_RC" -ne 0 ]; then
  echo "one of the checks could not be completed" >&2
  exit 2
fi
case "$DRC_COUNT" in
  0) exit 0 ;;
  n/a) exit 2 ;;
  *) exit 1 ;;
esac
