"""Launch description for PolyBench/GPU MVT, second kernel (mvt_kernel2)."""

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

NAME = "polybench_mvt_k2"
SOURCE = "polybench_mvt_k2.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    # see polybench_mvt_k1/bench.py for why -DMINI_DATASET is used instead
    "-DMINI_DATASET",
]

N = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)


def build():
    a = _ints(N * N, 7)
    y2 = _ints(N, 3)
    x2_0 = _ints(N, 5)

    out = []
    for i in range(N):
        acc = x2_0[i]
        for j in range(N):
            acc = _f32(acc + _f32(a[j * N + i] * y2[j]))
        out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "kernel_idx": 1,
        "inputs": [
            {"name": "a", "data": _pack(a)},
            {"name": "y_2", "data": _pack(y2)},
        ],
        "outputs": [{"name": "x2", "nbytes": N * 4, "data": _pack(x2_0)}],
        # mvt_kernel2(n, a, x2, y_2)
        "args": [N, "a", "x2", "y_2"],
        "golden": {"x2": out},
    }
