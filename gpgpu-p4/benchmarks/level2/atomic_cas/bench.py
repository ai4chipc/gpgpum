"""Launch description for the compare-and-swap benchmark.

The kernel retries atomicCAS until it succeeds, so the counter ends up as the
plain sum of the inputs: deterministic regardless of the interleaving.
"""

import struct

NAME = "atomic_cas"
SOURCE = "atomic_cas.cu"

BS = 32
N = 64
GRID = (N // BS, 1, 1)
BLOCK = (BS, 1, 1)


def build():
    src = [i * 5 + 2 for i in range(N)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "in", "data": b"".join(struct.pack("<i", v) for v in src)}],
        "outputs": [{"name": "counter", "nbytes": 4, "data": struct.pack("<i", 0)}],
        "args": ["counter", "in", N],
        "golden": {"counter": [sum(src)]},
    }
