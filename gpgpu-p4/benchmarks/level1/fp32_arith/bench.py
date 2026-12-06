"""Launch description for the FP32 arithmetic benchmark."""

import struct

NAME = "fp32_arith"
SOURCE = "fp32_arith.cu"

N = 256
GRID = (N // 32, 1, 1)
BLOCK = (32, 1, 1)


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def build():
    a = [_f32(i * 0.5) for i in range(N)]
    b = [_f32(2.0 + i * 0.25) for i in range(N)]
    c = [_f32(1.0 + i * 0.125) for i in range(N)]
    # every value is a multiple of 1/8 below 2^14, so each step of
    # ((a*b) + c) - a is exact in binary32 and the golden cannot depend on the
    # order the compiler chooses
    out = [_f32_bits(_f32(_f32(_f32(x * y) + z) - x)) for x, y, z in zip(a, b, c)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "a", "data": b"".join(struct.pack("<f", v) for v in a)},
            {"name": "b", "data": b"".join(struct.pack("<f", v) for v in b)},
            {"name": "c", "data": b"".join(struct.pack("<f", v) for v in c)},
        ],
        "outputs": [{"name": "out", "nbytes": N * 4}],
        "args": ["a", "b", "c", "out", N],
        "golden": {"out": out},
    }
