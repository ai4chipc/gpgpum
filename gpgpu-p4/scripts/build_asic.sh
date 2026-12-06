#!/bin/bash
# -----------------------------------------------------------------------------
# build_asic.sh -- run the complete OpenROAD RTL-to-GDSII flow for the GPU.
#
# Usage (project spec section 24 interface):
#   scripts/build_asic.sh --pdk nangate45 [--config minimal] [--clock-period P]
#                         [--flat|--hier] [--memory-mapping fakeram|behavioural]
#                         [--target all] [--jobs N] [--work DIR]
#
# It is the same driver as scripts/synth_asic.sh with the default target set to
# "all" (synth -> floorplan -> place -> cts -> route -> finish -> GDSII), plus a
# stage status summary taken from the files ORFS actually wrote.  The summary
# uses the status vocabulary of asic/README.md; it never claims a stage that has
# no output file.
#
# A stage that ORFS has already finished is not re-run: make sees the result file
# and skips the rule, so an interrupted flow resumes where it stopped.
# -----------------------------------------------------------------------------
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

TARGET_SET=0
ARGS=()
for a in "$@"; do
  case "$a" in
    --target) TARGET_SET=1 ;;
  esac
  ARGS+=("$a")
done
if [ "$TARGET_SET" -eq 0 ]; then
  ARGS+=(--target all)
fi

bash "$ROOT/scripts/synth_asic.sh" "${ARGS[@]}"
RC=$?

# --- stage status ----------------------------------------------------------
PDK="nangate45"
CFG="minimal"
WORK=""
prev=""
for a in "$@"; do
  case "$prev" in
    --pdk)    PDK="$a" ;;
    --config) CFG="$a" ;;
    --work)   WORK="$a" ;;
  esac
  prev="$a"
done
[ -n "$WORK" ] || WORK="$ROOT/asic/work/$PDK/gpu_top"

BASE="$WORK/results/$PDK/gpu_min/base"
echo
echo "=== stage status (from the files ORFS wrote under $BASE) ==="
stage() { # name, file
  if [ -s "$BASE/$2" ]; then
    printf '  %-22s %s\n' "$1" "$(stat -c '%s bytes  %y' "$BASE/$2" | cut -c1-40)"
  else
    printf '  %-22s %s\n' "$1" "MISSING"
  fi
}
stage "synthesis netlist"  "1_2_yosys.v"
stage "floorplan odb"      "2_1_floorplan.odb"
stage "macro placement"    "2_2_floorplan_macro.odb"
stage "global placement"   "3_1_place_gp_skip_io.odb"
stage "detailed placement" "3_4_place_dp.odb"
stage "clock tree"         "4_1_cts.odb"
stage "global route"       "5_1_grt.odb"
stage "detailed route"     "5_2_route.odb"
stage "final odb"          "6_final.odb"
stage "final netlist"      "6_final.v"
stage "final DEF"          "6_final.def"
stage "final SDC"          "6_final.sdc"
stage "SPEF"               "6_final.spef"
stage "GDSII"              "6_final.gds"

if [ "$RC" -ne 0 ]; then
  echo
  echo "ORFS exited with status $RC; see $WORK/logs for the failing stage." >&2
fi
exit $RC
