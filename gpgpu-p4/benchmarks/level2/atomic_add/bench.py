"""Launch description for the single-counter atomicAdd benchmark."""

import struct

NAME = "atomic_add"
SOURCE = "atomic_add.cu"

BS = 64
N = 256
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [i * 3 + 1 for i in range(N)]
    total = sum(src)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "acc", "nbytes": 4, "data": struct.pack("<i", 0)}],
        "args": ["in", "acc", N],
        "golden": {"acc": [total]},
    }
