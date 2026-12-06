"""Launch description for PolyBench/GPU GEMM (gemm_kernel).

Upstream: PolyBench-ACC CUDA/linear-algebra/kernels/gemm/gemm.cu, which is the
PolyBench/GPU 1.0 code.  The .cu and .cuh are byte-for-byte upstream; the
problem size is selected on the command line through -DNI/-DNJ/-DNK, which the
upstream .cuh explicitly honours ("Do not define anything if the user manually
defines the size").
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

NAME = "polybench_gemm"
SOURCE = "polybench_gemm.cu"

_HERE = os.path.dirname(os.path.abspath(__file__))
CC_FLAGS = [
    "-I", os.path.join(_HERE, "..", "polybench_common"),
    "-DPOLYBENCH_USE_SCALAR_LB",
    "-DNI=32", "-DNJ=32", "-DNK=32",
]

NI = NJ = NK = 32
BX, BY = 16, 8
GRID = ((NJ + BX - 1) // BX, (NI + BY - 1) // BY, 1)
BLOCK = (BX, BY, 1)
ALPHA = 2.0
BETA = 3.0


def build():
    a = _ints(NI * NK, 7)
    b = _ints(NK * NJ, 5)
    c0 = _ints(NI * NJ, 3)

    out = []
    for i in range(NI):
        for j in range(NJ):
            acc = _f32(c0[i * NJ + j] * BETA)
            for k in range(NK):
                acc = _f32(acc + _f32(_f32(ALPHA * a[i * NK + k]) * b[k * NJ + j]))
            out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "max_cycles": 8000000,
        "inputs": [
            {"name": "a", "data": _pack(a)},
            {"name": "b", "data": _pack(b)},
        ],
        "outputs": [{"name": "c", "nbytes": NI * NJ * 4, "data": _pack(c0)}],
        # gemm_kernel(ni, nj, nk, alpha, beta, a, b, c)
        "args": [NI, NJ, NK, ALPHA, BETA, "a", "b", "c"],
        "golden": {"c": out},
    }
