"""Launch description for the integer layer-normalisation benchmark."""

import struct

NAME = "layernorm"
SOURCE = "layernorm.cu"

ROWS = 4
COLS = 64
SCALE = 16
GRID = (ROWS, 1, 1)
BLOCK = (COLS, 1, 1)


def cdiv(a, b):
    """C integer division: truncate toward zero."""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def build():
    src = [(((i % COLS) * 3 + (i // COLS) * 5) % 16) for i in range(ROWS * COLS)]
    out = []
    for r in range(ROWS):
        row = src[r * COLS:(r + 1) * COLS]
        mean = cdiv(sum(row), COLS)
        devs = [v - mean for v in row]
        var = cdiv(sum(d * d for d in devs), COLS)
        root = 0
        for _ in range(16):
            if (root + 1) * (root + 1) <= var:
                root += 1
        denom = root if root > 0 else 1
        for d in devs:
            out.append(cdiv(d * SCALE, denom) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "out", "nbytes": ROWS * COLS * 4}],
        "args": ["in", "out", COLS],
        "golden": {"out": out},
    }
