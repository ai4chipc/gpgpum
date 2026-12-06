"""Launch description for the Hetero-Mark histogram kernel.

Upstream: NUCAR-DEV/Hetero-Mark src/hist/cuda/hist_cuda_benchmark.cu.  The
__global__ function Histogram is verbatim; only the host class scaffolding
was replaced (see the comment at the top of the vendored .cu).

num_pixels is set to exactly gridDim.x * blockDim.x so that no thread takes
the early return before __syncthreads(); a divergent barrier would need a
split/join the upstream kernel does not have.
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

NAME = "heteromark_hist"
SOURCE = "heteromark_hist.cu"

NUM_COLORS = 8
NUM_PIXELS = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)


def build():
    pixels = [(i * 5 + 3) % NUM_COLORS for i in range(NUM_PIXELS)]
    zero = [0] * NUM_COLORS

    counts = [0] * NUM_COLORS
    for p in pixels:
        counts[p] += 1

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "pixels",
             "data": b"".join(struct.pack("<I", v) for v in pixels)},
        ],
        "outputs": [
            {"name": "histogram", "nbytes": NUM_COLORS * 4,
             "data": b"".join(struct.pack("<I", v) for v in zero)},
        ],
        # Histogram(pixels, histogram, num_colors, num_pixels)
        "args": ["pixels", "histogram", NUM_COLORS, NUM_PIXELS],
        "golden": {"histogram": counts},
    }
