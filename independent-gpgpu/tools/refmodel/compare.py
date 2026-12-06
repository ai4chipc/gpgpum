#!/usr/bin/env python3
"""Compare two memory dumps produced by the RTL testbench and the reference model.

Usage: compare.py <rtl.dump> <ref.dump> [name]

Exit status 0 when the dumps are identical, 1 otherwise.
"""
import sys


def load(path):
    words = []
    with open(path, "r", encoding="ascii") as f:
        for line in f:
            line = line.strip()
            if line:
                words.append(int(line, 16))
    return words


def main():
    if len(sys.argv) < 3:
        print(__doc__, file=sys.stderr)
        return 2
    name = sys.argv[3] if len(sys.argv) > 3 else "dump"
    a = load(sys.argv[1])
    b = load(sys.argv[2])
    if len(a) != len(b):
        print("MISMATCH %s: length %d vs %d" % (name, len(a), len(b)))
        return 1
    bad = 0
    for i, (x, y) in enumerate(zip(a, b)):
        if x != y:
            if bad < 20:
                print("MISMATCH %s: word %d (byte offset 0x%x): rtl=%08x ref=%08x"
                      % (name, i, i * 4, x, y))
            bad += 1
    if bad:
        print("MISMATCH %s: %d of %d words differ" % (name, bad, len(a)))
        return 1
    print("MATCH %s: %d words identical" % (name, len(a)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
