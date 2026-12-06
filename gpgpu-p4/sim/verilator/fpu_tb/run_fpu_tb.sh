#!/usr/bin/env bash
# Randomised verification of the floating-point unit against the exact
# reference model in tools/refmodel/fpu_ref.py.
# Usage: VERILATOR=/path/to/verilator [OUTDIR=dir] \
#        sim/verilator/fpu_tb/run_fpu_tb.sh [vectors-per-combination] [seed]
set -u
ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
cd "$ROOT" || exit 1
VERILATOR="${VERILATOR:-verilator}"
OUTDIR="${OUTDIR:-/tmp/gpgpu-fpu}"
PER="${1:-300}"
SEED="${2:-20260401}"
mkdir -p "$OUTDIR" || exit 1
python3 scripts/gen_config.py minimal --outdir "$OUTDIR" || exit 1
PKG="$OUTDIR/minimal/rtl/gpu_config_pkg.sv"
python3 tools/refmodel/fpu_ref.py gen --outdir "$OUTDIR" --per "$PER" \
  --seed "$SEED" || exit 1
echo "=== building ==="
"$VERILATOR" --binary -Wno-fatal -j 4 --top-module gpu_fpu_tb \
  --Mdir "$OUTDIR/obj" -o fpu_tb \
  "$PKG" rtl/common/gpu_pkg.sv rtl/execution/gpu_fpu.sv \
  sim/verilator/fpu_tb/gpu_fpu_tb.sv > "$OUTDIR/build.log" 2>&1
RC=$?
echo "build exit=$RC"
if [ "$RC" -ne 0 ]; then
  grep -E "^%(Error|Warning)" "$OUTDIR/build.log" | head -40
  exit 1
fi
echo "=== running ==="
"$OUTDIR/obj/fpu_tb" "+STIM=$OUTDIR/stim.txt" "+OUT=$OUTDIR/out.txt" | tail -5
python3 tools/refmodel/fpu_ref.py check --outdir "$OUTDIR"
