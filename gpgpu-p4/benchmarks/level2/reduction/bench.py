"""Launch description for the parallel-reduction benchmark."""

import struct

NAME = "reduction"
SOURCE = "reduction.cu"

BS = 64
N = 256
NBLOCKS = N // BS
GRID = (NBLOCKS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [i + 1 for i in range(N)]
    out = []
    for b in range(NBLOCKS):
        out.append(sum(src[b * BS:(b + 1) * BS]) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": NBLOCKS * 4}],
        "args": ["in", "out", N],
        "golden": {"out": out},
    }
