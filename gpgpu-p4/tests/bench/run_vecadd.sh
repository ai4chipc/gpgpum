#!/bin/bash
# End-to-end run of the real CuPBoP/Vortex VecAdd kernel image on our RTL.
#
# The host driver builds the device image, the kernel-argument block, the
# device buffers and the CPU golden result; the Verilator model runs the
# unmodified kernel image; the driver then compares the dumped result window
# against the golden.
#
# Usage: VERILATOR=/path/to/verilator tests/bench/run_vecadd.sh [config]
set -u

CFG="${1:-minimal}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1
OUT="${OUT:-$ROOT/build/vecadd}"
mkdir -p "$OUT" || exit 1

python3 tools/host/vecadd_host.py prepare --outdir "$OUT" --config "$CFG" || exit 1

PLUSARGS=()
while IFS= read -r line; do
  [ -n "$line" ] && PLUSARGS+=("$line")
done < "$OUT/launch.args"

bash sim/verilator/run_sim.sh "$CFG" "$OUT/image.hex" "${PLUSARGS[@]}" > "$OUT/sim.log" 2>&1
RC=$?
grep -E "^TB_RESULT|^TB_PASS|^TB_FAIL|^\[tb\]" "$OUT/sim.log" || true
if [ $RC -ne 0 ]; then
  echo "SIM-FAIL (exit $RC), see $OUT/sim.log"
  tail -40 "$OUT/sim.log"
  exit 1
fi

python3 tools/host/vecadd_host.py check --outdir "$OUT" || exit 1

# differential check: the functional reference model runs the very same image
# with the very same launch parameters and must produce the same result window
REFARGS=()
while IFS= read -r line; do
  [ -n "$line" ] && REFARGS+=("$line")
done < "$OUT/ref.args"

if ! python3 tools/refmodel/gpgpu_ref.py "${REFARGS[@]}" > "$OUT/ref.log" 2>&1; then
  echo "REF-FAIL (see $OUT/ref.log)"
  tail -20 "$OUT/ref.log"
  exit 1
fi
grep -E "^reference:" "$OUT/ref.log" || true
python3 tools/refmodel/compare.py "$OUT/c.rtl" "$OUT/c.ref" vecadd || exit 1

echo "vecadd end-to-end: PASS"
