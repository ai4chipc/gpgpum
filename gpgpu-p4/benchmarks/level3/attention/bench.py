"""Launch description for the single-head scaled dot-product attention benchmark."""

import struct

NAME = "attention"
SOURCE = "attention.cu"

S = 8
D = 4
Q10 = 1024
GRID = (1, 1, 1)
BLOCK = (S * S, 1, 1)


def build():
    tok = S * D
    q = [(i % 3) for i in range(tok)]
    k = [(((i * 2) + 1) % 3) for i in range(tok)]
    v = [((i % 13) + 1) for i in range(tok)]

    sc = []
    for i in range(S):
        for j in range(S):
            acc = 0
            for t in range(D):
                acc += q[i * D + t] * k[j * D + t]
            sc.append(acc // 2)

    pr = [0] * (S * S)
    for i in range(S):
        row = sc[i * S:(i + 1) * S]
        m = max(row)
        e = [1 << (m - x) for x in row]
        total = sum(e)
        for t in range(S):
            pr[i * S + t] = (e[t] * Q10) // total

    out = []
    for idx in range(tok):
        oi, ok = idx // D, idx % D
        acc = 0
        for t in range(S):
            acc += pr[oi * S + t] * v[t * D + ok]
        out.append((acc // Q10) & 0xFFFFFFFF)

    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [
            {"name": "q", "data": b"".join(struct.pack("<i", x) for x in q)},
            {"name": "k", "data": b"".join(struct.pack("<i", x) for x in k)},
            {"name": "v", "data": b"".join(struct.pack("<i", x) for x in v)},
        ],
        "outputs": [{"name": "out", "nbytes": tok * 4}],
        "args": ["q", "k", "v", "out"],
        "golden": {"out": out},
    }
