# rodinia_pathfinder -- provenance

| item | value |
|---|---|
| suite | Rodinia 3.1 (CUDA) |
| benchmark | pathfinder / dynproc |
| upstream repo | https://github.com/yuhc/gpu-rodinia |
| upstream path | `cuda/pathfinder/pathfinder.cu` |
| upstream branch | `master` |
| license | University of Virginia BSD-style, see `./LICENSE` |
| vendored file | `rodinia_pathfinder.cu` |

## Modifications relative to upstream

1. `#define BLOCK_SIZE 256` -> `#define BLOCK_SIZE 128`.
   The minimal RTL configuration has 4 warps of 32 threads, so a CUDA block
   can hold at most 128 threads.  `BLOCK_SIZE` sizes the two `__shared__`
   arrays and the block dimension only; no kernel statement was touched.
2. A provenance comment was prepended to the file.

The device kernel `dynproc_kernel()` is byte-for-byte upstream.

## Launch parameters used by this project

| parameter | value | note |
|---|---|---|
| grid | (1,1,1) | one block tiles the row |
| block | (128,1,1) | 4 warps |
| `iteration` | 1 | one pyramid step per launch |
| `cols` | 127 | see `bench.py` |
| `rows` | 2 | unused by the kernel |
| `startStep` | 0 | |
| `border` | 1 | `pyramid_height * HALO` |
| input `wall` | 127 x int32 | deterministic table, values 0..9 |
| input `src` | 127 x int32 | wall row 0 |
| output `out` | 127 x int32 | column 126 keeps the host sentinel |

The wall values are a fixed pseudo-random table in 0..9 rather than the
upstream `rand() % 10` stream, because the differential check only needs the
RTL, the reference model and the CPU golden to see the same bytes.
