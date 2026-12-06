#!/bin/bash
# selftest.sh -- build the host driver and run the four board tests against
# the in-process model of the register block and of the device memory.
#
# WHAT A PASS HERE MEANS
#   The host side code paths work: the flat image is loaded into aperture 0,
#   the sparse kernel image into aperture 1, the mapped regions into aperture
#   2, the DCRs are programmed, the launch is issued, the completion is
#   polled, the result window is read back through the host window and
#   compared against the CPU golden.
#
# WHAT A PASS HERE DOES NOT MEAN
#   * It is NOT a board level verification.  The Alveo V80 was not flashed
#     in this phase and no board level test was executed.
#   * It says NOTHING about the RTL.  The sim backend is a register/memory
#     model; it executes no kernel at all, so it can neither validate nor
#     invalidate the GPU design.
#   * The golden is injected into the device memory before the launch
#     (--load-golden) so that the read back and the comparison path can be
#     exercised.  It is the CPU golden of the benchmark, never a hardware
#     result.
#   * A pass at a REDUCED problem size says nothing about the default size of
#     the benchmark.
#
# Usage: ./selftest.sh
# Environment:
#   PYTHON        python interpreter (default: python3)
#   BUILD         build directory (default: <this dir>/build)
#   SELFTEST_DIR  artefact directory (default: <BUILD>/selftest)

set -u

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
PYTHON="${PYTHON:-python3}"
BUILD="${BUILD:-$HERE/build}"
SELFTEST_DIR="${SELFTEST_DIR:-$BUILD/selftest}"
BIN="$BUILD/sim/gpgpu_board_test"
CONFIG="${CONFIG:-minimal}"

# On a Windows host the linker appends .exe; on Linux it does not.
if [ ! -x "$BIN" ] && [ -x "$BIN.exe" ]; then
    BIN="$BIN.exe"
fi

# The four board tests of the project spec (section 11):
#   Vector Addition, Reduction, Shared Memory, GEMM.
# The fields are separated by '|' because the descriptions contain spaces.
# The last two fields are the benchmark constant that carries the problem
# size and the reduced value used for the capacity check.
TEST_LIST="vecadd|level1|Vector Addition|N_ELEMENTS|256
reduction|level2|Reduction|N|128
shared_memory|level2|Shared Memory|N|128
naive_gemm|level3|GEMM|N|8"

echo "==========================================================="
echo " gpgpu host self test (sim backend)"
echo "==========================================================="
echo "repository  : $ROOT"
echo "artefacts   : $SELFTEST_DIR"
echo ""
echo "NOTICE: the Alveo V80 was not flashed in this phase."
echo "NOTICE: no board level verification has been performed."
echo "NOTICE: the sim backend is a register/memory model, not an RTL"
echo "        simulation; a pass below is not a board result."
echo ""

if [ ! -x "$BIN" ]; then
    echo "building $BIN"
    if ! make -C "$HERE" BUILD="$BUILD" all; then
        echo "SELFTEST-FAIL: the build failed"
        exit 1
    fi
    if [ ! -x "$BIN" ] && [ -x "$BIN.exe" ]; then
        BIN="$BIN.exe"
    fi
fi

pass=0
fail=0

# prepare_and_run <artefact dir> <bench.py> <kernel elf> <kernel vxbin>
prepare_and_run() {
    dir="$1"
    bench="$2"
    elf="$3"
    vxbin="$4"
    shift 4

    mkdir -p "$dir" || exit 1

    kind="synthetic (no kernel binary: the model executes no code)"
    if [ -n "$elf" ] && [ -f "$vxbin" ]; then
        if "$PYTHON" "$HERE/golden.py" --bench "$bench" --outdir "$dir" \
             --elf "$elf" --vxbin "$vxbin" --build-dir "$(dirname "$elf")" \
             "$@" > "$dir/prepare.log" 2>&1; then
            kind="real kernel binary ($elf)"
        else
            echo "warning: the real prepare failed, falling back to the"
            echo "         synthetic artefact layout (see $dir/prepare.log)"
            elf=""
        fi
    fi
    if [ -z "$elf" ]; then
        if ! "$PYTHON" "$HERE/golden.py" --bench "$bench" --outdir "$dir" \
             "$@" > "$dir/prepare.log" 2>&1; then
            echo "FAIL: the artefacts could not be prepared"
            tail -20 "$dir/prepare.log"
            return 1
        fi
    fi
    echo "artefacts : $kind"

    if "$BIN" "$dir" --backend sim --golden "$dir/golden.hex" --load-golden \
         --name "$(basename "$dir")" > "$dir/run.log" 2>&1; then
        grep '^RESULT:' "$dir/run.log" || true
        grep 'arena ' "$dir/prepare.log" || true
        return 0
    fi
    grep '^RESULT:' "$dir/run.log" || true
    echo "FAIL (see $dir/run.log)"
    tail -20 "$dir/run.log"
    return 1
}

while IFS='|' read -r name level desc knob small; do
    [ -n "$name" ] || continue
    dir="$SELFTEST_DIR/$name"
    bench="$ROOT/benchmarks/$level/$name/bench.py"

    echo "-----------------------------------------------------------"
    echo "test: $desc  (benchmarks/$level/$name)"
    echo "-----------------------------------------------------------"

    if [ ! -f "$bench" ]; then
        echo "SKIP $name: $bench is missing"
        fail=$((fail + 1))
        continue
    fi

    # A real kernel binary makes the artefacts real; the repository keeps one
    # for vecadd, and tests/bench/run_bench.sh produces one per benchmark.
    elf=""
    vxbin=""
    for cand in "$ROOT/benchmarks/$level/$name/$name.elf" \
                "$ROOT/build/bench/${name}_${CONFIG}/build/$name.elf" \
                "$ROOT/build/bench/$name/build/$name.elf"; do
        if [ -f "$cand" ]; then
            elf="$cand"
            vxbin="${cand%.elf}.vxbin"
            break
        fi
    done

    echo "-- default problem size --"
    if prepare_and_run "$dir" "$bench" "$elf" "$vxbin"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
    fi

    echo "-- reduced problem size ($knob=$small) --"
    if prepare_and_run "$SELFTEST_DIR/${name}_small" "$bench" "" "" \
         --set "$knob=$small"; then
        pass=$((pass + 1))
    else
        fail=$((fail + 1))
    fi
    echo ""
done <<EOF
$TEST_LIST
EOF

echo "==========================================================="
echo " summary (sim backend only)"
echo "==========================================================="
while IFS='|' read -r name level desc knob small; do
    [ -n "$name" ] || continue
    for suffix in "" "_small"; do
        label="$name$suffix"
        if grep -q "^RESULT: SIM-PASS" "$SELFTEST_DIR/$label/run.log" 2>/dev/null; then
            printf "  %-20s %-18s SIM-PASS\n" "$label" "$desc"
        else
            printf "  %-20s %-18s FAILED\n" "$label" "$desc"
        fi
    done
done <<EOF
$TEST_LIST
EOF
echo ""
echo "passed in the model : $pass"
echo "failed in the model : $fail"
echo ""
echo "CAPACITY: the model uses the aperture sizes of the RTL bring-up build"
echo "          (AP0 8 MiB, AP1 1 MiB, AP2 2 MiB).  The on-chip backend is"
echo "          URAM: the device has 463 tiles, about 16.6 MiB in total, and"
echo "          the GPU caches need part of it.  A benchmark whose buffers do"
echo "          not fit into AP0 has to run at a reduced problem size, and"
echo "          such a run says nothing about the default size."
echo ""
echo "REMINDER: these results come from the in-process model.  They are"
echo "         NOT board level verification and they say nothing about the"
echo "         RTL.  The card was not flashed and no kernel was executed."

if [ "$fail" -ne 0 ]; then
    exit 1
fi
exit 0
