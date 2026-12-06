#!/bin/bash
# Build one CUDA benchmark with the real CuPBoP/Vortex toolchain and run the
# resulting kernel image on our RTL, then check it against the CPU golden and
# against the functional reference model.
#
# Usage: VERILATOR=/path/to/verilator tests/bench/run_bench.sh <level/name> [config]
#
# A benchmark directory is benchmarks/<level>/<name>/ and must hold
#   <name>.cu    the real CUDA source
#   bench.py     the launch description (grid/block/buffers/golden); it may also
#                define CC_FLAGS, a list of extra gpgpu-cc arguments
set -u

NAME="${1:?usage: run_bench.sh <level/name> [config]}"
CFG="${2:-minimal}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1

BENCHDIR="$ROOT/benchmarks/$NAME"
BASE="$(basename "$NAME")"
SRC="$BENCHDIR/$BASE.cu"
if [ ! -f "$SRC" ]; then
  echo "no CUDA source at $SRC" >&2
  exit 2
fi
if [ ! -f "$BENCHDIR/bench.py" ]; then
  echo "no bench.py in $BENCHDIR" >&2
  exit 2
fi

TAG="$(echo "$NAME" | tr "/" "_")"
OUT="${OUT:-$ROOT/build/bench/${TAG}_${CFG}}"
BUILD="$OUT/build"
mkdir -p "$BUILD" || exit 1

# A benchmark may ask for extra compiler flags (a vendored public suite whose
# problem size or companion headers have to be selected on the command line).
# bench.py exposes them as CC_FLAGS, one argv entry per line.
CCFLAGS=()
if [ -f "$BENCHDIR/bench.py" ]; then
  while IFS= read -r flag; do
    [ -n "$flag" ] && CCFLAGS+=("$flag")
  done < <(python3 -c '
import importlib.util, sys
spec = importlib.util.spec_from_file_location("bench", sys.argv[1])
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
for f in getattr(mod, "CC_FLAGS", []):
    print(f)
' "$BENCHDIR/bench.py")
fi

echo "=================== $NAME ($CFG) ==================="
if ! bash scripts/gpgpu-cc -o "$BUILD" "${CCFLAGS[@]}" "$SRC" > "$OUT/compile.log" 2>&1; then
  echo "COMPILE-FAIL $NAME (see $OUT/compile.log)"
  tail -30 "$OUT/compile.log"
  exit 1
fi
grep -E "VORTEX_SCHEDULE_FLAG" "$OUT/compile.log" || true

if ! python3 tools/host/gpgpu_host.py prepare \
      --bench "$BENCHDIR/bench.py" --outdir "$OUT" --build-dir "$BUILD" \
      --config "$CFG" --elf "$BUILD/$BASE.elf" --vxbin "$BUILD/$BASE.vxbin" \
      > "$OUT/prepare.log" 2>&1; then
  echo "PREPARE-FAIL $NAME (see $OUT/prepare.log)"
  cat "$OUT/prepare.log"
  exit 1
fi
cat "$OUT/prepare.log"

PLUSARGS=()
while IFS= read -r line; do
  [ -n "$line" ] && PLUSARGS+=("$line")
done < "$OUT/launch.args"

# The kernel program lives in the sparse image (it is linked at 0x180000000,
# far above the flat window) while the kernel-argument block and the device
# buffers live in the flat image, so BOTH have to be handed to the testbench:
# run_sim.sh only adds +IMAGE when the image argument is not "-".
bash sim/verilator/run_sim.sh "$CFG" "$OUT/image.hex" "${PLUSARGS[@]}" > "$OUT/sim.log" 2>&1
RC=$?
grep -E "^TB_RESULT|^TB_PASS|^TB_FAIL|^\[tb\]" "$OUT/sim.log" || true
if [ $RC -ne 0 ]; then
  echo "SIM-FAIL $NAME (exit $RC), see $OUT/sim.log"
  tail -40 "$OUT/sim.log"
  exit 1
fi

REFARGS=()
while IFS= read -r line; do
  [ -n "$line" ] && REFARGS+=("$line")
done < "$OUT/ref.args"

if ! python3 tools/refmodel/gpgpu_ref.py "${REFARGS[@]}" > "$OUT/ref.log" 2>&1; then
  echo "REF-FAIL $NAME (see $OUT/ref.log)"
  tail -20 "$OUT/ref.log"
  exit 1
fi

python3 tools/host/gpgpu_host.py check --bench "$BENCHDIR/bench.py" --outdir "$OUT"
RC=$?
if [ $RC -ne 0 ]; then
  echo "CHECK-FAIL $NAME"
  exit 1
fi
echo "PASS $NAME ($CFG)"
