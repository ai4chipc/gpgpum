#!/usr/bin/env python3
"""Convert a flat binary image into a sparse word file for the testbench.

Usage: bin2sparse.py <input.bin> <output.sparse> [load_address_bytes]

Each output line is "<64-bit byte address in hex> <32-bit little-endian word
in hex>", which is the format the testbench's +SPARSE_IMAGE loader and the
reference model's --sparse-image option both read. Unlike bin2hex.py the
addresses are absolute, so the image may live above the flat 16 MiB window.
"""
import sys


def main():
    if len(sys.argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    src, dst = sys.argv[1], sys.argv[2]
    load = int(sys.argv[3], 0) if len(sys.argv) > 3 else 0x10000
    if load % 4:
        print("load address must be 4-byte aligned", file=sys.stderr)
        return 2
    with open(src, "rb") as f:
        data = f.read()
    pad = (-len(data)) % 4
    data += b"\x00" * pad
    with open(dst, "w", encoding="ascii") as f:
        for i in range(0, len(data), 4):
            word = int.from_bytes(data[i:i + 4], "little")
            f.write("%x %08x\n" % (load + i, word))
    print("wrote %s: %d words at 0x%x" % (dst, len(data) // 4, load))
    return 0


if __name__ == "__main__":
    sys.exit(main())
