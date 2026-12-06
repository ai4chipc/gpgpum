#!/usr/bin/env bash
# =============================================================================
# smoke/sim.sh -- simulate the AXI-Lite register block (xsim).
#
# Functional check of the bring-up skeleton: register map, byte enables,
# counter behaviour.  Run on the FPGA server (or any machine with Vivado).
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
XILINX_DIR="$(cd "$HERE/.." && pwd)"
OUT_DIR="${1:-$HERE/build/sim}"

# shellcheck disable=SC1091
. "$XILINX_DIR/scripts/vivado_env.sh" "${VIVADO_VERSION:-2024.1}"

mkdir -p "$OUT_DIR"
cd "$OUT_DIR"

xvlog --sv -nolog \
  "$HERE/rtl/smoke_axi_lite.sv" \
  "$HERE/rtl/smoke_tb.sv"
xelab -nolog -debug typical smoke_tb -s smoke_tb_sim
xsim -nolog smoke_tb_sim -runall
