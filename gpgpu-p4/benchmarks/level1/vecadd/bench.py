"""Launch description for the level-1 vector-add benchmark.

The CUDA source next to this file is the real program the toolchain compiles;
this module only tells tools/host/gpgpu_host.py how to launch it and what the
result must be.  The golden is computed here in IEEE-754 single precision,
independently of both the RTL and the functional reference model.
"""

import struct

NAME = "vecadd"
SOURCE = "vecadd.cu"

N_ELEMENTS = 1024
GRID = (N_ELEMENTS // 32, 1, 1)
BLOCK = (32, 1, 1)


def _f32(x):
    """Round a Python float to the nearest IEEE-754 binary32 value."""
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def _host_vectors(n):
    """Magnitudes stay within 2^-4 .. 2^11 so that the double-precision sum of two
    binary32 values is exact and the golden is the correctly rounded binary32
    sum (no double rounding)."""
    a = [_f32(0.5 + i * 0.1234567) for i in range(n)]
    b = [_f32(1000.0 - i * 0.9876543) for i in range(n)]
    return a, b


def build():
    a, b = _host_vectors(N_ELEMENTS)
    c = []
    for x, y in zip(a, b):
        s = _f32(x + y)      # fadd.s
        s = _f32(s + 0.0)    # the kernel adds +0.0f as well
        c.append(_f32_bits(s))
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "a", "data": b"".join(struct.pack("<f", v) for v in a)},
            {"name": "b", "data": b"".join(struct.pack("<f", v) for v in b)},
        ],
        "outputs": [{"name": "c", "nbytes": N_ELEMENTS * 4}],
        "args": ["a", "b", "c", N_ELEMENTS],
        "golden": {"c": c},
    }
