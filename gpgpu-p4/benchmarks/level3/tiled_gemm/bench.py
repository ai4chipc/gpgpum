"""Launch description for the shared-memory tiled matrix-multiply benchmark."""

import struct

NAME = "tiled_gemm"
SOURCE = "tiled_gemm.cu"

N = 16
TS = 8
GRID = (N // TS, N // TS, 1)
BLOCK = (TS, TS, 1)


def build():
    a = [((i % 7) + 1) for i in range(N * N)]
    b = [((i % 5) + 1) for i in range(N * N)]
    c = []
    for i in range(N):
        for j in range(N):
            acc = 0
            for k in range(N):
                acc += a[i * N + k] * b[k * N + j]
            c.append(acc & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "a", "data": b"".join(struct.pack("<i", v) for v in a)},
            {"name": "b", "data": b"".join(struct.pack("<i", v) for v in b)},
        ],
        "outputs": [{"name": "c", "nbytes": N * N * 4}],
        "args": ["a", "b", "c", N],
        "golden": {"c": c},
    }
