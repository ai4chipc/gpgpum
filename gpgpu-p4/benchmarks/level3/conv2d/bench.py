"""Launch description for the direct 2D convolution benchmark."""

import struct

NAME = "conv2d"
SOURCE = "conv2d.cu"

IN = 8
K = 3
OUT = IN - K + 1
GRID = (1, 1, 1)
BLOCK = (64, 1, 1)


def build():
    src = [((i % 9) + 1) for i in range(IN * IN)]
    kw = [((i % 4) + 1) for i in range(K * K)]
    out = []
    for idx in range(OUT * OUT):
        oy, ox = idx // OUT, idx % OUT
        acc = 0
        for ky in range(K):
            for kx in range(K):
                acc += src[(oy + ky) * IN + (ox + kx)] * kw[ky * K + kx]
        out.append(acc & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)},
            {"name": "kw", "data": b"".join(struct.pack("<i", v) for v in kw)},
        ],
        "outputs": [{"name": "out", "nbytes": OUT * OUT * 4}],
        "args": ["in", "kw", "out", IN],
        "golden": {"out": out},
    }
