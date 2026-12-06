#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# aved_build.sh -- build the GPU into the AMD AVED shell on the Alveo V80.
#
# Usage (on the machine that has Vivado and the AVED sources):
#   fpga/xilinx/scripts/aved_build.sh [--gpu-mhz N] [--jobs N] [--work DIR]
#                                     [--config minimal] [--post-only]
#
#   --post-only  do not re-run synthesis/implementation.  Reuse the existing
#                $WORK/out/vivado_build.stdout and run only the device image
#                combination and the metric extraction steps.
#
# Environment:
#   GPGPU_AVED_ROOT  AVED release root.  Default:
#                    $HOME/V80_design/AVED-amd_v80_gen5x8_24.1_20241002
#   VIVADO           vivado binary.  Default: /opt/Xilinx/Vivado/2024.1/bin/vivado
#   BOOTGEN          bootgen binary. Default: /opt/Xilinx/Vivado/2024.1/bin/bootgen
#
# This script does not program a board.  It stops at the combined device image
# (PL image + AMC firmware + flash partition table); flashing needs root and the
# approval of the owner of the shared card.
#
# The AVED sources are read from GPGPU_AVED_ROOT and are not copied into this
# repository; only the two files that bootgen and the FPT generator need at a
# fixed relative path are placed into the work directory.
# -----------------------------------------------------------------------------
set -Eeuo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
FPGA_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$(cd "$FPGA_DIR/../.." && pwd)"

GPU_MHZ=20
RUN_JOBS=8
WORK=""
CFG=minimal
POST_ONLY=0

while [ $# -gt 0 ]; do
  case "$1" in
    --gpu-mhz) GPU_MHZ="$2"; shift 2 ;;
    --jobs)    RUN_JOBS="$2"; shift 2 ;;
    --work)    WORK="$2"; shift 2 ;;
    --config)  CFG="$2"; shift 2 ;;
    --post-only) POST_ONLY=1; shift ;;
    -h|--help) sed -n 2,26p "$0"; exit 0 ;;
    *) echo "error: unknown option $1" >&2; exit 2 ;;
  esac
done

AVED_ROOT="${GPGPU_AVED_ROOT:-$HOME/V80_design/AVED-amd_v80_gen5x8_24.1_20241002}"
VIVADO="${VIVADO:-/opt/Xilinx/Vivado/2024.1/bin/vivado}"
BOOTGEN="${BOOTGEN:-/opt/Xilinx/Vivado/2024.1/bin/bootgen}"

AVED_HW="$AVED_ROOT/hw/amd_v80_gen5x8_24.1"
AVED_SRC="$AVED_HW/src"
DESIGN=amd_v80_gen5x8_24.1

if [ -z "$WORK" ]; then
  WORK="$FPGA_DIR/build/aved_gpu_${CFG}_${GPU_MHZ}mhz"
fi
mkdir -p "$WORK"
WORK="$(cd "$WORK" && pwd)"

for p in "$AVED_SRC/bd/create_bd_design.tcl" "$AVED_SRC/iprepo" \
         "$AVED_HW/fpt/pdi_combine.bif" "$AVED_HW/fpt/fpt_pdi_gen.py" \
         "$AVED_HW/build/amc.elf" "$AVED_HW/build/fpt.bin"; do
  if [ ! -e "$p" ]; then echo "error: missing AVED input $p" >&2; exit 3; fi
done
for t in "$VIVADO" "$BOOTGEN"; do
  if [ ! -x "$t" ]; then echo "error: tool not found: $t" >&2; exit 3; fi
done

# ---- 1. generated configuration package ------------------------------------
mkdir -p "$WORK/gen"
( cd "$ROOT" && python3 scripts/gen_config.py "$CFG" --outdir "$WORK/gen" > /dev/null )
CFG_PKG="$WORK/gen/$CFG/rtl/gpu_config_pkg.sv"
if [ ! -f "$CFG_PKG" ]; then
  echo "error: no configuration package at $CFG_PKG" >&2; exit 4
fi

# The Verilog-2001 wrapper cannot import gpu_config_pkg, so the two AXI beat
# widths are read out of the generated package and passed in as parameters.
MEM_DATA_WIDTH="$(grep -E '^[[:space:]]*localparam int MEM_DATA_WIDTH' "$CFG_PKG" | awk '{print $NF}' | tr -d ';')"
MEM_BEAT_BYTES="$(grep -E '^[[:space:]]*localparam int MEM_BEAT_BYTES' "$CFG_PKG" | awk '{print $NF}' | tr -d ';')"
if [ -z "$MEM_DATA_WIDTH" ] || [ -z "$MEM_BEAT_BYTES" ]; then
  echo "error: could not read MEM_DATA_WIDTH / MEM_BEAT_BYTES from $CFG_PKG" >&2; exit 4
fi
export GPGPU_MEM_DATA_WIDTH="$MEM_DATA_WIDTH"
export GPGPU_MEM_BEAT_BYTES="$MEM_BEAT_BYTES"
echo "beat widths  : $MEM_DATA_WIDTH bits / $MEM_BEAT_BYTES bytes"

# ---- 2. work directory layout the AVED bif / FPT scripts expect ------------
mkdir -p "$WORK/fpt" "$WORK/build" "$WORK/out"
cp -f "$AVED_HW/fpt/pdi_combine.bif" "$WORK/fpt/"
cp -f "$AVED_HW/fpt/fpt_pdi_gen.py"    "$WORK/fpt/"
cp -f "$AVED_HW/build/amc.elf"         "$WORK/build/amc.elf"
cp -f "$AVED_HW/build/fpt.bin"         "$WORK/build/fpt.bin"

export GPGPU_AVED_SRC="$AVED_SRC"
export GPGPU_AVED_WORK="$WORK"
export GPGPU_CFG_PKG="$CFG_PKG"
export GPGPU_GPU_MHZ="$GPU_MHZ"
export GPGPU_RUN_JOBS="$RUN_JOBS"

echo "AVED root    : $AVED_ROOT"
echo "work dir     : $WORK"
echo "config       : $CFG"
echo "GPU clock    : $GPU_MHZ MHz"
echo "Vivado jobs  : $RUN_JOBS"

# ---- 3. project, synthesis, implementation, device image -------------------
if [ "$POST_ONLY" = 1 ]; then
  if [ ! -s "$WORK/out/vivado_build.stdout" ]; then
    echo "error: --post-only needs an existing $WORK/out/vivado_build.stdout" >&2
    exit 5
  fi
  echo "post-only    : reusing the existing Vivado build in $WORK"
else
  ( cd "$WORK" && "$VIVADO" -mode batch -nojournal -log "$WORK/out/vivado_build.log" \
      -source "$SCRIPT_DIR/aved_create_design.tcl" \
      -source "$SCRIPT_DIR/aved_build_design.tcl" ) > "$WORK/out/vivado_build.stdout" 2>&1 || true
fi

# Vivado in batch mode still exits 0 when a sourced Tcl script raises an error,
# so the exit status is not evidence that the flow worked.  The two markers the
# scripts print on success are the evidence.  Both are matched at the start of a
# line so that the commented-out puts statements that echo them in the log
# cannot be mistaken for the real markers.
for marker in AVED_GPU_BD_OK AVED_GPU_BUILD_OK; do
  if ! grep -qE "^$marker" "$WORK/out/vivado_build.stdout"; then
    echo "error: $marker not found in the build log" >&2
    grep -nE "^ERROR|ERROR:" "$WORK/out/vivado_build.stdout" | head -40 >&2
    exit 5
  fi
done

# The block design is deliberately validated twice.  The first pass runs before
# the SmartConnect clock frequencies have been propagated, so Vivado reports
# [BD 41-237] FREQ_HZ mismatches against the 100 MHz default; aved_create_design.tcl
# then reads the real frequencies out of the SmartConnect, pushes them onto the
# GPU interfaces and validates again.  Those first-pass lines are expected, and a
# blanket "grep ERROR" would reject a build that in fact succeeded.  Only ERROR
# lines before the first FREQ_SYNC_OK marker that are not [BD 41-237] count, plus
# every ERROR line after it.
UNEXPECTED_ERRORS="$(
  awk '
    /^FREQ_SYNC_OK/ && !synced { synced = 1 }
    /(^ERROR|ERROR:)/ {
      if (!synced && $0 ~ /ERROR: \[BD 41-237\]/) { expected++; next }
      print NR ": " $0
    }
    END { printf "expected first-pass [BD 41-237] line(s): %d\n", expected > "/dev/stderr" }
  ' "$WORK/out/vivado_build.stdout"
)"
if [ -n "$UNEXPECTED_ERRORS" ]; then
  echo "error: the build log contains unexpected errors" >&2
  printf '%s\n' "$UNEXPECTED_ERRORS" | head -40 >&2
  exit 5
fi

PDI_RAW="$WORK/build/prj.runs/impl_1/top_wrapper.pdi"
if [ ! -f "$PDI_RAW" ]; then
  echo "error: no device image at $PDI_RAW" >&2; exit 5
fi

# ---- 4. combine with the AMC firmware and the flash partition table --------
( cd "$WORK" && "$BOOTGEN" -arch versal -image fpt/pdi_combine.bif -w \
    -o "build/${DESIGN}_nofpt.pdi" )
( cd "$WORK" && python3 fpt/fpt_pdi_gen.py --fpt build/fpt.bin \
    --pdi "build/${DESIGN}_nofpt.pdi" --output gpgpu_aved_gpu.pdi )

FINAL="$WORK/gpgpu_aved_gpu.pdi"
if [ ! -f "$FINAL" ]; then
  echo "error: combined image not produced" >&2; exit 6
fi

# ---- 5. metrics ------------------------------------------------------------
# extract_metrics.tcl reports the first clock of the design, which in an AVED
# build is not necessarily the GPU domain.  The raw reports it writes into
# $WORK/out/logs are the authoritative source for the per-clock numbers.
( cd "$WORK" && "$VIVADO" -mode batch -nojournal -log "$WORK/out/vivado_extract.log" \
    -source "$SCRIPT_DIR/extract_metrics.tcl" \
    -tclargs "$WORK/out" "$WORK/build" prj xcv80-lsva4737-2MHP-e-S top_wrapper ) \
    > "$WORK/out/vivado_extract.stdout" 2>&1 || true
if ! grep -q "EXTRACT_OK" "$WORK/out/vivado_extract.stdout"; then
  echo "error: metric extraction did not complete" >&2
  tail -30 "$WORK/out/vivado_extract.stdout" >&2
  exit 7
fi

echo
echo "combined device image : $FINAL"
sha256sum "$FINAL"
echo "AVED_GPU_FLOW_OK"