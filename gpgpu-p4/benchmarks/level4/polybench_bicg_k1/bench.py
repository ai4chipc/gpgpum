"""Launch description for PolyBench/GPU BiCG, first kernel (bicg_kernel1).

The upstream translation unit holds two kernels; the generated wrapper
dispatches on kernel_arg->kernel_idx, so this benchmark launches kernel 0 and
the companion directory polybench_bicg_k2 launches kernel 1.  bicg_kernel1
computes s = A^T r, bicg_kernel2 computes q = A p; they share only the input
matrix A, so each can be launched on its own.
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

NAME = "polybench_bicg_k1"
SOURCE = "polybench_bicg_k1.cu"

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
    r = _ints(NX, 3)

    out = []
    for j in range(NY):
        acc = _f32(0.0)
        for i in range(NX):
            acc = _f32(acc + _f32(r[i] * a[i * NY + j]))
        out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "kernel_idx": 0,
        "inputs": [
            {"name": "A", "data": _pack(a)},
            {"name": "r", "data": _pack(r)},
        ],
        "outputs": [{"name": "s", "nbytes": NY * 4}],
        # bicg_kernel1(nx, ny, A, r, s)
        "args": [NX, NY, "A", "r", "s"],
        "golden": {"s": out},
    }
