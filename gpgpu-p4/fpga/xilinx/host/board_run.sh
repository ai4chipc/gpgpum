#!/usr/bin/env bash
# -----------------------------------------------------------------------------
# board_run.sh -- run the four board level tests of the project spec (section
# 11) against the flashed card and collect the measured numbers.
#
# Usage:
#   fpga/xilinx/host/board_run.sh --artefacts DIR --out DIR [--clock-mhz N]
#                                 [--timeout-ms N] [--dma-base HEX]
#
# --artefacts holds one sub-directory per test (vecadd, reduction,
# shared_memory, naive_gemm), each produced by
#   python3 fpga/xilinx/host/golden.py --bench ... --elf ... --vxbin ...
#
# The script writes DIR/out/<test>.log and DIR/out/summary.txt.  Nothing is
# reported as a pass unless the result window read back from the card matches
# the CPU golden word for word.
# -----------------------------------------------------------------------------
set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
ART=""
OUT=""
CLOCK_MHZ=20
TIMEOUT_MS=600000
DMA_BASE=0x4000000000
BUILD="$HERE/build"

while [ $# -gt 0 ]; do
  case "$1" in
    --artefacts)  ART="$2"; shift 2 ;;
    --out)        OUT="$2"; shift 2 ;;
    --clock-mhz)  CLOCK_MHZ="$2"; shift 2 ;;
    --timeout-ms) TIMEOUT_MS="$2"; shift 2 ;;
    --dma-base)   DMA_BASE="$2"; shift 2 ;;
    --build)      BUILD="$2"; shift 2 ;;
    -h|--help)    sed -n 2,20p "$0"; exit 0 ;;
    *) echo "error: unknown option $1" >&2; exit 2 ;;
  esac
done

if [ -z "$ART" ] || [ -z "$OUT" ]; then
  echo "error: --artefacts and --out are required" >&2; exit 2
fi
mkdir -p "$OUT"

BIN_PROBE="$BUILD/qdma/gpgpu_board_probe"
BIN_TEST="$BUILD/qdma/gpgpu_board_test"
for b in "$BIN_PROBE" "$BIN_TEST"; do
  if [ ! -x "$b" ]; then
    echo "error: $b is missing; run make qdma first" >&2; exit 3
  fi
done

TESTS="vecadd reduction shared_memory naive_gemm"

echo "==========================================================="
echo " board level run"
echo "==========================================================="
echo "artefacts : $ART"
echo "out       : $OUT"
echo "clock     : $CLOCK_MHZ MHz"
echo "dma base  : $DMA_BASE"
echo "date      : $(date)"
echo

echo "---- probe ----------------------------------------------------------"
"$BIN_PROBE" --backend qdma --dma-base "$DMA_BASE" > "$OUT/probe.log" 2>&1
probe_rc=$?
cat "$OUT/probe.log"
echo

pass=0
fail=0
: > "$OUT/summary.txt"

for t in $TESTS; do
  dir="$ART/$t"
  echo "---- $t ----------------------------------------------------------"
  if [ ! -d "$dir" ]; then
    echo "SKIP: $dir is missing"
    fail=$((fail + 1))
    echo "$t SKIP" >> "$OUT/summary.txt"
    continue
  fi
  "$BIN_TEST" "$dir" --backend qdma --dma-base "$DMA_BASE" \
      --golden "$dir/golden.hex" --clock-mhz "$CLOCK_MHZ" \
      --timeout-ms "$TIMEOUT_MS" --name "$t" --dump-dir "$OUT" \
      > "$OUT/$t.log" 2>&1
  rc=$?
  grep -E "^\[metrics\]|^RESULT:" "$OUT/$t.log" || true
  if [ "$rc" -eq 0 ]; then
    pass=$((pass + 1))
    echo "$t PASS" >> "$OUT/summary.txt"
  else
    fail=$((fail + 1))
    echo "$t FAIL" >> "$OUT/summary.txt"
    tail -25 "$OUT/$t.log"
  fi
  echo
done

echo "==========================================================="
echo " summary"
echo "==========================================================="
cat "$OUT/summary.txt"
echo "probe rc   : $probe_rc"
echo "passed     : $pass"
echo "failed     : $fail"
echo "BOARD_RUN_DONE"
if [ "$probe_rc" -ne 0 ] || [ "$fail" -ne 0 ]; then
  exit 1
fi
exit 0