"""Launch description for the CUDA Samples matrixMul kernel.

Upstream: NVIDIA/cuda-samples cpp/0_Introduction/matrixMulDrv/matrixMul_kernel.cu.
The vendored .cu is byte-for-byte upstream.  It defines three extern "C"
kernels that instantiate the same __device__ template with block_size 8, 16
and 32; this benchmark launches matrixMul_bs8_64bit, the only one whose
block_size*block_size threads fit the minimal configuration's 128-thread
block limit.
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

NAME = "cudasamples_matrixmul"
SOURCE = "cudasamples_matrixmul.cu"

BLOCK_SIZE = 8
WA = WB = 16
HA = 16
BLOCK = (BLOCK_SIZE, BLOCK_SIZE, 1)
GRID = (WB // BLOCK_SIZE, HA // BLOCK_SIZE, 1)


def build():
    a = _ints(HA * WA, 7)
    b = _ints(WA * WB, 5)

    out = []
    for i in range(HA):
        for j in range(WB):
            acc = _f32(0.0)
            for k in range(WA):
                acc = _f32(acc + _f32(a[i * WA + k] * b[k * WB + j]))
            out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "kernel_idx": 0,
        "inputs": [
            {"name": "A", "data": _pack(a)},
            {"name": "B", "data": _pack(b)},
        ],
        "outputs": [{"name": "C", "nbytes": HA * WB * 4}],
        # matrixMul_bs8_64bit(C, A, B, wA, wB)
        "args": ["C", "A", "B", WA, WB],
        "golden": {"C": out},
    }
