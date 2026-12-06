#!/bin/bash
# Build the level-1 vector-add benchmark into a GPU kernel image + host object.
#
#   bash benchmarks/level1/vecadd/build.sh
#
# Requires the toolchain:
#   bash software/toolchain/build_toolchain.sh
#   source software/toolchain/env.sh
#
# Artifacts (in this directory):
#   vecadd.elf        RISC-V GPU kernel ELF
#   vecadd.vxbin      Vortex kernel image
#   vecadd.dump       llvm-objdump -D of the kernel
#   vecadd-host.o     x86_64 host object
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "$HERE/../.." && pwd)"
bash "$REPO/scripts/gpgpu-cc" -o "$HERE" "$HERE/vecadd.cu"
echo
echo "kernel image : $HERE/vecadd.vxbin"
echo "kernel ELF   : $HERE/vecadd.elf"
echo "disassembly  : $HERE/vecadd.dump"
echo "host object  : $HERE/vecadd-host.o"
