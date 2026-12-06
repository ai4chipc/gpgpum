"""Launch description for PolyBench/GPU SYRK (syrk_kernel)."""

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

NAME = "polybench_syrk"
SOURCE = "polybench_syrk.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    "-DNI=32", "-DNJ=16",
]

NI = 32
NJ = 16
BX, BY = 16, 8
GRID = ((NI + BX - 1) // BX, (NI + BY - 1) // BY, 1)
BLOCK = (BX, BY, 1)
ALPHA = 2.0
BETA = 3.0


def build():
    a = _ints(NI * NJ, 7)
    c0 = _ints(NI * NI, 3)

    out = []
    for i in range(NI):
        for j in range(NI):
            acc = _f32(c0[i * NI + j] * BETA)
            for k in range(NJ):
                acc = _f32(acc + _f32(_f32(ALPHA * a[i * NJ + k]) * a[j * NJ + k]))
            out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "max_cycles": 8000000,
        "inputs": [{"name": "a", "data": _pack(a)}],
        "outputs": [{"name": "c", "nbytes": NI * NI * 4, "data": _pack(c0)}],
        # syrk_kernel(ni, nj, alpha, beta, a, c)
        "args": [NI, NJ, ALPHA, BETA, "a", "c"],
        "golden": {"c": out},
    }
