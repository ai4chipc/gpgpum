"""Launch description for the memory-copy benchmark."""

NAME = "memcopy"
SOURCE = "memcopy.cu"

N = 512
SHIFT = 37
GRID = (N // 32, 1, 1)
BLOCK = (32, 1, 1)


def build():
    src = bytes(((i * 7 + 3) & 0xFF) for i in range(N))
    dst = bytes(src[(i + SHIFT) % N] for i in range(N))
    # the buffer is compared as 32-bit words, so pack the byte result
    words = [int.from_bytes(dst[i:i + 4], "little") for i in range(0, N, 4)]
    return {
        "grid": GRID,
        "block": BLOCK,
        "inputs": [{"name": "src", "data": src}],
        "outputs": [{"name": "dst", "nbytes": N}],
        "args": ["src", "dst", N, SHIFT],
        "golden": {"dst": words},
    }
