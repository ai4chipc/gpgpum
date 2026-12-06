# shellcheck shell=bash
# -----------------------------------------------------------------------------
# platform_libs.sh -- liberty views and time units per platform.
#
# Sourced by asic/openroad/report_timing.sh and asic/synthesis/run_yosys.sh
# after PLATFORM and PLATFORM_DIR_IN_IMAGE are set.  Defines:
#
#   PLATFORM_LIB_DIRS         space separated standard cell liberty files
#   PLATFORM_MACRO_LIB_DIRS   space separated SRAM macro liberty files
#   PLATFORM_TIME_UNIT_FACTOR multiply a period in platform units by this to
#                             obtain picoseconds
#
# The liberty lists are the ones that the ORFS platform configuration uses, so
# that a standalone run and the ORFS flow see exactly the same cells.
# -----------------------------------------------------------------------------

case "${PLATFORM}" in
  nangate45)
    PLATFORM_LIB_DIRS="${PLATFORM_DIR_IN_IMAGE}/nangate45/lib/NangateOpenCellLibrary_typical.lib"
    # Nangate45 liberty time_unit is 1 ns.
    PLATFORM_TIME_UNIT_FACTOR=1000
    ;;
  asap7)
    PLATFORM_LIB_DIRS="${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/asap7sc7p5t_AO_RVT_TT_nldm_211120.lib.gz \
${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/asap7sc7p5t_INVBUF_RVT_TT_nldm_220122.lib.gz \
${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/asap7sc7p5t_OA_RVT_TT_nldm_211120.lib.gz \
${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/asap7sc7p5t_SEQ_RVT_TT_nldm_220123.lib \
${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/asap7sc7p5t_SIMPLE_RVT_TT_nldm_211120.lib.gz"
    # ASAP7 liberty time_unit is 1 ps.
    PLATFORM_TIME_UNIT_FACTOR=1
    ;;
  *)
    echo "error: unknown platform '${PLATFORM}' in platform_libs.sh" >&2
    exit 2
    ;;
esac

PLATFORM_MACRO_LIB_DIRS=""
PLATFORM_MACRO_MODULES=""
case "${PLATFORM}" in
  nangate45)
    PLATFORM_MACRO_LIB_DIRS="${PLATFORM_DIR_IN_IMAGE}/nangate45/lib/fakeram45_64x32.lib"
    PLATFORM_MACRO_MODULES="fakeram45_64x32"
    ;;
  asap7)
    PLATFORM_MACRO_LIB_DIRS="${PLATFORM_DIR_IN_IMAGE}/asap7/lib/NLDM/fakeram7_256x32.lib"
    PLATFORM_MACRO_MODULES="fakeram7_256x32"
    ;;
esac
