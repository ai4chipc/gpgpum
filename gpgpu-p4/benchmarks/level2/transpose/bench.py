"""Launch description for the shared-memory matrix transpose benchmark."""

import struct

NAME = "transpose"
SOURCE = "transpose.cu"

TS = 8
W = 32
H = 32
GRID = (W // TS, H // TS, 1)
BLOCK = (TS, TS, 1)


def build():
    src = [i * 7 + 3 for i in range(W * H)]
    # out[j * H + i] = in[i * W + j]
    out = [0] * (W * H)
    for j in range(H):
        for i in range(W):
            out[j * H + i] = src[i * W + j]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": W * H * 4}],
        "args": ["in", "out", W, H],
        "golden": {"out": out},
    }
