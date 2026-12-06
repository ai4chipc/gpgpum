# Third-party components

Everything this project builds on top of its own design lives under
`third_party/` and keeps its own licence file. **Nothing in this list may be
copied into `rtl/` or `software/` as project source**; in particular the
Vortex RTL (`hw/`) and simulator (`sim/`) are deliberately **not** checked
out, because this project implements its own GPU.

| Path | Upstream | Version / commit | Licence | Licence file |
|---|---|---|---|---|
| `third_party/vortex/` | `github.com/vortexgpgpu/vortex` | `main` @ `26e042b` (`VORTEX_VERSION=3.0`, `TOOLCHAIN_REV=v3.0.4`) | Apache-2.0 | `third_party/vortex/LICENSE` |
| `third_party/CuPBoP_Vortex/` | `github.com/cupbop/CuPBoP_Vortex` | branch `vortex3.0` @ `d289d365f3863dcf87ed196514ab75911a24c7c6` | MIT | `third_party/CuPBoP_Vortex/LICENSE` |
| `third_party/Volt/` | `github.com/vortexgpgpu/Volt` | v1.1 @ `e0f6607f18a6628af57fe97791a8367eacada781` | Apache-2.0 | `third_party/Volt/LICENSE` |

## Notes

* `third_party/vortex` is a **sparse, blobless** checkout limited to
  `docs/`, `sw/`, `ci/`, `tests/` plus the root configuration files
  (`VX_config.toml`, `VX_types.toml`, `config.mk.in`, `configure`).
  The hardware sources (`hw/`) and the cycle-accurate simulator (`sim/`) are
  **excluded on purpose**.
  Two headers that Vortex's own build generates are produced here from the
  same inputs instead: `sw/VX_types.h` (the ISA/ABI contract) and
  `build64/hw/VX_config.h` (the hardware configuration), both via
  `ci/gen_config.py`. See `docs/toolchain.md` §5.
* `third_party/CuPBoP_Vortex` provides the CUDA front end's Vortex back end:
  `compilation/KernelTranslation` (device IR -> Vortex kernel IR + generated
  wrapper), `compilation/HostTranslation` (host IR) and the CUDA-compatible
  host runtime (`runtime/`). Its `examples/vecadd/vectorAdd.cu` is the
  benchmark copied to `benchmarks/level1/vecadd/vecadd.cu` (MIT, unchanged).
* `third_party/Volt` is the umbrella project that pins the CuPBoP and
  Vortex commits and documents the Vortex 3.0 build recipe used here. It is a
  reference, not a build input.

## Toolchain components installed outside the repository

Installed under `$TOOLDIR` (default `$HOME/tools`) by
`software/toolchain/build_toolchain.sh`; see `docs/toolchain.md` §1 for the
exact versions, download URLs and licences:

| Component | Licence |
|---|---|
| `llvm-vortex` (clang/llvm 20.1.8, `vortexgpgpu/llvm` `vortex_3.x`) | Apache-2.0 WITH LLVM-exception |
| `riscv64-gnu-toolchain` (GCC 12.2.0 cross compiler) | GPL-3.0-with-GCC-exception |
| `libc64` (musl 1.2.5) | MIT |
| `libcrt64` (compiler-rt builtins) | Apache-2.0 WITH LLVM-exception |
| `cuda-12.1` (CUDA Toolkit headers) | CUDA Toolkit EULA (NVIDIA) |
