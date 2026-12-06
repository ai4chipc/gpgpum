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

## Level 4 benchmark sources (redistributed under `benchmarks/level4/`)

Public benchmark suites, vendored so that the RTL can be driven by unmodified
upstream kernels.  `benchmarks/level4/SOURCES.md` is the full provenance record:
it lists every vendored file, its upstream path, the pinned commit and the
complete diff of the six files that are not byte-identical to upstream.

| Path | Upstream | Branch @ commit | Licence | Licence file |
|---|---|---|---|---|
| `benchmarks/level4/rodinia_*/` | `github.com/yuhc/gpu-rodinia` (Rodinia 3.1, CUDA) | `master` @ `9c10d3ea16ddba2ba057cc3951a9efc4c2cc18a4` | University of Virginia BSD-style | `licenses/level4/rodinia-LICENSE` |
| `benchmarks/level4/polybench_*/`, `benchmarks/level4/polybench_common/` | `github.com/cavazos-lab/PolyBench-ACC` (`CUDA/`, PolyBench/GPU 1.0) | `master` @ `70ea4ca9047dc4ec9c3ca79b4c91b3b2cc1510e7` | BSD-3-Clause (Univ. of Delaware) + PolyBench (OSU) | `licenses/level4/polybench-acc-LICENSE` |
| `benchmarks/level4/heteromark_*/` | `github.com/NUCAR-DEV/Hetero-Mark` | `Develop` @ `aa685e02705f4be380cba215c6df10b42262a9cd` | MIT-style (Northeastern Univ. NUCAR) | `licenses/level4/heteromark-LICENSE` |
| `benchmarks/level4/cudasamples_*/` | `github.com/NVIDIA/cuda-samples` | `master` @ `0ec046d5e99d7214cc8e9fbac2cc1e66f3019878` | BSD-3-Clause (NVIDIA), refers to the CUDA EULA | `licenses/level4/cuda-samples-LICENSE` |

The CUDA Samples licence file states that the samples are BSD-3-Clause and
points at `https://docs.nvidia.com/cuda/eula/index.html` for additional terms.
This project redistributes only the two `*_kernel.cu` device-kernel files and
that licence file; it does **not** redistribute the CUDA Toolkit, the CUDA
runtime or any NVIDIA binary.  The terms still have to be confirmed by the
compliance workstream before release (see `THIRD_PARTY_NOTICES.md` section 6).

The PolyBench/GPU 1.0 distribution tarball is no longer downloadable from any
of the Ohio State / Colorado State URLs, so the `CUDA/` directory of
PolyBench-ACC is used instead.  Its file headers state that the files are part
of the PolyBench/GPU 1.0 test suite.  This substitution is recorded in
`benchmarks/level4/SOURCES.md` section 1.
