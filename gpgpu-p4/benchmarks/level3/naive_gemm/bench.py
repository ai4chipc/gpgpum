"""Launch description for the naive matrix-multiply benchmark."""

import struct

NAME = "naive_gemm"
SOURCE = "naive_gemm.cu"

N = 16
ROWS_PER_BLOCK = 4
GRID = (N // ROWS_PER_BLOCK, 1, 1)
BLOCK = (64, 1, 1)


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
