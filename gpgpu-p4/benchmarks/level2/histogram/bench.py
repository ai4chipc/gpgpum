"""Launch description for the atomicAdd histogram benchmark."""

import struct

NAME = "histogram"
SOURCE = "histogram.cu"

NBINS = 8
BS = 64
N = 256
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [(i * 5 + 1) % 37 - 18 for i in range(N)]
    bins = [0] * NBINS
    for v in src:
        bins[abs(v) % NBINS] += 1
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        # the bins start at zero, so a bin the kernel never touches stays zero
        # and would be caught by the golden anyway
        "outputs": [{"name": "bins", "nbytes": NBINS * 4,
                     "data": b"".join(struct.pack("<i", 0) for _ in range(NBINS))}],
        "args": ["in", "bins", N],
        "golden": {"bins": bins},
    }
