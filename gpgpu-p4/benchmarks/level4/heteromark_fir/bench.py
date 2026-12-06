"""Launch description for the Hetero-Mark FIR kernel.

Upstream: NUCAR-DEV/Hetero-Mark src/fir/cuda/fir_cuda_benchmark.cu.  The
__global__ function fir_cuda is verbatim; only the host class scaffolding was
replaced (see the comment at the top of the vendored .cu).

The upstream host allocates num_tap floats for the history buffer, but the
kernel indexes history[num_tap - (i - tid)], which reaches num_tap when tid is
0.  The buffer is therefore num_tap + 1 floats here; the extra element is 0.
The kernel itself is untouched.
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

NAME = "heteromark_fir"
SOURCE = "heteromark_fir.cu"

NUM_TAP = 8
NUM_DATA = 63
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)


def build():
    n = NUM_DATA + 1                      # threads 0 .. num_data inclusive
    inp = _ints(n, 7)
    coeff = _ints(NUM_TAP, 5)
    history = _ints(NUM_TAP + 1, 3)

    out = []
    for tid in range(n):
        acc = _f32(0.0)
        for i in range(NUM_TAP):
            if tid >= i:
                acc = _f32(acc + _f32(coeff[i] * inp[tid - i]))
            else:
                acc = _f32(acc + _f32(coeff[i] * history[NUM_TAP - (i - tid)]))
        out.append(_f32_bits(acc))

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "input", "data": _pack(inp)},
            {"name": "coeff", "data": _pack(coeff)},
            {"name": "history", "data": _pack(history)},
        ],
        "outputs": [{"name": "output", "nbytes": n * 4}],
        # fir_cuda(input, output, coeff, history, num_tap, num_data)
        "args": ["input", "output", "coeff", "history", NUM_TAP, NUM_DATA],
        "golden": {"output": out},
    }
