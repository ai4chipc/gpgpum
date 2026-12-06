"""Launch description for the shared-memory benchmark."""

import struct

NAME = "shared_memory"
SOURCE = "shared_memory.cu"

BS = 64
N = 256
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [i * 3 + 1 for i in range(N)]
    out = []
    for b in range(N // BS):
        for t in range(BS):
            g = b * BS + t
            out.append((src[b * BS + (BS - 1 - t)] + src[g]) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["in", "out", N],
        "golden": {"out": out},
    }
