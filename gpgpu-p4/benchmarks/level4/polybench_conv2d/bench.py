"""Launch description for PolyBench/GPU 2D convolution (convolution2D_kernel).

The nine kernel coefficients are decimal literals that are not exactly
representable in binary32, so the products really do round.  Contraction is
therefore switched off for this benchmark (-ffp-contract=off) and the CPU
golden rounds once per multiply and once per add, exactly as the hardware
fadd.s/fmul.s pair does.
"""

import os
import struct


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def _pack(vals):
    return b"".join(struct.pack("<f", v) for v in vals)


def _ints(n, mod):
    """Small integer-valued floats.

    Every product and partial sum the kernel forms then stays below 2^24 and is
    exact in binary32, so the CPU golden cannot depend on whether the compiler
    fused a multiply and an add into fmadd.s.
    """
    return [_f32(float((i % mod) + 1)) for i in range(n)]

NAME = "polybench_conv2d"
SOURCE = "polybench_conv2d.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    "-DNI=32", "-DNJ=32",
    "--extra", "-ffp-contract=off",
]

NI = NJ = 32
BX, BY = 16, 8
GRID = ((NJ + BX - 1) // BX, (NI + BY - 1) // BY, 1)
BLOCK = (BX, BY, 1)

C11, C21, C31 = _f32(0.2), _f32(0.5), _f32(-0.8)
C12, C22, C32 = _f32(-0.3), _f32(0.6), _f32(-0.9)
C13, C23, C33 = _f32(0.4), _f32(0.7), _f32(0.10)
SENTINEL = 0xDEADBEEF


def build():
    a = _ints(NI * NJ, 7)

    out = []
    for i in range(NI):
        for j in range(NJ):
            if not (0 < i < NI - 1 and 0 < j < NJ - 1):
                out.append(SENTINEL)
                continue
            t = _f32(C11 * a[(i - 1) * NJ + (j - 1)])
            t = _f32(t + _f32(C21 * a[(i - 1) * NJ + j]))
            t = _f32(t + _f32(C31 * a[(i - 1) * NJ + (j + 1)]))
            t = _f32(t + _f32(C12 * a[i * NJ + (j - 1)]))
            t = _f32(t + _f32(C22 * a[i * NJ + j]))
            t = _f32(t + _f32(C32 * a[i * NJ + (j + 1)]))
            t = _f32(t + _f32(C13 * a[(i + 1) * NJ + (j - 1)]))
            t = _f32(t + _f32(C23 * a[(i + 1) * NJ + j]))
            t = _f32(t + _f32(C33 * a[(i + 1) * NJ + (j + 1)]))
            out.append(_f32_bits(t))

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "A", "data": _pack(a)}],
        "outputs": [{"name": "B", "nbytes": NI * NJ * 4}],
        # convolution2D_kernel(ni, nj, A, B)
        "args": [NI, NJ, "A", "B"],
        "golden": {"B": out},
    }
