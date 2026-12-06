"""Launch description for PolyBench/GPU MVT, first kernel (mvt_kernel1).

mvt_kernel1 accumulates x1 += A * y_1 without clearing x1 first, so the host
supplies the initial contents of x1 as an output buffer with data.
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

NAME = "polybench_mvt_k1"
SOURCE = "polybench_mvt_k1.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    # -DN=64 cannot be used: cuda.h declares parameters named N, so a
    # command-line -DN breaks the CUDA headers.  The dataset is selected with
    # -DMINI_DATASET instead and the vendored .cuh carries N = 64.
    "-DMINI_DATASET",
]

N = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)


def build():
    a = _ints(N * N, 7)
    y1 = _ints(N, 3)
    x1_0 = _ints(N, 5)

    out = []
    for i in range(N):
        acc = x1_0[i]
        for j in range(N):
            acc = _f32(acc + _f32(a[i * N + j] * y1[j]))
        out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "kernel_idx": 0,
        "inputs": [
            {"name": "a", "data": _pack(a)},
            {"name": "y_1", "data": _pack(y1)},
        ],
        "outputs": [{"name": "x1", "nbytes": N * 4, "data": _pack(x1_0)}],
        # mvt_kernel1(n, a, x1, y_1)
        "args": [N, "a", "x1", "y_1"],
        "golden": {"x1": out},
    }
