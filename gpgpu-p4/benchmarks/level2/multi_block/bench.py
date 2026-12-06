"""Launch description for the multi-CTA benchmark.

The CUDA grid is 8 blocks but only 4 hardware CTAs are dispatched, so the
dispatcher has to run four CTAs and the software group loop covers the whole
grid inside each of them.  Every element is written with a value that depends
only on its own group, so a group that runs more than once is harmless.
"""

import struct

NAME = "multi_block"
SOURCE = "multi_block.cu"

BS = 64
N = 512
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)
HW_GRID = (4, 1, 1)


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
