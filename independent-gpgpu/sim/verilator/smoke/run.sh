#!/usr/bin/env bash
# ============================================================================
# run.sh - build and run the minimal Verilator smoke test.
#
#   ./sim/verilator/smoke/run.sh
#
# Requires a working Verilator on PATH (see docs/verilator_setup.md).
#   VERILATOR=/path/to/verilator ./sim/verilator/smoke/run.sh
#   JOBS=4 ./sim/verilator/smoke/run.sh
# ============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERILATOR="${VERILATOR:-verilator}"
JOBS="${JOBS:-4}"
TOP="counter4"
EXE="smoke_counter4"
OBJ="${HERE}/build"

if ! command -v "$VERILATOR" >/dev/null 2>&1 && [ ! -x "$VERILATOR" ]; then
    echo "ERROR: '$VERILATOR' not found." >&2
    echo "  Install it with: scripts/setup_verilator.sh" >&2
    echo "  or point VERILATOR at an existing binary." >&2
    exit 1
fi

echo "== verilator version =="
"$VERILATOR" --version

echo
echo "== verilating + building (jobs=$JOBS) =="
rm -rf "$OBJ"
"$VERILATOR" --cc --exe --build -j "$JOBS" \
    -MAKEFLAGS "CXX=${CXX:-g++}" \
    --top-module "$TOP" \
    -Mdir "$OBJ" \
    -o "$EXE" \
    "$HERE/counter4.sv" "$HERE/sim_main.cpp"

echo
echo "== running $OBJ/$EXE =="
"$OBJ/$EXE"
