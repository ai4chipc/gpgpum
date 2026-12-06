#!/usr/bin/env python3
"""Regenerate the Vortex VX instruction encoding tables from the LLVM assembler.

Usage:  python3 scripts/gen_vx_encodings.py [--check]
Outputs: docs/analysis/vx_encodings.md
         docs/analysis/vx_encodings.json

Every 32-bit encoding in the outputs is the output of the Vortex LLVM
assembler (llvm-mc) that also produces the machine code our compiler emits.
Nothing is hand written: when llvm-mc rejects an instruction the entry is
emitted with "encoding": null and "status": "not_in_toolchain" together with
the assembler error, so the tables never claim an encoding that was not
actually observed.

Environment:
  VX_LLVM_MC      path to llvm-mc                (default: llvm-mc on PATH)
  VX_LLVM_FLAGS   assembler flags                (default: -triple=riscv64 -mattr=+xvortex)

The VX instruction set of this toolchain is the 11 mnemonics defined by
RISCVInstrInfoVX.td: VX_TMC, VX_WSPAWN, VX_SPLIT, VX_SPLIT_N, VX_JOIN, VX_BAR,
VX_PRED, VX_PRED_N, VX_RAST, VX_TEX, VX_ROP.
"""
import argparse
import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MD_REL = "docs/analysis/vx_encodings.md"
JSON_REL = "docs/analysis/vx_encodings.json"
CSR_SV = os.path.join(ROOT, "rtl", "execution", "gpu_csr.sv")

DEFAULT_MC = os.environ.get("VX_LLVM_MC", "llvm-mc")
DEFAULT_FLAGS = os.environ.get(
    "VX_LLVM_FLAGS", "-triple=riscv64 -mattr=+xvortex").split()

VX = [
    ("vx_tmc", "vx_tmc x5", "R", "rs1",
     0x0002800B, "rs1 = register holding the 32-bit thread mask"),
    ("vx_wspawn", "vx_wspawn x5, x6", "R", "rs1, rs2",
     0x0062900B, "rs1 = number of warps, rs2 = function pointer"),
    ("vx_split", "vx_split x7, x5", "R", "rd, rs1",
     0x0002A38B, "rd = split token, rs1 = predicate, rs2 fixed to 0"),
    ("vx_split_n", "vx_split_n x7, x5", "R", "rd, rs1",
     0x0012A38B, "as vx_split but rs2 fixed to 1"),
    ("vx_join", "vx_join x5", "R", "rs1",
     0x0002B00B, "rs1 = split token returned by vx_split"),
    ("vx_bar", "vx_bar x5, x6", "R", "rs1, rs2",
     0x0062C00B, "rs1 = barrier id, rs2 = number of warps"),
    ("vx_pred", "vx_pred x5, x6", "R", "rs1, rs2",
     0x0062D00B, "rs1 = condition, rs2 = thread mask, rd fixed to 0"),
    ("vx_pred_n", "vx_pred_n x5, x6", "R", "rs1, rs2",
     0x0062D08B, "as vx_pred but rd fixed to 1"),
    ("vx_rast", "vx_rast", "R", "",
     0x0200000B, "graphics only, no operands, rd = x0"),
    ("vx_tex", "vx_tex x7, x5, x6, x8", "R4", "rd, rs1, rs2, rs3",
     0x406283AB, "graphics only"),
    ("vx_rop", "vx_rop x5, x6, x8", "R4", "rs1, rs2, rs3",
     0x4062902B, "graphics only, rd fixed to x0"),
]

ALIAS = [
    ("vx_tmc_zero", "vx_tmc", "vx_tmc x0", "R", 0x0000000B,
     "alias of vx_tmc with rs1 = x0"),
    ("vx_barrier", "vx_bar", "vx_bar x5, x6", "R", 0x0062C00B,
     "our spec calls the barrier vx_barrier, the toolchain calls it vx_bar"),
]

MISSING = [
    ("vx_barrier_arrive", "vx_barrier_arrive x5, x6", "async barrier arrive"),
    ("vx_barrier_wait", "vx_barrier_wait x5, x6", "async barrier wait"),
    ("vx_barrier_expect_tx", "vx_barrier_expect_tx x5, x6",
     "async barrier expect-tx"),
    ("vx_wsync", "vx_wsync", "warp pipeline drain"),
    ("vx_vote_all", "vx_vote_all x5", "vote all"),
    ("vx_vote_any", "vx_vote_any x5", "vote any"),
    ("vx_vote_uni", "vx_vote_uni x5", "vote uniform"),
    ("vx_vote_ballot", "vx_vote_ballot x5", "vote ballot"),
    ("vx_shfl_up", "vx_shfl_up x5, x6", "shuffle up"),
    ("vx_shfl_down", "vx_shfl_down x5, x6", "shuffle down"),
    ("vx_shfl_bfly", "vx_shfl_bfly x5, x6", "shuffle butterfly"),
    ("vx_shfl_idx", "vx_shfl_idx x5, x6", "shuffle indexed"),
    ("vx_packlb_f", "vx_packlb_f x5, x6", "pack 4 bytes"),
    ("vx_packlh_f", "vx_packlh_f x5, x6", "pack 2 halfwords"),
    ("vx_wgather", "vx_wgather x5, x6, x8", "4x4 transpose gather"),
]

CSR = [
    (0xCC0, "tid", "thread id in warp"),
    (0xCC1, "wid", "warp id"),
    (0xCC2, "cid", "core id"),
    (0xCC3, "gid", "group id"),
    (0xCC4, "tmask", "active thread mask"),
    (0xCD0, None, "cta id"),
    (0xCD1, None, "cta rank"),
    (0xCD2, None, "cta size"),
    (0xCD3, None, "cta thread id x"),
    (0xCD4, None, "cta thread id y"),
    (0xCD5, None, "cta thread id z"),
    (0xCD6, None, "cta block id x"),
    (0xCD7, None, "cta block id y"),
    (0xCD8, None, "cta block id z"),
    (0xCD9, None, "cta block dim x"),
    (0xCDA, None, "cta block dim y"),
    (0xCDB, None, "cta block dim z"),
    (0xCDC, None, "cta grid dim x"),
    (0xCDD, None, "cta grid dim y"),
    (0xCDE, None, "cta grid dim z"),
    (0xCDF, None, "cta local memory base"),
    (0xCE0, None, "cta cluster size"),
    (0xCE1, None, "cta entry pc"),
    (0xFC0, "nt", "number of threads"),
    (0xFC1, "nw", "number of warps"),
    (0xFC2, "nc", "number of cores"),
    (0xFC3, "ng", "number of groups"),
    (0xFC4, None, "number of barriers"),
]

def code(s):
    return chr(96) + str(s) + chr(96)


def asm_encode(mc, flags, tmp, asm):
    """Return (word, None) when the assembler produced an encoding."""
    src = os.path.join(tmp, "one.s")
    with open(src, "w", encoding="utf-8") as f:
        f.write(asm + "\n")
    proc = subprocess.run([mc] + flags + ["--show-encoding", src],
                          capture_output=True, text=True)
    m = re.search(r"# encoding: \[([^\]]*)\]", proc.stdout)
    if m:
        octets = [int(x, 16) for x in m.group(1).replace(" ", "").split(",")]
        if len(octets) != 4:
            raise RuntimeError("unexpected encoding %r" % proc.stdout)
        return (octets[0] | (octets[1] << 8) | (octets[2] << 16)
                | (octets[3] << 24)), None
    err = ""
    for line in (proc.stdout + proc.stderr).splitlines():
        if "error:" in line:
            err = line.strip()
            break
    err = err.replace(src, "<asm>")
    return None, (err or "llvm-mc produced no encoding")


def decode_fields(word, fmt):
    fields = {
        "opcode": "0x%02X" % (word & 0x7F),
        "funct3": (word >> 12) & 0x7,
        "rd": (word >> 7) & 0x1F,
        "rs1": (word >> 15) & 0x1F,
        "rs2": (word >> 20) & 0x1F,
    }
    if fmt == "R4":
        fields["funct2"] = (word >> 25) & 0x3
        fields["rs3"] = (word >> 27) & 0x1F
    else:
        fields["funct7"] = "0x%02X" % ((word >> 25) & 0x7F)
    return fields


def our_csr_names():
    """Map CSR address -> the constant name used by our own RTL."""
    names = {}
    if not os.path.exists(CSR_SV):
        return names
    rx = re.compile(r"localparam logic \[11:0\] (CSR_[A-Za-z0-9_]+)"
                    r"\s*=\s*12'h([0-9A-Fa-f]+);")
    with open(CSR_SV, encoding="utf-8") as f:
        for line in f:
            m = rx.search(line)
            if m:
                names[int(m.group(2), 16)] = m.group(1)
    return names

def row(cells):
    return "| " + " | ".join(cells) + " |"


def build(mc, flags, tmp):
    raw = subprocess.run([mc, "--version"], capture_output=True,
                         text=True).stdout
    version = "unknown"
    for line in raw.splitlines():
        if "LLVM version" in line:
            version = line.strip()
            break
    compiler = ""
    clang = os.path.join(os.path.dirname(os.path.abspath(mc)), "clang")
    if not os.path.exists(clang):
        found = subprocess.run(["which", "clang"], capture_output=True,
                               text=True).stdout.strip()
        clang = found if found else None
    if clang:
        lines = subprocess.run([clang, "--version"], capture_output=True,
                               text=True).stdout.splitlines()
        if lines:
            compiler = lines[0].strip()
    toolchain = compiler or version
    ours = our_csr_names()
    entries = []
    md = []
    mismatches = []

    md.append("# Vortex VX instruction encodings")
    md.append("")
    md.append("Generated by " + code("scripts/gen_vx_encodings.py") + ".  Every")
    md.append("encoding below is the output of")
    md.append("")
    md.append("    llvm-mc -triple=riscv64 -mattr=+xvortex --show-encoding")
    md.append("")
    md.append("on the toolchain that also produces the machine code our compiler")
    md.append("emits, so no value here is hand written.  Re-run the script to")
    md.append("regenerate this file.")
    md.append("")
    md.append("* assembler: " + code(version))
    if compiler:
        md.append("* compiler: " + code(compiler))
    md.append("* VX opcode space: CUSTOM0 = " + code("0x0B") + ", CUSTOM1 = "
              + code("0x2B"))
    md.append("")
    md.append("## 1. Instruction encodings")
    md.append("")
    md.append(row(["mnemonic", "assembly", "format", "encoding", "opcode",
                   "funct7", "funct2", "funct3", "rd", "rs1", "rs2", "rs3",
                   "note"]))
    md.append(row(["---"] * 13))
    for name, asm, fmt, ops, golden, note in VX:
        word, err = asm_encode(mc, flags, tmp, asm)
        if word is None:
            mismatches.append("%s: assembler failed (%s)" % (name, err))
            continue
        if word != golden:
            mismatches.append("%s: expected 0x%08X, assembler produced 0x%08X"
                              % (name, golden, word))
        f = decode_fields(word, fmt)
        entries.append({
            "mnemonic": name,
            "operands": ops,
            "assembly": asm,
            "encoding": "0x%08X" % word,
            "format": fmt,
            "status": "toolchain",
            "fields": f,
            "note": note,
            "toolchain": toolchain,
        })
        md.append(row([code(name), code(asm), fmt, code("0x%08X" % word),
                       code(f["opcode"]), code(f.get("funct7", "-")),
                       code(f.get("funct2", "-")), str(f["funct3"]),
                       str(f["rd"]), str(f["rs1"]), str(f["rs2"]),
                       str(f.get("rs3", "-")), note]))

    md.append("")
    md.append("## 2. Our spec names that the toolchain spells differently")
    md.append("")
    md.append(row(["our spec name", "toolchain mnemonic", "assembly",
                   "encoding", "note"]))
    md.append(row(["---"] * 5))
    for name, real, asm, fmt, golden, note in ALIAS:
        word, err = asm_encode(mc, flags, tmp, asm)
        if word is None:
            mismatches.append("%s: assembler failed (%s)" % (name, err))
            continue
        if word != golden:
            mismatches.append("%s: expected 0x%08X, assembler produced 0x%08X"
                              % (name, golden, word))
        f = decode_fields(word, fmt)
        entries.append({
            "mnemonic": name,
            "real_mnemonic": real,
            "operands": "",
            "assembly": asm,
            "encoding": "0x%08X" % word,
            "format": fmt,
            "status": "toolchain_alias",
            "fields": f,
            "note": note,
            "toolchain": toolchain,
        })
        md.append(row([code(name), code(real), code(asm),
                       code("0x%08X" % word), note]))

    md.append("")
    md.append("## 3. Instructions our spec lists that this toolchain does not know")
    md.append("")
    md.append("The assembler rejected every entry below, so this toolchain")
    md.append("produces no encoding for them.")
    md.append("")
    md.append(row(["mnemonic", "assembly attempted", "assembler error", "note"]))
    md.append(row(["---"] * 4))
    for name, asm, note in MISSING:
        word, err = asm_encode(mc, flags, tmp, asm)
        if word is not None:
            mismatches.append("%s: expected the assembler to reject it" % name)
            continue
        entries.append({
            "mnemonic": name,
            "operands": "",
            "assembly": asm,
            "encoding": None,
            "format": "R",
            "status": "not_in_toolchain",
            "fields": None,
            "note": note,
            "toolchain": toolchain,
            "toolchain_error": err,
        })
        md.append(row([code(name), code(asm), err, note]))

    md.append("")
    md.append("## 4. VX CSR encodings")
    md.append("")
    md.append("The CSR space is reached with the standard Zicsr instructions.  A")
    md.append("read is " + code("csrrs rd, csr, x0") + ", a write is "
              + code("csrrw rd, csr, rs2") + ".")
    md.append("The LLVM name column is the SysReg name of the toolchain, the")
    md.append("name column is the constant our own RTL uses in "
              + code("rtl/execution/gpu_csr.sv") + ".")
    md.append("")
    md.append(row(["csr", "llvm name", "our name", "csrrs encoding",
                   "csrrw encoding", "llvm name assembles", "note"]))
    md.append(row(["---"] * 7))
    for addr, llvm_name, note in CSR:
        rword, err = asm_encode(mc, flags, tmp,
                                "csrrs x5, 0x%02X, x0" % addr)
        wword, err2 = asm_encode(mc, flags, tmp,
                                 "csrrw x5, 0x%02X, x6" % addr)
        if rword is None or wword is None:
            mismatches.append("csr 0x%02X: assembler failed (%s %s)"
                              % (addr, err, err2))
            continue
        named_ok = None
        if llvm_name:
            nword, nerr = asm_encode(mc, flags, tmp,
                                     "csrrs x5, %s, x0" % llvm_name)
            named_ok = (nword == rword)
            if not named_ok:
                mismatches.append("csr 0x%02X: the name %s did not assemble to "
                                  "the same word (%s)" % (addr, llvm_name, nerr))
        our_name = ours.get(addr, "-")
        rf = decode_fields(rword, "R")
        wf = decode_fields(wword, "R")
        for mnem, word, f, opnd in (("csrrs", rword, rf,
                                     "x5, 0x%02X, x0" % addr),
                                    ("csrrw", wword, wf,
                                     "x5, 0x%02X, x6" % addr)):
            entries.append({
                "mnemonic": mnem,
                "operands": opnd,
                "assembly": mnem + " " + opnd,
                "encoding": "0x%08X" % word,
                "format": "CSR",
                "status": "toolchain",
                "fields": f,
                "csr": "0x%02X" % addr,
                "csr_name_llvm": llvm_name,
                "csr_name_ours": our_name,
                "llvm_name_assembles": named_ok,
                "note": note,
                "toolchain": toolchain,
            })
        md.append(row([code("0x%02X" % addr), llvm_name or "-", code(our_name),
                       code("0x%08X" % rword), code("0x%08X" % wword),
                       ("yes" if named_ok else ("no" if named_ok is False
                                               else "-")), note]))

    md.append("")
    md.append("## 5. Field layout")
    md.append("")
    md.append("R-type (" + code("opcode = 0x0B") + "):")
    md.append("")
    md.append("    bits 31:25  funct7")
    md.append("    bits 24:20  rs2")
    md.append("    bits 19:15  rs1")
    md.append("    bits 14:12  funct3")
    md.append("    bits 11:07  rd")
    md.append("    bits 06:00  opcode")
    md.append("")
    md.append("R4-type (" + code("opcode = 0x2B") + "):")
    md.append("")
    md.append("    bits 31:27  rs3")
    md.append("    bits 26:25  funct2")
    md.append("    bits 24:20  rs2")
    md.append("    bits 19:15  rs1")
    md.append("    bits 14:12  funct3")
    md.append("    bits 11:07  rd")
    md.append("    bits 06:00  opcode")
    md.append("")
    md.append("CSR (" + code("opcode = 0x73") + "): "
               + code("funct3") + " = 1 csrrw, 2 csrrs, 3 csrrc, 5 csrrwi, "
               + "6 csrrsi, 7 csrrci.  The CSR address is the " + code("rs1")
               + " field for the register forms and the " + code("zimm")
               + " field for the immediate forms.")
    md.append("")

    return entries, "\n".join(md) + "\n", mismatches


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--check", action="store_true",
                    help="regenerate into a temp dir and diff against the "
                         "committed files")
    ap.add_argument("--mc", default=DEFAULT_MC, help="path to llvm-mc")
    ap.add_argument("--flags", default=" ".join(DEFAULT_FLAGS),
                    help="assembler flags")
    args = ap.parse_args()

    mc = args.mc
    if not os.path.exists(mc):
        found = subprocess.run(["which", mc], capture_output=True,
                               text=True).stdout.strip()
        if not found:
            print("error: %s not found (set VX_LLVM_MC)" % mc,
                  file=sys.stderr)
            return 2
        mc = found
    flags = args.flags.split()

    with tempfile.TemporaryDirectory() as tmp:
        entries, md, mismatches = build(mc, flags, tmp)

    payload = json.dumps(entries, indent=2) + "\n"
    if args.check:
        bad = 0
        for rel, text in ((MD_REL, md), (JSON_REL, payload)):
            path = os.path.join(ROOT, rel)
            if not os.path.exists(path):
                print("MISSING %s" % rel)
                bad += 1
                continue
            with open(path, encoding="utf-8") as f:
                old = f.read()
            if old != text:
                print("DIFFERS %s" % rel)
                bad += 1
            else:
                print("OK %s" % rel)
        for m in mismatches:
            print("MISMATCH %s" % m)
        return 1 if (bad or mismatches) else 0

    for rel, text in ((MD_REL, md), (JSON_REL, payload)):
        path = os.path.join(ROOT, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        print("wrote %s" % rel)

    print("entries: %d" % len(entries))
    print("toolchain encodings: %d" % len(
        [e for e in entries if e["status"].startswith("toolchain")]))
    print("not in toolchain: %d" % len(
        [e for e in entries if e["status"] == "not_in_toolchain"]))
    for m in mismatches:
        print("MISMATCH %s" % m)
    return 1 if mismatches else 0


if __name__ == "__main__":
    sys.exit(main())



