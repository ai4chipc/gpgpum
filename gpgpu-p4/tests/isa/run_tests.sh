#!/bin/bash
# Build every ISA test, run it on the Verilator RTL model and on the functional
# reference model, and compare the resulting memory windows.
#
# Usage: VERILATOR=... tests/isa/run_tests.sh [config]
set -u

CFG="${1:-minimal}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT" || exit 1
OUT="build/isa"
mkdir -p "$OUT"

TESTS="$(cd tests/isa && ls *.S | sed 's/\.S$//' | sort)"
if [ -z "$TESTS" ]; then
  echo "no tests found" >&2
  exit 2
fi

FAILED=0
PASSED=0

# The differential tests cannot catch an encoding that the RTL and the reference
# model both misread, so the A-extension encodings are checked against llvm-mc
# output first.
echo "=================== amo encodings ==================="
if ! python3 scripts/check_amo_encodings.py; then
  echo "ENC-FAIL"
  FAILED=$((FAILED + 1))
fi

for t in $TESTS; do
  echo "=================== $t ==================="

  # launch parameters come from the per-test file when it exists
  LOAD_ADDR=0x10000
  SPARSE=0
  ENTRY=0x10000
  KARGS=0x20000
  ARGS="+ENTRY=0x10000 +KARGS=0x20000 +BLOCK_X=32 +BLOCK_Y=1 +BLOCK_Z=1 +GRID_X=1 +GRID_Y=1 +GRID_Z=1"
  GRID="1,1,1"
  BLOCK="32,1,1"
  DUMP_ADDR=0x30000
  DUMP_BYTES=256
  if [ -f "tests/isa/$t.args" ]; then
    # shellcheck disable=SC1090
    . "tests/isa/$t.args"
  fi

  if ! LOAD_ADDR="$LOAD_ADDR" bash tests/isa/build.sh "$t" "$OUT"; then
    echo "BUILD-FAIL $t"
    FAILED=$((FAILED + 1))
    continue
  fi

  # a test may live above the flat 16 MiB window, in which case it is loaded
  # through the sparse image instead of the flat one
  if [ "$SPARSE" = "1" ]; then
    FLAT="-"
    IMG="+SPARSE_IMAGE=$OUT/$t.sparse"
    REF_IMG="--sparse-image $OUT/$t.sparse"
  else
    FLAT="$OUT/$t.hex"
    IMG=""
    REF_IMG="--image $OUT/$t.hex"
  fi

  if ! bash sim/verilator/run_sim.sh "$CFG" "$FLAT" $IMG \
        "+DUMP_FILE=$OUT/$t.rtl" "+DUMP_ADDR=$DUMP_ADDR" "+DUMP_BYTES=$DUMP_BYTES" \
        $ARGS > "$OUT/$t.simlog" 2>&1; then
    echo "RUN-FAIL $t (see $OUT/$t.simlog)"
    tail -20 "$OUT/$t.simlog"
    FAILED=$((FAILED + 1))
    continue
  fi
  grep -E "^TB_RESULT|^TB_PASS|^TB_FAIL" "$OUT/$t.simlog" || true

  if ! python3 tools/refmodel/gpgpu_ref.py --config "$CFG" $REF_IMG \
        --entry "$ENTRY" --kargs "$KARGS" --grid "$GRID" --block "$BLOCK" \
        --dump-addr "$DUMP_ADDR" --dump-bytes "$DUMP_BYTES" --out "$OUT/$t.ref"; then
    echo "REF-FAIL $t"
    FAILED=$((FAILED + 1))
    continue
  fi

  if ! python3 tools/refmodel/compare.py "$OUT/$t.rtl" "$OUT/$t.ref" "$t"; then
    echo "DIFF-FAIL $t"
    FAILED=$((FAILED + 1))
    continue
  fi
  echo "OK $t"
  PASSED=$((PASSED + 1))
done

echo "================================================"
echo "passed=$PASSED failed=$FAILED"
if [ "$FAILED" -ne 0 ]; then
  exit 1
fi
echo "all tests passed"
