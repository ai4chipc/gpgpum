"""Launch description for the two-iteration Jacobi stencil benchmark."""

import struct

NAME = "stencil"
SOURCE = "stencil.cu"

W = 8
HW = 10
GRID = (1, 1, 1)
BLOCK = (W * W, 1, 1)


def build():
    cells = HW * HW
    src = [((i % 13) + 1) for i in range(cells)]
    a = list(src)
    b = list(src)
    for y in range(W):
        for x in range(W):
            c = (y + 1) * HW + (x + 1)
            b[c] = a[c] * 4 - a[c - HW] - a[c + HW] - a[c - 1] - a[c + 1]
    for y in range(W):
        for x in range(W):
            c = (y + 1) * HW + (x + 1)
            a[c] = b[c] * 4 - b[c - HW] - b[c + HW] - b[c - 1] - b[c + 1]
    out = []
    for idx in range(W * W):
        y, x = idx // W, idx % W
        out.append(a[(y + 1) * HW + (x + 1)] & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "a", "data": b"".join(struct.pack("<i", v) for v in src)},
            {"name": "b", "data": b"".join(struct.pack("<i", v) for v in src)},
        ],
        "outputs": [{"name": "out", "nbytes": W * W * 4}],
        "args": ["a", "b", "out", W, HW],
        "golden": {"out": out},
    }
