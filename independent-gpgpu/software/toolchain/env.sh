#!/bin/bash
# Environment for the CUDA -> RISC-V GPU kernel toolchain.
#
#   source software/toolchain/env.sh
#
# Everything below points at a toolchain installed by
# software/toolchain/build_toolchain.sh.  Override TOOLDIR before sourcing if
# the toolchain lives somewhere else; every other path is derived from it.
#
# The toolchain is the one Vortex 3.0 ships:
#   * llvm-vortex        clang 20.1.8 (vortexgpgpu/llvm vortex_3.x) -- CUDA front end
#                         + RISC-V backend with the +xvortex / +zicond extensions
#   * riscv64-gnu-toolchain   bare-metal RISC-V GCC (sysroot for the kernel link)
#   * libc64 / libcrt64      musl libc + compiler-rt builtins for riscv64
#   * cuda-12.1              CUDA 12.1 headers only (no NVIDIA GPU, no driver)
#   * CuPBoP_Vortex          CUDA -> Vortex kernel/host translators (MIT)

# --- where the toolchain lives -------------------------------------------------
export TOOLDIR="${TOOLDIR:-$HOME/tools}"

# --- LLVM for Vortex (clang 20) ------------------------------------------------
export LLVM_PREFIX="$TOOLDIR/llvm-vortex"
export LLVM_CONFIG_PATH="$LLVM_PREFIX/bin/llvm-config"

# --- RISC-V GNU toolchain / libc / compiler-rt ---------------------------------
export RISCV_TOOLCHAIN="$TOOLDIR/riscv64-gnu-toolchain"
export RISCV_PREFIX=riscv64-unknown-elf
export RISCV_TOOLCHAIN_PATH="$RISCV_TOOLCHAIN"
export RISCV_SYSROOT="$RISCV_TOOLCHAIN/$RISCV_PREFIX"
export LIBC_PATH="$TOOLDIR/libc64"
export LIBCRT_PATH="$TOOLDIR/libcrt64"

# --- CUDA 12.1 (headers for clang's CUDA front end; no GPU, no driver) --------
export CUDA_PATH="$TOOLDIR/cuda-12.1"

# --- Vortex 3.0 software tree (no RTL, no simulator) --------------------------
# VORTEX_HOME is the Vortex *source* root (sw/, ci/, docs/); VORTEX_PATH is the
# directory that holds the generated build products (VX_types.h, libvortex.a).
export VORTEX_HOME="${VORTEX_HOME:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../../third_party/vortex" && pwd)}"
export VORTEX_PATH="${VORTEX_PATH:-$VORTEX_HOME/build64}"
export VORTEX_ARCHITECTURE=64

# --- CuPBoP_Vortex ------------------------------------------------------------
export CuPBoP_PATH="${CuPBoP_PATH:-$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../../third_party/CuPBoP_Vortex" && pwd)}"

# --- host side ----------------------------------------------------------------
export PATH="$LLVM_PREFIX/bin:$RISCV_TOOLCHAIN/bin:$CUDA_PATH/bin:$PATH"
export LD_LIBRARY_PATH="$LLVM_PREFIX/lib:${LD_LIBRARY_PATH:-}"

# --- hardware configuration the CUDA examples are built for -------------------
# 4 cores x 16 warps x 32 threads, A + Zacas + L2 enabled (the configuration
# CuPBoP_Vortex's Vortex 3.0 CI uses for the CUDA examples).
export VORTEX_CONFIGS="-DVX_CFG_NUM_CORES=4 -DVX_CFG_NUM_WARPS=16 -DVX_CFG_NUM_THREADS=32 -DVX_CFG_EXT_A_ENABLE -DVX_CFG_EXT_ZACAS_ENABLE -DVX_CFG_L2_ENABLE"

# --- the single-command CUDA compile driver ------------------------------------
export GPGPU_CC="$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")/../../scripts" && pwd)/gpgpu-cc"
