"""Launch description for the CUDA Samples vectorAdd kernel.

Upstream: NVIDIA/cuda-samples cpp/0_Introduction/vectorAddDrv/vectorAdd_kernel.cu.
The vendored .cu is byte-for-byte upstream; it holds only the device kernel
VecAdd_kernel and no host code at all.
"""

import struct


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def _pack(vals):
    return b"".join(struct.pack("<f", v) for v in vals)


def _ints(n, mod):
    """Small integer-valued floats, so every partial sum stays exact."""
    return [_f32(float((i % mod) + 1)) for i in range(n)]

NAME = "cudasamples_vectoradd"
SOURCE = "cudasamples_vectoradd.cu"

N = 256
BLOCK = (64, 1, 1)
GRID = (N // 64, 1, 1)


def build():
    a = _ints(N, 7)
    b = _ints(N, 5)
    out = [_f32_bits(_f32(x + y)) for x, y in zip(a, b)]

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "A", "data": _pack(a)},
            {"name": "B", "data": _pack(b)},
        ],
        "outputs": [{"name": "C", "nbytes": N * 4}],
        # VecAdd_kernel(A, B, C, N)
        "args": ["A", "B", "C", N],
        "golden": {"C": out},
    }
