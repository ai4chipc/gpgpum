"""Launch description for the row-wise base-2 softmax benchmark."""

import struct

NAME = "softmax"
SOURCE = "softmax.cu"

ROWS = 4
COLS = 64
Q10 = 1024
GRID = (ROWS, 1, 1)
BLOCK = (COLS, 1, 1)


def build():
    src = [(((i % COLS) + (i // COLS) * 3) % 16) for i in range(ROWS * COLS)]
    out = []
    for r in range(ROWS):
        row = src[r * COLS:(r + 1) * COLS]
        m = max(row)
        e = [1 << (m - v) for v in row]
        total = sum(e)
        for v in e:
            out.append(((v * Q10) // total) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": ROWS * COLS * 4}],
        "args": ["in", "out", COLS],
        "golden": {"out": out},
    }
