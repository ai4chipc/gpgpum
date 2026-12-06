"""Launch description for the Rodinia pathfinder benchmark.

Upstream kernel: dynproc_kernel() in rodinia_pathfinder.cu (Rodinia 3.1,
cuda/pathfinder/pathfinder.cu).  The host driver launches the kernel once,
so one launch performs one pyramid step (iteration = pyramid_height = 1).

Configuration notes (all recorded in docs/phase7_report.md):
  * BLOCK_SIZE is 128 in the vendored source (upstream 256) because the
    minimal RTL configuration has 4 warps x 32 threads.
  * cols = 127 so that exactly one block tiles the row and the halo clamps
    (validXmin = 1, validXmax = 127) do not discard any column that the
    block is responsible for.
  * With blockCols = 1 the trailing column (index 126) is outside the range
    every thread computes, so it keeps the sentinel the host pre-filled.
    That is upstream behaviour, not a workaround.
"""

import struct

NAME = "rodinia_pathfinder"
SOURCE = "rodinia_pathfinder.cu"

BLOCK_SIZE = 128
COLS = 127
ROWS = 2
PYRAMID_HEIGHT = 1
HALO = 1
BORDER = PYRAMID_HEIGHT * HALO

GRID = (1, 1, 1)
BLOCK = (BLOCK_SIZE, 1, 1)


def _wall():
    """Deterministic stand-in for the upstream rand() % 10 wall matrix.

    Upstream seeds glibc rand() with M_SEED and fills rows*cols values in
    0..9.  The absolute values do not matter for the differential check,
    so a fixed pseudo-random table of the same range is used instead; the
    RTL, the reference model and the CPU golden all see the same bytes.
    """
    n = ROWS * COLS
    out = []
    x = 12345
    for _ in range(n):
        x = (1103515245 * x + 12345) & 0x7FFFFFFF
        out.append((x >> 16) % 10)
    return out


def build():
    data = _wall()
    src = data[:COLS]                    # gpuSrc  = wall row 0
    wall = data[COLS:2 * COLS]            # gpuWall = wall row 1 (data + cols)

    # One pyramid step: result[x] = min(src[x-1], src[x], src[x+1]) + wall[x]
    # with the neighbours clamped to the block's valid range, which for this
    # configuration is exactly the clamped row index range 0 .. COLS-1.
    out = []
    for x in range(COLS - 1):
        left = src[x - 1] if x - 1 >= 0 else src[0]
        right = src[x + 1] if x + 1 <= COLS - 1 else src[COLS - 1]
        out.append(min(left, src[x], right) + wall[x])
    out.append(0xDEADBEEF)                # column 126 is never written

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "wall", "data": b"".join(struct.pack("<i", v) for v in wall)},
            {"name": "src", "data": b"".join(struct.pack("<i", v) for v in src)},
        ],
        "outputs": [{"name": "out", "nbytes": COLS * 4}],
        # dynproc_kernel(iteration, gpuWall, gpuSrc, gpuResults, cols, rows,
        #                startStep, border)
        "args": [PYRAMID_HEIGHT, "wall", "src", "out", COLS, ROWS, 0, BORDER],
        "golden": {"out": out},
    }
