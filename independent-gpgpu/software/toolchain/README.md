# Toolchain (CUDA -> RISC-V GPU kernel)

This directory holds the pinned, reproducible software toolchain used to compile
CUDA kernels into the GPU program (a RISC-V ELF kernel image) that the project's
own RTL executes.

The authoritative write-up — every component, version, commit, licence, download
URL and exact command — is **[docs/toolchain.md](../../docs/toolchain.md)**.
This file is the short version.

## Quick start

```bash
# 1. install the toolchain (needs no sudo, no NVIDIA GPU, no CUDA driver)
bash software/toolchain/build_toolchain.sh

# 2. set up the environment
source software/toolchain/env.sh

# 3. compile a CUDA kernel to a GPU kernel binary + host object
scripts/gpgpu-cc -o /tmp/vecadd benchmarks/level1/vecadd/vecadd.cu
```

Step 3 produces `vecadd.elf` (RISC-V ELF), `vecadd.vxbin` (GPU kernel image),
`vecadd.dump` (`llvm-objdump -D`) and `vecadd-host.o` (x86_64 host object).

## What is in the box

| Component | Version | Source |
|---|---|---|
| `llvm-vortex` (clang + lld) | 20.1.8, vortexgpgpu/llvm `vortex_3.x` @ `a0df07abbec2` | prebuilt bundle `v3.0.4` of `vortexgpgpu/vortex-toolchain-prebuilt` |
| `riscv64-gnu-toolchain` | bare-metal RISC-V GCC (rv64imafd / lp64d) | same bundle |
| `libc64`, `libcrt64` | musl libc 1.2.5 + compiler-rt builtins for riscv64 | same bundle |
| `cuda-12.1` | CUDA 12.1 headers only (cudart 12.1.105, libcurand 10.3.2.106, …) | NVIDIA redistributables |
| CuPBoP_Vortex | `cupbop/CuPBoP_Vortex` @ `d289d365f386` (branch `vortex3.0`) | git (MIT) |

`llvm-vortex` is the compiler that matters: it carries the Vortex ISA
extensions (`+xvortex`, `+zicond`) and doubles as the CUDA front end, so the
whole path is

```
vecadd.cu --clang(CUDA)--> LLVM IR --kernelTranslator--> Vortex kernel IR
           --clang(RISC-V, +xvortex)--> kernel.elf --vxbin.py--> kernel.vxbin
```

## Third-party components

Everything under `third_party/` is third-party and carries its own licence:

* `third_party/vortex` — Vortex 3.0 (Apache-2.0). **Software only** (`sw/`,
  `ci/`, `docs/`, `tests/`); the RTL (`hw/`) and the simulator (`sim/`) are
  deliberately not checked out — this project implements its own GPU.
* `third_party/CuPBoP_Vortex` — CuPBoP for Vortex (MIT).
* `third_party/Volt` — the Vortex umbrella project that pins the above
  (Apache-2.0); used as the reference build recipe.

## Notes for this machine

* `raw.githubusercontent.com` has no DNS entry here; `build_toolchain.sh`
  supplies the GitHub Pages IP with `curl --resolve` (TLS/SNI still validated).
* The host ships `libtinfo.so.6` but not the `-dev` symlink, so
  `$TOOLDIR/local/lib/libtinfo.so` is created and passed to the linker.
* The GitHub REST API is rate-limited to 60 requests/hour per IP, so the bundle
  download does not use it.
