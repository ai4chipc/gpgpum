#!/usr/bin/env python3
"""Check the A-extension encodings and semantics against llvm-mc output.

docs/analysis/amo_encodings.json holds the encodings that the pinned
llvm-vortex llvm-mc produces. This script verifies that

  * the word in the table really carries the funct5/funct3 the table claims,
  * rtl/common/gpu_pkg.sv gives every AMO_* constant that funct5, and
  * the functional reference model applies the operation the RISC-V
    specification prescribes for that encoding.

The last check matters because the reference model is written from the same
assumptions as the RTL: a shared misreading of an encoding makes the
differential tests agree and still be wrong. The AMO_AND/AMO_OR swap that this
script now catches is exactly that case.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools", "refmodel"))
import gpgpu_ref  # noqa: E402

CONST = {
    "add": "AMO_ADD", "swap": "AMO_SWAP", "lr": "AMO_LR", "sc": "AMO_SC",
    "xor": "AMO_XOR", "cas": "AMO_CAS", "or": "AMO_OR", "and": "AMO_AND",
    "min": "AMO_MIN", "max": "AMO_MAX", "minu": "AMO_MINU", "maxu": "AMO_MAXU",
}


def pkg_constants():
    text = open(os.path.join(ROOT, "rtl", "common", "gpu_pkg.sv"), encoding="utf-8").read()
    out = {}
    for m in re.finditer(r"AMO_(\w+)\s*=\s*5'b([01]{5})", text):
        out["AMO_" + m.group(1)] = m.group(2)
    return out


def sxt(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


def expected_new(op, size, old, new, exp):
    bits = 8 * size
    mask = (1 << bits) - 1
    o = old & mask
    n = new & mask
    if op == "add":
        return (o + n) & mask
    if op == "swap":
        return n
    if op == "xor":
        return o ^ n
    if op == "and":
        return o & n
    if op == "or":
        return o | n
    if op == "min":
        return o if sxt(o, bits) < sxt(n, bits) else n
    if op == "max":
        return o if sxt(o, bits) > sxt(n, bits) else n
    if op == "minu":
        return o if o < n else n
    if op == "maxu":
        return o if o > n else n
    if op == "cas":
        return n if o == (exp & mask) else o
    raise ValueError(op)


class StubMem:
    def __init__(self, value):
        self.value = value
        self.stored = None

    def read(self, addr, size, lmem):
        return self.value & ((1 << (8 * size)) - 1)

    def write(self, addr, size, value, lmem):
        # the reference model applies an AMO lane by lane, so the store lands
        # here instead of being returned as an effect
        self.stored = value & ((1 << (8 * size)) - 1)


class StubWarp:
    def __init__(self, regs):
        self.regs = regs
        self.resv = [None] * gpgpu_ref.THREADS_PER_WARP


class StubModel:
    def __init__(self, mem):
        self.mem = mem
        self.cta = {"lmem_base": 0}
        self.write_epoch = 0


def check_one(entry, consts):
    word = int(entry["word"], 16)
    f5 = format((word >> 27) & 0x1F, "05b")
    f3 = format((word >> 12) & 0x7, "03b")
    if f5 != entry["funct5"] or f3 != entry["funct3"]:
        return ["the table word encodes funct5=%s funct3=%s, not %s/%s"
                % (f5, f3, entry["funct5"], entry["funct3"])]

    errs = []
    name = CONST[entry["op"]]
    if consts.get(name) != entry["funct5"]:
        errs.append("%s = %s in gpu_pkg.sv, llvm-mc says %s"
                    % (name, consts.get(name), entry["funct5"]))

    if entry["op"] in ("lr", "sc"):
        return errs          # the reservation semantics have their own tests

    size = entry["size"]
    bits = 8 * size
    mask = (1 << bits) - 1
    old = 0x0123456789ABCDEF & mask if size == 8 else 0x89ABCDEF
    new = 0x0F0F0F0F0F0F0F0F & mask if size == 8 else 0x0F0F0F0F
    exp = old
    regs = [[0] * 32 for _ in range(gpgpu_ref.THREADS_PER_WARP)]
    regs[0][1] = 0x1000     # rs1: address
    regs[0][2] = new        # rs2: the value to store
    regs[0][7] = exp        # rd: amocas expected value
    warp = StubWarp(regs)
    mem = StubMem(old)
    model = StubModel(mem)
    old_ret = gpgpu_ref.Model.amo(model, warp, 0, word,
                                  int(entry["funct3"], 2),
                                  int(entry["funct5"], 2), 7, 1, 2)
    # the reference model returns the sign-extended 64-bit bit pattern
    want_old = sxt(old, bits) & ((1 << 64) - 1)
    want_new = expected_new(entry["op"], size, old, new, exp)
    if old_ret != want_old:
        errs.append("reference model returns old=%#x, want %#x" % (old_ret, want_old))
    if mem.stored is None:
        errs.append("reference model produced no store")
    elif mem.stored != want_new:
        errs.append("reference model stores %#x, want %#x" % (mem.stored, want_new))
    return errs


def main():
    path = os.path.join(ROOT, "docs", "analysis", "amo_encodings.json")
    table = json.load(open(path, encoding="utf-8"))
    consts = pkg_constants()
    fails = 0
    for entry in table["instructions"]:
        errs = check_one(entry, consts)
        if errs:
            fails += 1
            print("FAIL %-24s %s" % (entry["asm"], "; ".join(errs)))
    if fails:
        print("amo encoding check: %d of %d entries failed"
              % (fails, len(table["instructions"])))
        return 1
    print("amo encoding check: %d entries match llvm-mc and the specification"
          % len(table["instructions"]))
    return 0


if __name__ == "__main__":
    sys.exit(main())
