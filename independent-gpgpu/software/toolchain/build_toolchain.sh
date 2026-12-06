#!/bin/bash
# Reproducible build of the CUDA -> RISC-V GPU kernel toolchain.
#
#   bash software/toolchain/build_toolchain.sh
#
# Installs into $TOOLDIR (default $HOME/tools):
#
#   llvm-vortex          clang/llvm 20.1.8, vortexgpgpu/llvm vortex_3.x
#                        (prebuilt bundle, tag v3.0.4 of vortex-toolchain-prebuilt)
#   riscv64-gnu-toolchain  bare-metal RISC-V GCC  (same bundle)
#   riscv32-gnu-toolchain  bare-metal RISC-V GCC  (same bundle, optional)
#   libc64 / libcrt64     musl libc + compiler-rt builtins (same bundle)
#   libc32 / libcrt32     (same bundle, optional)
#   cuda-12.1             CUDA 12.1 headers only, from NVIDIA's redistributables
#   local/lib             libtinfo.so shim (the host has the runtime, not the -dev symlink)
#
# It then builds the CuPBoP_Vortex translators (kernelTranslator, hostTranslator)
# and the CUDA host runtime against that toolchain.
#
# Nothing here needs sudo, an NVIDIA GPU or a CUDA driver.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../.." && pwd)"
export TOOLDIR="${TOOLDIR:-$HOME/tools}"
WORK="${WORK:-$HOME/tools-src/dl}"

# Locked versions.
VORTEX_TOOLCHAIN_TAG=v3.0.4          # tag of vortexgpgpu/vortex-toolchain-prebuilt
VORTEX_OSVERSION=ubuntu/focal        # bundle flavour for Ubuntu 22.04
PREBUILT_REPO=vortexgpgpu/vortex-toolchain-prebuilt
CUPBOP_REPO=cupbop/CuPBoP_Vortex
CUPBOP_COMMIT=d289d365f3863dcf87ed196514ab75911a24c7c6   # branch vortex3.0
CUDA_REDIST=https://developer.download.nvidia.com/compute/cuda/redist
CUDA_REDIST_JSON=distrib_12.1.1.json

# raw.githubusercontent.com has no DNS entry on the EDA server; the GitHub Pages
# IP is supplied explicitly so TLS/SNI validation still applies.
RAW_IP=185.199.108.133
RAW="https://raw.githubusercontent.com/$PREBUILT_REPO/$VORTEX_TOOLCHAIN_TAG"

mkdir -p "$WORK" "$TOOLDIR"

fetch() { # <repo-subpath> <file> [expected-size]
  local sub=$1 name=$2 size=${3:-0} out="$WORK/$2"
  local url="https://raw.githubusercontent.com/$PREBUILT_REPO/$VORTEX_TOOLCHAIN_TAG/$sub/$name"
  local attempt=0 have=0
  while [ $attempt -lt 30 ]; do
    attempt=$((attempt+1))
    have=0; [ -f "$out" ] && have=$(stat -c %s "$out")
    if [ "$size" != "0" ] && [ "$have" = "$size" ]; then return 0; fi
    curl -sS --resolve "raw.githubusercontent.com:443:$RAW_IP" -C - --max-time 1800 -o "$out" "$url"
    have=0; [ -f "$out" ] && have=$(stat -c %s "$out")
    if [ "$size" != "0" ] && [ "$have" = "$size" ]; then return 0; fi
    if [ "$size" = "0" ] && [ "$have" = "0" ]; then return 1; fi
    sleep 2
  done
  echo "error: could not fetch $name" >&2
  return 1
}

fetch_split() { # <component> <tarball> <repo-subpath>
  local comp=$1 tarball=$2 sub=$3 x
  rm -f "$WORK/$tarball"
  for x in aa ab ac ad ae af ag ah ai aj ak al am an ao ap aq ar as at au av aw ax ay az; do
    fetch "$sub" "$tarball.part$x" || break
  done
  for x in aa ab ac ad ae af ag ah ai aj ak al am an ao ap aq ar as at au av aw ax ay az; do
    [ -f "$WORK/$tarball.part$x" ] || continue
    fetch "$sub" "$tarball.part$x" &
  done
  wait
  cat "$WORK/$tarball".part* > "$WORK/$tarball"
  tar -xjf "$WORK/$tarball" -C "$WORK"
  rm -rf "$TOOLDIR/$comp"; mv "$WORK/$comp" "$TOOLDIR/"
  rm -f "$WORK/$tarball" "$WORK/$tarball".part*
}

fetch_single() { # <component> <tarball> <repo-subpath>
  local comp=$1 tarball=$2 sub=$3
  fetch "$sub" "$tarball" || { echo "error: $tarball missing" >&2; return 1; }
  tar -xjf "$WORK/$tarball" -C "$WORK"
  rm -rf "$TOOLDIR/$comp"; mv "$WORK/$comp" "$TOOLDIR/"
  rm -f "$WORK/$tarball"
}

echo "== Vortex prebuilt toolchain $VORTEX_TOOLCHAIN_TAG ($VORTEX_OSVERSION) =="
fetch_split llvm-vortex          llvm-vortex.tar.bz2          "llvm-vortex/$VORTEX_OSVERSION"
fetch_split riscv64-gnu-toolchain riscv64-gnu-toolchain.tar.bz2 "riscv64-gnu-toolchain/$VORTEX_OSVERSION"
fetch_single libcrt64            libcrt64.tar.bz2             libcrt64
fetch_single libc64              libc64.tar.bz2               libc64
fetch_split riscv32-gnu-toolchain riscv32-gnu-toolchain.tar.bz2 "riscv32-gnu-toolchain/$VORTEX_OSVERSION"
fetch_single libcrt32            libcrt32.tar.bz2             libcrt32
fetch_single libc32              libc32.tar.bz2               libc32

echo "== CUDA 12.1 headers (redistributable components; no GPU, no driver) =="
mkdir -p "$TOOLDIR/cuda-12.1"
curl -sL --max-time 300 -o "$WORK/redistrib_12.1.1.json" \
     "https://developer.download.nvidia.com/compute/cuda/redist/redistrib_12.1.1.json"
for c in cuda_cudart cuda_nvcc cuda_nvvm cuda_cccl cuda_nvrtc libcurand; do
  rel=$(python3 -c "
import json
d=json.load(open('$WORK/redistrib_12.1.1.json'))
r=d.get('$c')
print(r['linux-x86_64']['relative_path'] if r else '')")
  [ -z "$rel" ] && continue
  base=$(basename "$rel")
  [ -f "$WORK/$base" ] || curl -sL --max-time 1800 -o "$WORK/$base" "$CUDA_REDIST/$rel"
  rm -rf "$WORK/x"; mkdir -p "$WORK/x"; tar -xf "$WORK/$base" -C "$WORK/x"
  d=$(find "$WORK/x" -maxdepth 1 -mindepth 1 -type d | head -1)
  cp -a "$d"/include/. "$TOOLDIR/cuda-12.1/include/" 2>/dev/null || true
  cp -a "$d"/lib/.     "$TOOLDIR/cuda-12.1/lib/"     2>/dev/null || true
  cp -a "$d"/bin/.     "$TOOLDIR/cuda-12.1/bin/"     2>/dev/null || true
  cp -a "$d"/nvvm/.    "$TOOLDIR/cuda-12.1/nvvm/"    2>/dev/null || true
  rm -rf "$WORK/x"
done
printf 'CUDA Version 12.1.105\n' > "$TOOLDIR/cuda-12.1/version.txt"

echo "== libtinfo shim (host ships libtinfo.so.6 but not the -dev symlink) =="
mkdir -p "$TOOLDIR/local/lib"
ln -sf /usr/lib/x86_64-linux-gnu/libtinfo.so.6 "$TOOLDIR/local/lib/libtinfo.so"

echo "== CuPBoP_Vortex ($CUPBOP_REPO @ $CUPBOP_COMMIT) =="
CUPBOP_SRC="$REPO_ROOT/third_party/CuPBoP_Vortex"
if [ ! -d "$CUPBOP_SRC/compilation" ]; then
  mkdir -p "$REPO_ROOT/third_party"
  curl -sL --max-time 900 -o "$WORK/cupbop.tar.gz" \
       "https://codeload.github.com/$CUPBOP_REPO/tar.gz/$CUPBOP_COMMIT"
  tar -xzf "$WORK/cupbop.tar.gz" -C "$REPO_ROOT/third_party"
  mv "$REPO_ROOT/third_party"/CuPBoP_Vortex-* "$CUPBOP_SRC"
fi
# The CUDA headers the CuPBoP host runtime includes by name.
mkdir -p "$CUPBOP_SRC/runtime/threadPool/include"
cp -n "$TOOLDIR/cuda-12.1/include/"*.h "$CUPBOP_SRC/runtime/threadPool/include/" 2>/dev/null || true

export VORTEX_HOME="$REPO_ROOT/third_party/vortex"
export VORTEX_PATH="$VORTEX_HOME/build64"
export VORTEX_ARCHITECTURE=64
export LLVM_PREFIX="$TOOLDIR/llvm-vortex"
export LLVM_CONFIG_PATH="$LLVM_PREFIX/bin/llvm-config"
export CUDA_PATH="$TOOLDIR/cuda-12.1"
export PATH="$LLVM_PREFIX/bin:$PATH"
export LD_LIBRARY_PATH="$LLVM_PREFIX/lib:${LD_LIBRARY_PATH:-}"
export VORTEX_CONFIGS="-DVX_CFG_NUM_CORES=4 -DVX_CFG_NUM_WARPS=16 -DVX_CFG_NUM_THREADS=32 -DVX_CFG_EXT_A_ENABLE -DVX_CFG_EXT_ZACAS_ENABLE -DVX_CFG_L2_ENABLE"

XCFG=$(python3 "$VORTEX_HOME/ci/gen_config.py" --config="$VORTEX_HOME/VX_config.toml" \
        --cflags="$VORTEX_CONFIGS -DVX_CFG_XLEN=64")
rm -rf "$CUPBOP_SRC/build"; mkdir -p "$CUPBOP_SRC/build"; cd "$CUPBOP_SRC/build"
cmake .. -DLLVM_CONFIG_PATH="$LLVM_CONFIG_PATH" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_CXX_FLAGS="$XCFG" \
      -DCMAKE_EXE_LINKER_FLAGS="-L$TOOLDIR/local/lib" \
      -DCMAKE_SHARED_LINKER_FLAGS="-L$TOOLDIR/local/lib"
make -j"${JOBS:-8}" kernelTranslator hostTranslator vortexRuntime ThreadPool

echo
echo "Toolchain installed in $TOOLDIR"
"$LLVM_PREFIX/bin/clang" --version
ls "$TOOLDIR"
