#!/bin/bash
# Build one ISA test kernel into a flat memory image for the Verilator testbench.
#
# Usage: tests/isa/build.sh <test-name> [outdir]
#   e.g. tests/isa/build.sh t01_arith build/isa
#
# Environment:
#   LLVM_BIN   directory holding clang / llvm-objcopy (vortexgpgpu/llvm build)
#   LOAD_ADDR  load address in bytes (default 0x10000)
set -eu

TEST="${1:?usage: build.sh <test-name> [outdir]}"
OUT="${2:-build/isa}"
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LLVM_BIN="${LLVM_BIN:-$HOME/tools/llvm-vortex/bin}"
LOAD_ADDR="${LOAD_ADDR:-0x10000}"

if [ ! -x "$LLVM_BIN/clang" ]; then
  echo "ERROR: clang not found in LLVM_BIN=$LLVM_BIN" >&2
  exit 3
fi

mkdir -p "$OUT"
SRC="$ROOT/tests/isa/$TEST.S"
ELF="$OUT/$TEST.elf"
BIN="$OUT/$TEST.bin"
HEX="$OUT/$TEST.hex"

"$LLVM_BIN/clang" \
  --target=riscv64 -march=rv64imafd_xvortex -mabi=lp64d \
  -nostdlib -static -fno-pic -mcmodel=medany \
  -fuse-ld=lld \
  -Wl,--no-relax -Wl,-Ttext=$LOAD_ADDR -Wl,--entry=_start \
  "$SRC" -o "$ELF"

"$LLVM_BIN/llvm-objcopy" -O binary "$ELF" "$BIN"
python3 "$ROOT/tests/isa/bin2hex.py" "$BIN" "$HEX" "$LOAD_ADDR"
python3 "$ROOT/tests/isa/bin2sparse.py" "$BIN" "$OUT/$TEST.sparse" "$LOAD_ADDR"
echo "built $HEX"
