"""Launch description for PolyBench/GPU BiCG, second kernel (bicg_kernel2)."""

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

NAME = "polybench_bicg_k2"
SOURCE = "polybench_bicg_k2.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    "-DNX=64", "-DNY=64",
]

NX = NY = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)


def build():
    a = _ints(NX * NY, 7)
    p = _ints(NY, 3)

    out = []
    for i in range(NX):
        acc = _f32(0.0)
        for j in range(NY):
            acc = _f32(acc + _f32(a[i * NY + j] * p[j]))
        out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "kernel_idx": 1,
        "inputs": [
            {"name": "A", "data": _pack(a)},
            {"name": "p", "data": _pack(p)},
        ],
        "outputs": [{"name": "q", "nbytes": NX * 4}],
        # bicg_kernel2(nx, ny, A, p, q)
        "args": [NX, NY, "A", "p", "q"],
        "golden": {"q": out},
    }
