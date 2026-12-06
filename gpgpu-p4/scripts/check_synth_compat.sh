#!/bin/bash
# Elaborate the RTL with the slang frontend inside Yosys and run the net
# checks.  This is the fast gate that catches what the Verilator lint does
# not: use before declaration, loop bounds that are not constant, and nets
# with more than one driver.  It stops before technology mapping, so it runs
# in minutes instead of hours.
#
# Usage: scripts/check_synth_compat.sh [config] [outdir]
set -u
CFG="${1:-minimal}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${2:-/tmp/gpgpu-synth-compat}"
IMAGE="${ORFS_IMAGE:-openroad/orfs:26Q3-52-gc90beac09}"

rm -rf "$OUT"
mkdir -p "$OUT" || exit 1
python3 "$ROOT/scripts/gen_config.py" "$CFG" --outdir "$OUT" > /dev/null || exit 1
PKG="$OUT/$CFG/rtl/gpu_config_pkg.sv"
RTL="$(find "$ROOT/rtl" -name '*.sv' | sort | tr '\n' ' ')"

{
  echo 'plugin -i slang'
  echo "read_slang -D SYNTHESIS --keep-hierarchy --compat=vcs --ignore-assertions --top gpu_top $PKG $RTL"
  echo 'hierarchy -check -top gpu_top'
  echo 'proc'
  echo 'opt_expr'
  echo 'opt_clean'
  echo 'check -assert'
  echo "tee -o $OUT/cell_statistics.txt stat"
} > "$OUT/elaborate.ys"

docker run --rm --user "$(id -u):$(id -g)" --env HOME="$OUT" \
  --volume "$ROOT:$ROOT" --volume "$OUT:$OUT" --workdir "$OUT" \
  "$IMAGE" \
  bash -lc "source /OpenROAD-flow-scripts/env.sh; yosys -l $OUT/elaborate.log $OUT/elaborate.ys" \
  > "$OUT/elaborate.stdout" 2>&1
RC=$?

echo "=== slang elaborate + check: config=$CFG exit=$RC ==="
grep -E '^ERROR|^Warning' "$OUT/elaborate.log" | head -60 || true
exit $RC
