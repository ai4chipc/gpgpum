"""Launch description for PolyBench/GPU GESUMMV (gesummv_kernel)."""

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

NAME = "polybench_gesummv"
SOURCE = "polybench_gesummv.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    # -DN=64 collides with the parameter name N in cuda.h, so the dataset is
    # selected with -DMINI_DATASET and the vendored .cuh carries N = 64.
    "-DMINI_DATASET",
]

N = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)
ALPHA = 2.0
BETA = 3.0


def build():
    a = _ints(N * N, 7)
    b = _ints(N * N, 5)
    x = _ints(N, 3)
    zero = [_f32(0.0) for _ in range(N)]

    tmp = []
    y = []
    for i in range(N):
        t = _f32(0.0)
        yy = _f32(0.0)
        for j in range(N):
            t = _f32(t + _f32(a[i * N + j] * x[j]))
            yy = _f32(yy + _f32(b[i * N + j] * x[j]))
        tmp.append(_f32_bits(t))
        y.append(_f32_bits(_f32(_f32(ALPHA * t) + _f32(BETA * yy))))

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "A", "data": _pack(a)},
            {"name": "B", "data": _pack(b)},
            {"name": "x", "data": _pack(x)},
        ],
        "outputs": [
            {"name": "tmp", "nbytes": N * 4, "data": _pack(zero)},
            {"name": "y", "nbytes": N * 4, "data": _pack(zero)},
        ],
        # gesummv_kernel(n, alpha, beta, A, B, tmp, x, y)
        "args": [N, ALPHA, BETA, "A", "B", "tmp", "x", "y"],
        "golden": {"tmp": tmp, "y": y},
    }
