"""Launch description for the integer-arithmetic benchmark."""

import struct

NAME = "int_arith"
SOURCE = "int_arith.cu"

N = 256
GRID = (N // 32, 1, 1)
BLOCK = (32, 1, 1)


def _u32(x):
    return x & 0xFFFFFFFF


def build():
    a = [i * 7 + 1 for i in range(N)]
    b = [1000 - i * 3 for i in range(N)]
    # every intermediate stays far inside 32 bits for these inputs, so the
    # masking below is only there to pin the comparison to 32-bit words
    c = [_u32(_u32(_u32(x * 3 + y) ^ _u32(x >> 2)) + _u32(y % 7))
         for x, y in zip(a, b)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "a", "data": b"".join(struct.pack("<i", v) for v in a)},
            {"name": "b", "data": b"".join(struct.pack("<i", v) for v in b)},
        ],
        "outputs": [{"name": "c", "nbytes": N * 4}],
        "args": ["a", "b", "c", N],
        "golden": {"c": c},
    }
