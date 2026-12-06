"""Launch description for the SAXPY benchmark (y := a*x + y, in place)."""

import struct

NAME = "saxpy"
SOURCE = "saxpy.cu"

N = 256
A = 2.0
GRID = (N // 32, 1, 1)
BLOCK = (32, 1, 1)


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def build():
    x = [_f32(i * 0.5) for i in range(N)]
    y = [_f32(100.0 - i * 0.25) for i in range(N)]
    # a*x is exact (a is a power of two and x is a multiple of 0.5), and so is
    # the sum, so the golden is the correctly rounded binary32 result with no
    # double rounding anywhere.
    out = [_f32_bits(_f32(_f32(A * xv) + yv)) for xv, yv in zip(x, y)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "x", "data": b"".join(struct.pack("<f", v) for v in x)},
        ],
        # y is read and written by the kernel, so it is an output that starts
        # out holding the input values
        "outputs": [
            {"name": "y", "nbytes": N * 4,
             "data": b"".join(struct.pack("<f", v) for v in y)},
        ],
        "args": [A, "x", "y", N],
        "golden": {"y": out},
    }
