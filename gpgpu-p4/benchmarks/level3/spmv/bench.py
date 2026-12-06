"""Launch description for the CSR sparse matrix-vector product benchmark."""

import struct

NAME = "spmv"
SOURCE = "spmv.cu"

ROWS = 64
DEG = 4
GRID = (1, 1, 1)
BLOCK = (ROWS, 1, 1)


def build():
    row_ptr = [r * DEG for r in range(ROWS + 1)]
    col_idx = []
    val = []
    for e in range(ROWS * DEG):
        r = e // DEG
        k = e % DEG
        col_idx.append((r * 5 + k * 13 + 1) % ROWS)
        val.append((e % 7) + 1)
    x = [((i % 11) + 1) for i in range(ROWS)]
    y = []
    for r in range(ROWS):
        acc = 0
        for e in range(row_ptr[r], row_ptr[r + 1]):
            acc += val[e] * x[col_idx[e]]
        y.append(acc & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "rowPtr", "data": b"".join(struct.pack("<i", v) for v in row_ptr)},
            {"name": "colIdx", "data": b"".join(struct.pack("<i", v) for v in col_idx)},
            {"name": "val", "data": b"".join(struct.pack("<i", v) for v in val)},
            {"name": "x", "data": b"".join(struct.pack("<i", v) for v in x)},
        ],
        "outputs": [{"name": "y", "nbytes": ROWS * 4}],
        "args": ["rowPtr", "colIdx", "val", "x", "y"],
        "golden": {"y": y},
    }
