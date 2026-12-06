"""Launch description for the 2D thread-indexing benchmark."""

import struct

NAME = "thread_indexing"
SOURCE = "thread_indexing.cu"

WIDTH = 32
HEIGHT = 32
BLOCK = (8, 8, 1)
GRID = (WIDTH // BLOCK[0], HEIGHT // BLOCK[1], 1)


def build():
    n = WIDTH * HEIGHT
    coord = []
    blk = []
    for y in range(HEIGHT):
        for x in range(WIDTH):
            coord.append(((x << 16) | y) & 0xFFFFFFFF)
            bx = x // BLOCK[0]
            by = y // BLOCK[1]
            blk.append(((bx << 16) | by) & 0xFFFFFFFF)
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [],
        "outputs": [
            {"name": "coord", "nbytes": n * 4},
            {"name": "blockcoord", "nbytes": n * 4},
        ],
        "args": ["coord", "blockcoord", WIDTH, HEIGHT],
        "golden": {"coord": coord, "blockcoord": blk},
    }
