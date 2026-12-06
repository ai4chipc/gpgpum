"""Launch description for the level-synchronous BFS benchmark."""

import struct

NAME = "bfs"
SOURCE = "bfs.cu"

V = 64
DEG = 4
LEVELS = 8
GRID = (1, 1, 1)
BLOCK = (V, 1, 1)


def build():
    nbr = []
    for e in range(V * DEG):
        u = e // DEG
        k = e % DEG
        nbr.append((u * 5 + k * 13 + 1) % V)
    dist = [-1] * V
    dist[0] = 0
    tmp = [-1] * V
    want = list(dist)
    for lvl in range(1, LEVELS):
        nxt = list(want)
        for u in range(V):
            if want[u] >= 0:
                continue
            for k in range(DEG):
                if want[nbr[u * DEG + k]] == lvl - 1:
                    nxt[u] = lvl
        want = nxt
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "nbr", "data": b"".join(struct.pack("<i", v) for v in nbr)},
            {"name": "dist", "data": b"".join(struct.pack("<i", v) for v in dist)},
            {"name": "tmp", "data": b"".join(struct.pack("<i", v) for v in tmp)},
        ],
        "outputs": [{"name": "out", "nbytes": V * 4}],
        "args": ["nbr", "dist", "tmp", "out"],
        "golden": {"out": [v & 0xFFFFFFFF for v in want]},
    }
