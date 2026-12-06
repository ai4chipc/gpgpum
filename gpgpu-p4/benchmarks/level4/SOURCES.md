# Level 4 -- public benchmark provenance

Spec section 10 requires the Level 4 benchmarks to be **public** suites, used
legally, with every input size, block size and source modification recorded.
This file is that record.  Nothing here was hand-rewritten into
benchmark-specific hardware: every kernel below is executed by the same
general-purpose RTL as Levels 1-3.

## 1. Suites, upstream revisions and licences

| Suite | Upstream repository | Branch | Pinned commit | Licence | Licence file here |
|---|---|---|---|---|---|
| Rodinia 3.1 (CUDA) | `https://github.com/yuhc/gpu-rodinia` | `master` | `9c10d3ea16ddba2ba057cc3951a9efc4c2cc18a4` | University of Virginia BSD-style (2008-2011) | `rodinia_*/LICENSE` |
| PolyBench/GPU 1.0 | `https://github.com/cavazos-lab/PolyBench-ACC` | `master` | `70ea4ca9047dc4ec9c3ca79b4c91b3b2cc1510e7` | BSD-3-Clause (University of Delaware) + PolyBench (OSU) | `polybench_common/LICENSE` |
| Hetero-Mark | `https://github.com/NUCAR-DEV/Hetero-Mark` | `Develop` | `aa685e02705f4be380cba215c6df10b42262a9cd` | MIT-style (Northeastern University NUCAR) | `heteromark_*/LICENSE` |
| NVIDIA CUDA Samples | `https://github.com/NVIDIA/cuda-samples` | `master` | `0ec046d5e99d7214cc8e9fbac2cc1e66f3019878` | BSD-3-Clause (NVIDIA) + CUDA EULA reference | `cudasamples_*/LICENSE` |

### Note on the PolyBench/GPU 1.0 source

The PolyBench/GPU 1.0 distribution tarball is no longer downloadable:
`cse.ohio-state.edu/~pouchet/software/polybench/download/polybench-gpu-1.0.tar.gz`,
`web.cse.ohio-state.edu/~pouchet.2/...` and
`cs.colostate.edu/~pouchet/software/polybench/download/...` all return HTML error
pages, and `archive.org/wayback/available` rate-limits.  The files used here
come from the `CUDA/` directory of PolyBench-ACC, which the same authors
maintain and whose file headers state verbatim:

```
gemm.cu: This file is part of the PolyBench/GPU 1.0 test suite.
Contact: Scott Grauer-Gray <sgrauerg@gmail.com>
Will Killian <killian@udel.edu>
Louis-Noel Pouchet <pouchet@cse.ohio-state.edu>
```

This substitution is recorded rather than hidden.

## 2. Byte-level verification against the pinned commits

Every vendored source was downloaded again from the pinned commit above and
compared by SHA-256.  20 of the 26 files are **byte-identical** to upstream.
The six that differ are listed with their complete diff.

| Vendored file | Upstream path | Result |
|---|---|---|
| `rodinia_pathfinder/rodinia_pathfinder.cu` | `cuda/pathfinder/pathfinder.cu` | differs (see 2.1) |
| `rodinia_hotspot/rodinia_hotspot.cu` | `cuda/hotspot/hotspot.cu` | identical |
| `rodinia_nn/rodinia_nn.cu` | `cuda/nn/nn_cuda.cu` | identical |
| `polybench_common/polybench.h` | `CUDA/utilities/polybench.h` | identical |
| `polybench_common/polybench.c` | `CUDA/utilities/polybench.c` | identical |
| `polybench_common/polybenchUtilFuncts.h` | `CUDA/utilities/polybenchUtilFuncts.h` | identical |
| `polybench_gemm/polybench_gemm.cu` | `CUDA/linear-algebra/kernels/gemm/gemm.cu` | identical |
| `polybench_gemm/gemm.cuh` | `CUDA/linear-algebra/kernels/gemm/gemm.cuh` | identical |
| `polybench_gesummv/polybench_gesummv.cu` | `CUDA/linear-algebra/kernels/gesummv/gesummv.cu` | identical |
| `polybench_gesummv/gesummv.cuh` | `CUDA/linear-algebra/kernels/gesummv/gesummv.cuh` | differs (see 2.2) |
| `polybench_syrk/polybench_syrk.cu` | `CUDA/linear-algebra/kernels/syrk/syrk.cu` | identical |
| `polybench_syrk/syrk.cuh` | `CUDA/linear-algebra/kernels/syrk/syrk.cuh` | identical |
| `polybench_conv2d/polybench_conv2d.cu` | `CUDA/stencils/convolution-2d/2DConvolution.cu` | identical |
| `polybench_conv2d/2DConvolution.cuh` | `CUDA/stencils/convolution-2d/2DConvolution.cuh` | identical |
| `polybench_bicg_k1/polybench_bicg_k1.cu` | `CUDA/linear-algebra/kernels/bicg/bicg.cu` | identical |
| `polybench_bicg_k1/bicg.cuh` | `CUDA/linear-algebra/kernels/bicg/bicg.cuh` | identical |
| `polybench_bicg_k2/polybench_bicg_k2.cu` | `CUDA/linear-algebra/kernels/bicg/bicg.cu` | identical |
| `polybench_bicg_k2/bicg.cuh` | `CUDA/linear-algebra/kernels/bicg/bicg.cuh` | identical |
| `polybench_mvt_k1/polybench_mvt_k1.cu` | `CUDA/linear-algebra/kernels/mvt/mvt.cu` | identical |
| `polybench_mvt_k1/mvt.cuh` | `CUDA/linear-algebra/kernels/mvt/mvt.cuh` | differs (see 2.2) |
| `polybench_mvt_k2/polybench_mvt_k2.cu` | `CUDA/linear-algebra/kernels/mvt/mvt.cu` | identical |
| `polybench_mvt_k2/mvt.cuh` | `CUDA/linear-algebra/kernels/mvt/mvt.cuh` | differs (see 2.2) |
| `cudasamples_vectoradd/cudasamples_vectoradd.cu` | `cpp/0_Introduction/vectorAddDrv/vectorAdd_kernel.cu` | identical |
| `cudasamples_matrixmul/cudasamples_matrixmul.cu` | `cpp/0_Introduction/matrixMulDrv/matrixMul_kernel.cu` | identical |
| `heteromark_fir/heteromark_fir.cu` | `src/fir/cuda/fir_cuda_benchmark.cu` | differs (see 2.3) |
| `heteromark_hist/heteromark_hist.cu` | `src/hist/cuda/hist_cuda_benchmark.cu` | differs (see 2.3) |

### 2.1 `rodinia_pathfinder.cu`

One line: `#define BLOCK_SIZE 256` -> `#define BLOCK_SIZE 128`.  The minimal
configuration has 4 warps of 32 threads, so a CUDA block holds at most 128
threads.  `BLOCK_SIZE` sizes the two `__shared__` arrays and the block
dimension only; the device kernel `dynproc_kernel()` is byte-for-byte
upstream.  A provenance comment was also prepended.

### 2.2 `gesummv.cuh`, `mvt.cuh` (both copies)

One line each, inside the `MINI_DATASET` branch:

```
- #define N 1024
+ #define N 64
```

The dataset size cannot be selected with a command-line `-DN=64`, because
`cuda.h` declares function parameters named `N` and a `-DN` macro breaks the
CUDA headers.  The `.cuh` files document the size as a macro precisely so
that the dataset can be chosen without touching the `.cu`; the `.cu` files
are unmodified.  `-DMINI_DATASET` on the command line selects this branch.

### 2.3 `heteromark_fir.cu`, `heteromark_hist.cu`

The `__global__` kernels `FIR` and `Histogram` are **verbatim**.  Upstream
also defines the `FIRCudaBenchmark` / `HistCudaBenchmark` host classes, which
need the whole Hetero-Mark header tree.  That host scaffolding never runs on
the RTL -- this project's host driver replaces the Vortex runtime -- so it was
omitted and a trivial `int main() { return 0; }` stands in for it.  The change
is stated in a comment at the top of each file.  `<stdint.h>` was added
because the kernel signatures use `uint32_t`.

## 3. Launch parameters actually used

All benchmarks run on the `minimal` configuration (1 core, 4 warps of 32
threads, 128 threads per block maximum).

| Benchmark | grid | block | dataset | extra compile flags |
|---|---|---|---|---|
| `rodinia_pathfinder` | (1,1,1) | (128,1,1) | `cols`=127, `rows`=2, `iteration`=1, `border`=1 | -- |
| `rodinia_hotspot` | (1,1,1) | (8,8,1) | `grid_rows`=`grid_cols`=6, `pyramid_height`=1 | `-DRD_WG_SIZE_0_0=8`, `-ffp-contract=off` |
| `rodinia_nn` | (1,1,1) | (64,1,1) | `numRecords`=64, `lat`=0, `lng`=0 | `-ffp-contract=off` |
| `polybench_gemm` | (2,4,1) | (16,8,1) | `NI`=`NJ`=`NK`=32 | `-DNI=32 -DNJ=32 -DNK=32` |
| `polybench_gesummv` | (1,1,1) | (64,1,1) | `N`=64 | `-DMINI_DATASET` |
| `polybench_syrk` | (1,4,1) | (16,8,1) | `NI`=32, `NJ`=16 | `-DNI=32 -DNJ=16` |
| `polybench_conv2d` | (2,4,1) | (16,8,1) | `NI`=`NJ`=32 | `-DNI=32 -DNJ=32`, `-ffp-contract=off` |
| `polybench_bicg_k1` | (1,1,1) | (64,1,1) | `NX`=`NY`=64, `kernel_idx`=0 | `-DNX=64 -DNY=64` |
| `polybench_bicg_k2` | (1,1,1) | (64,1,1) | `NX`=`NY`=64, `kernel_idx`=1 | `-DNX=64 -DNY=64` |
| `polybench_mvt_k1` | (1,1,1) | (64,1,1) | `N`=64, `kernel_idx`=0 | `-DMINI_DATASET` |
| `polybench_mvt_k2` | (1,1,1) | (64,1,1) | `N`=64, `kernel_idx`=1 | `-DMINI_DATASET` |
| `cudasamples_vectoradd` | (4,1,1) | (64,1,1) | `N`=256 | -- |
| `cudasamples_matrixmul` | (2,2,1) | (8,8,1) | `HA`=16, `WA`=`WB`=16, kernel `matrixMul_bs8_64bit` (`kernel_idx`=0) | -- |
| `heteromark_fir` | (1,1,1) | (64,1,1) | `num_taps`=8, `num_data`=63 | -- |
| `heteromark_hist` | (1,1,1) | (64,1,1) | `num_colors`=8, `num_pixels`=64 | -- |

Every PolyBench benchmark additionally passes `-DPOLYBENCH_USE_SCALAR_LB` and
`-I benchmarks/level4/polybench_common`.

## 4. Why the input data is integer-valued

All PolyBench, CUDA Samples and Hetero-Mark inputs are small integer-valued
floats, and Rodinia `nn` uses Pythagorean triples.  This is a deliberate
choice, not a simplification of the kernels: it makes every partial sum exact
in binary32, so the **CPU golden does not depend on whether the compiler
contracted a multiply and an add into `fmadd.s`**.  The kernels themselves
still execute their full floating-point control flow on the RTL.

Two benchmarks need contraction switched off explicitly, because their
coefficients are not exact binary32 and the golden would otherwise have to
model the compiler's fusion choices:

* `polybench_conv2d` -- the nine stencil weights 0.2, 0.3, ... are not exact.
* `rodinia_hotspot` -- the expression contains `2.0` literals that C promotes
  to double, and `step_div_Cap * inner` is a fusable pair.

`rodinia_nn` also passes `-ffp-contract=off` so that the golden does not
depend on whether `sqrt` was selected as `fsqrt.s` or as a double-precision
`fsqrt.d` followed by `fcvt.d.s`.

## 5. Known coverage limits of these runs

* `rodinia_pathfinder` leaves column 126 at the host sentinel.  That is a
  property of the upstream halo scheme with `cols`=127 and one pyramid step,
  not a failure; it is encoded in the golden.
* `rodinia_hotspot` uses `grid`=6x6 with `BLOCK_SIZE`=8 so that the single
  block tiles the whole grid and no column is left uncovered.
* The datasets are small enough to fit the minimal configuration's 16 KiB
  shared memory and 128-thread blocks.  They are **not** full-size runs and
  must not be quoted as performance results.
