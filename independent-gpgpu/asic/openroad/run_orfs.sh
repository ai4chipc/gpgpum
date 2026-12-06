#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# run_orfs.sh -- run the OpenROAD Flow Scripts (ORFS) inside the pinned
# container image.
#
# The design configuration (config.mk) stays the single source of truth for the
# design itself.  This script only provides
#   * the container image and the user-id mapping,
#   * a writable work area (the container image is read-only for a non-root
#     user, and ORFS defaults WORK_HOME to the read-only flow directory),
#   * the platform specific unit conversion for the synthesis delay target.
#
# Usage:
#   asic/openroad/run_orfs.sh --platform <pdk> --config <config.mk> \
#        [--design-home <dir>] [--sdc <file>] [--work <dir>] \
#        [--target all|synth|floorplan|place|cts|route|finish] [--jobs N]
#        [--dry-run]
#
# Environment:
#   ORFS_IMAGE   container image (default openroad/orfs:26Q3-52-gc90beac09)
#   NUM_CORES    parallelism cap for make -j (default 8)
# -----------------------------------------------------------------------------
set -euo pipefail

ORFS_IMAGE="${ORFS_IMAGE:-openroad/orfs:26Q3-52-gc90beac09}"
ORFS_FLOW_DIR="/OpenROAD-flow-scripts/flow"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
GPGPU_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"

PLATFORM=""
CONFIG=""
DESIGN_HOME=""
SDC=""
WORK=""
TARGET="all"
JOBS="${NUM_CORES:-8}"
DRY_RUN=0

while [ $# -gt 0 ]; do
  case "$1" in
    --platform)    PLATFORM="$2"; shift 2 ;;
    --config)      CONFIG="$2"; shift 2 ;;
    --design-home) DESIGN_HOME="$2"; shift 2 ;;
    --sdc)         SDC="$2"; shift 2 ;;
    --work)        WORK="$2"; shift 2 ;;
    --target)      TARGET="$2"; shift 2 ;;
    --jobs)        JOBS="$2"; shift 2 ;;
    --dry-run)     DRY_RUN=1; shift ;;
    -h|--help)     sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "error: unknown option '$1'" >&2; exit 2 ;;
  esac
done

[ -n "${PLATFORM}" ] || { echo "error: --platform is required" >&2; exit 2; }
[ -n "${CONFIG}"   ] || { echo "error: --config is required" >&2; exit 2; }
[ -f "${CONFIG}"   ] || { echo "error: config not found: ${CONFIG}" >&2; exit 2; }

CONFIG="$(cd "$(dirname "${CONFIG}")" && pwd)/$(basename "${CONFIG}")"
[ -n "${DESIGN_HOME}" ] || DESIGN_HOME="$(dirname "${CONFIG}")"
DESIGN_HOME="$(cd "${DESIGN_HOME}" && pwd)"

# --- locate the SDC file ---------------------------------------------------
if [ -z "${SDC}" ]; then
  sd_line="$(grep -m1 -E '^[[:space:]]*export[[:space:]]+SDC_FILE' "${CONFIG}" || true)"
  sd_val="$(printf '%s' "${sd_line}" | sed -E 's/^[^=]*=[[:space:]]*//')"
  sd_val="${sd_val//\$\(DESIGN_HOME\)/${DESIGN_HOME}}"
  SDC="${sd_val}"
fi
[ -f "${SDC}" ] || { echo "error: SDC not found: ${SDC}" >&2; exit 2; }
SDC="$(cd "$(dirname "${SDC}")" && pwd)/$(basename "${SDC}")"

# --- synthesis delay target -----------------------------------------------
# Yosys' abc pass expects the delay target in picoseconds, while the SDC period
# is written in the liberty time unit of the platform (ns for Nangate45,
# ps for ASAP7).  ORFS derives ABC_CLOCK_PERIOD_IN_PS straight from the SDC,
# which is off by 1000x on the nanosecond platforms, so compute it here.
clk_period="$(grep -m1 -E '^[[:space:]]*set[[:space:]]+clk_period[[:space:]]+' "${SDC}" \
              | awk '{print $3}')"
[ -n "${clk_period}" ] || { echo "error: no 'set clk_period' found in ${SDC}" >&2; exit 2; }
# An explicit GPGPU_CLK_PERIOD overrides the value in the constraint file.  It
# is used for the clock period sweep of project spec section 16.
if [ -n "${GPGPU_CLK_PERIOD:-}" ]; then
  clk_period="${GPGPU_CLK_PERIOD}"
fi
case "${PLATFORM}" in
  asap7)                unit_factor=1 ;;   # liberty time unit = 1 ps
  nangate45|sky130*|gf180|ihp-sg13g2|gt2n) unit_factor=1000 ;;  # 1 ns
  *) echo "error: unknown platform unit for ${PLATFORM}" >&2; exit 2 ;;
esac
abc_ps="$(awk -v c="${clk_period}" -v f="${unit_factor}" 'BEGIN{printf "%d", c*f}')"

# --- work area ------------------------------------------------------------
[ -n "${WORK}" ] || WORK="${DESIGN_HOME}/run"
WORK="$(mkdir -p "${WORK}" && cd "${WORK}" && pwd)"
mkdir -p "${WORK}/home"

# --- forward the GPGPU_* design inputs into the container ------------------
gpgpu_env_args=()
for v in $(env | sed -n 's/^\(GPGPU_[A-Za-z0-9_]*\)=.*/\1/p'); do
  gpgpu_env_args+=(--env "${v}=${!v}")
done

# --- build the container command -----------------------------------------
# NOTE: make is run sequentially (-j1) on purpose.  ORFS declares a
# dependency of 2_floorplan.sdc on 2_1_floorplan.sdc, a file that is created
# as a side effect of the floorplan step rather than by a rule of its own.
# A parallel make resolves that dependency before the side effect exists and
# aborts with "No rule to make target".  The real parallelism of the flow is
# controlled by NUM_CORES, which is passed to OpenROAD as "-threads".
make_cmd="set -euo pipefail; source /OpenROAD-flow-scripts/env.sh; \
export FLOW_HOME=${ORFS_FLOW_DIR}; \
cd ${ORFS_FLOW_DIR}; \
make -j1 \
  DESIGN_CONFIG=${CONFIG} \
  DESIGN_HOME=${DESIGN_HOME} \
  PLATFORM=${PLATFORM} \
  WORK_HOME=${WORK} \
  SDC_FILE=${SDC} \
  NUM_CORES=${JOBS} \
  ABC_CLOCK_PERIOD_IN_PS=${abc_ps} \
  ${TARGET}"

docker_cmd="docker run --rm --user \$(id -u):\$(id -g) \
  --env HOME=${WORK}/home \
  --env WORK_HOME=${WORK} \
  --env ABC_CLOCK_PERIOD_IN_PS=${abc_ps} \
  --env NUM_CORES=${JOBS} \
  --env PLATFORM=${PLATFORM} \
  ${gpgpu_env_args[@]} \
  --workdir ${ORFS_FLOW_DIR} \
  --volume ${GPGPU_ROOT}:${GPGPU_ROOT} \
  --volume ${WORK}:${WORK} \
  ${ORFS_IMAGE} \
  bash -lc \"${make_cmd}\""

echo "ORFS platform      : ${PLATFORM}"
echo "ORFS design config : ${CONFIG}"
echo "ORFS design home   : ${DESIGN_HOME}"
echo "ORFS constraint    : ${SDC}"
echo "ORFS clock period  : ${clk_period} (unit factor ${unit_factor} -> ${abc_ps} ps)"
echo "ORFS work home     : ${WORK}"
echo "ORFS target        : ${TARGET} (make -j1, NUM_CORES=${JOBS})"
echo "ORFS image         : ${ORFS_IMAGE}"

if [ "${DRY_RUN}" -eq 1 ]; then
  echo
  echo "--- dry run, container command would be: ---"
  echo "${docker_cmd}"
  exit 0
fi

docker_cmd_eval="${docker_cmd}"
eval "${docker_cmd_eval}"
