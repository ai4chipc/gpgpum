# Lint the RTL with Verilator.
# Usage: VERILATOR=/path/to/verilator [OUTDIR=dir] scripts/lint_rtl.sh [config-name]
set -u
CFG="${1:-minimal}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
VERILATOR="${VERILATOR:-verilator}"
OUTDIR="${OUTDIR:-build}"
if ! mkdir -p "$OUTDIR" 2>/dev/null || [ ! -w "$OUTDIR" ]; then
  OUTDIR="/tmp/gpgpu-build"
  mkdir -p "$OUTDIR"
fi
python3 scripts/gen_config.py "$CFG" --outdir "$OUTDIR" || exit 1
PKG="$OUTDIR/$CFG/rtl/gpu_config_pkg.sv"
RTL="$(find rtl -name '*.sv' | sort)"
echo "=== $("$VERILATOR" --version) config=$CFG outdir=$OUTDIR ==="
"$VERILATOR" --lint-only -Wno-fatal --top-module gpu_top "$PKG" $RTL > "/tmp/lint_$CFG.log" 2>&1
RC=$?
echo "exit=$RC"
echo "--- errors: $(grep -c '^%Error' "/tmp/lint_$CFG.log") ---"
grep -E "^%Error" "/tmp/lint_$CFG.log" | head -60
echo "--- warnings: $(grep -c '^%Warning' "/tmp/lint_$CFG.log") ---"
grep -E "^%Warning" "/tmp/lint_$CFG.log" | head -40
