"""Launch description for the block-level prefix-sum benchmark."""

import struct

NAME = "prefix_sum"
SOURCE = "prefix_sum.cu"

BS = 64
N = 256
NBLOCKS = N // BS
GRID = (NBLOCKS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [(i % 7) + 1 for i in range(N)]
    out = []
    for b in range(NBLOCKS):
        acc = 0
        for t in range(BS):
            acc += src[b * BS + t]
            out.append(acc & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["in", "out", N],
        "golden": {"out": out},
    }
