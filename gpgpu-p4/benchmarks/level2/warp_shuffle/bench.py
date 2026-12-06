"""Launch description for the warp-shuffle benchmark."""

import struct

NAME = "warp_shuffle"
SOURCE = "warp_shuffle.cu"

BS = 64
N = 256
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [(i * 3 + 1) for i in range(N)]
    out = []
    for b in range(N // BS):
        for t in range(BS):
            out.append((src[b * BS + (t ^ 16)] + src[b * BS + (t ^ 8)]) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["in", "out", N],
        "golden": {"out": out},
    }
