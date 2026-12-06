"""Launch description for the multi-core benchmark.

hw_grid is 2, so under the standard configuration (NUM_CORES=2) the dispatcher
places one CTA on each core.  vx_spawn_threads reads vx_core_id() and gives each
core a disjoint subset of the 8 CUDA blocks, so the output window is only
complete when both cores ran: an element no core claimed keeps the sentinel.
Run it with:  tests/bench/run_bench.sh level2/multi_core standard
"""

import struct

NAME = "multi_core"
SOURCE = "multi_core.cu"

BS = 64
N = 512
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)
HW_GRID = (2, 1, 1)


def build():
    src = [i * 2 + 1 for i in range(N)]
    out = [src[g] * 3 + (g // BS) for g in range(N)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "hw_grid": HW_GRID,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["in", "out", N],
        "golden": {"out": out},
    }
