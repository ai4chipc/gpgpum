#!/usr/bin/env python3
"""Convert a flat binary image into a $readmemh word file.

Usage: bin2hex.py <input.bin> <output.hex> [load_address_bytes]

The output uses '@' directives so that the words land at the right index of
the testbench memory array (which is indexed by 32-bit words).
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
        f.write("@%08x\n" % (load // 4))
        for i in range(0, len(data), 4):
            word = int.from_bytes(data[i:i + 4], "little")
            f.write("%08x\n" % word)
    print("wrote %s: %d words at 0x%x" % (dst, len(data) // 4, load))
    return 0


if __name__ == "__main__":
    sys.exit(main())
