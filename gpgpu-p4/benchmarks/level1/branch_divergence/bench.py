"""Launch description for the branch-divergence benchmark."""

import struct

NAME = "branch_divergence"
SOURCE = "branch_divergence.cu"

N = 256
GRID = (N // 32, 1, 1)
BLOCK = (32, 1, 1)


def _u32(x):
    return x & 0xFFFFFFFF


def build():
    a = [i * 5 + (i % 3) for i in range(N)]
    out = []
    for v in a:
        if v & 1:
            out.append(_u32(v * 3 + 1))
        elif v & 2:
            out.append(_u32(v // 2))
        else:
            out.append(_u32(-v))
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "a", "data": b"".join(struct.pack("<i", v) for v in a)}],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["a", "out", N],
        "golden": {"out": out},
    }
