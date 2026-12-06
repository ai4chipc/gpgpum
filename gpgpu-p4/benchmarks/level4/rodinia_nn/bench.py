"""Launch description for the Rodinia nearest-neighbour benchmark.

Upstream: Rodinia 3.1 cuda/nn/nn_cuda.cu, vendored byte-for-byte.  The kernel
euclid() takes a LatLong array, so this exercises struct pointer arithmetic as
well as the square root.

The latitude/longitude pairs are Pythagorean triples, so lat*lat + lng*lng is
a perfect square and the square root is exact in binary32.  That keeps the CPU
golden independent of whether the C++ sqrt() overload selected fsqrt.s or
whether the argument was promoted to double and sqrt computed with fsqrt.d.
"""

import struct

NAME = "rodinia_nn"
SOURCE = "rodinia_nn.cu"

CC_FLAGS = ["--extra", "-ffp-contract=off"]

NUM_RECORDS = 64
BLOCK = (64, 1, 1)
GRID = (1, 1, 1)
LAT = 0.0
LNG = 0.0

TRIPLES = [(3.0, 4.0), (5.0, 12.0), (8.0, 15.0), (7.0, 24.0),
           (20.0, 21.0), (9.0, 40.0), (12.0, 35.0), (11.0, 60.0)]


def _f32(x):
    return struct.unpack("<f", struct.pack("<f", x))[0]


def _f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def build():
    locs = []
    for i in range(NUM_RECORDS):
        lat, lng = TRIPLES[i % len(TRIPLES)]
        locs.append((_f32(lat), _f32(lng)))

    blob = b"".join(struct.pack("<ff", a, b) for a, b in locs)

    out = []
    for a, b in locs:
        da = _f32(_f32(LAT) - a)
        db = _f32(_f32(LNG) - b)
        s = _f32(_f32(da * da) + _f32(db * db))
        # exact square root, so f32(sqrt(s)) is the same for fsqrt.s and for
        # fsqrt.d followed by fcvt.d.s
        out.append(_f32_bits(_f32(s ** 0.5)))

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "locations", "data": blob}],
        "outputs": [{"name": "distances", "nbytes": NUM_RECORDS * 4}],
        # euclid(d_locations, d_distances, numRecords, lat, lng)
        "args": ["locations", "distances", NUM_RECORDS, _f32(LAT), _f32(LNG)],
        "golden": {"distances": out},
    }
