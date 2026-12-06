#!/usr/bin/env python3
"""Host-side driver for the CuPBoP/Vortex VecAdd kernel on our own RTL.

results/toolchain/vecadd.vxbin is a real CuPBoP artefact: a Vortex .vxbin
container holding the RISC-V code that the CuPBoP pipeline produced from
benchmarks/level1/vecadd/vecadd.cu.  This driver plays the role that the Vortex
runtime plays on a real board:

  * it parses the .vxbin container and the ELF symbol table, so every ABI
    constant (image base, BSS end, TLS block size) comes from the artefact
    rather than from a hand-copied number, and it cross-checks the stack/TLS
    setup against the instructions that are actually in the image;
  * it builds the kernel-argument block (kernel_arg_t) in the exact layout that
    results/toolchain/vecadd.kernel_wrapper.cpp declares;
  * it allocates the device buffers a/b/c and fills a/b with host data;
  * it writes the flat image, the sparse program image and the pre-mapped
    region list that the testbench needs;
  * it computes the CPU golden result in IEEE-754 single precision and compares
    it against the window the testbench dumps.

Sub-commands
  prepare   write image.hex / program.sparse / regions.map / golden.txt /
            launch.args / launch.json into --outdir
  check     compare the dumped windows against the golden
"""

import argparse
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

# ---- launch parameters chosen by the host ---------------------------------
N_ELEMENTS = 1024
GRID = (32, 1, 1)    # ctx.num_groups -> number of vx_spawn_threads tasks
BLOCK = (32, 1, 1)   # ctx.local_size -> block_size / block_size_x

# ---- device memory layout (flat 16 MiB window of the testbench) -----------
ADDR_KARGS = 0x00100000
ADDR_A = 0x00200000
ADDR_B = 0x00210000
ADDR_C = 0x00220000
ADDR_EXIT = 0x00008348   # _Exit stores the exit code here

C_SENTINEL = 0xDEADBEEF  # c is pre-filled so that an unwritten element fails

# ---- facts baked into the kernel image, cross-checked against the code -----
STACK_BASE = 0xFFF80000  # init_regs: lui sp,0x1fff ; slli sp,sp,7
STACK_LOG2 = 14          # init_regs: slli t1,t0,0xe

EXPECTED_INIT_REGS = (
    (0x1800000A4, 0x01FFF137, "lui  sp,0x1fff"),
    (0x1800000A8, 0x00711113, "slli sp,sp,7"),
    (0x1800000B4, 0x00E29313, "slli t1,t0,0xe"),
)
EXPECTED_TLS_INIT = (
    (0x1800000C8, 0x00003217, "auipc tp,0x3"),
    (0x1800000CC, 0x08820213, "addi  tp,tp,0x88"),
)
TLS_AUIPC_PC = 0x1800000C8
TLS_AUIPC_IMM = 0x3
TLS_ADDI_IMM = 0x88

SPARSE_PAGE_SHIFT = 16
SPARSE_PAGE_LIMIT = 256


def f32(x):
    """Round a Python float to the nearest IEEE-754 binary32 value."""
    return struct.unpack("<f", struct.pack("<f", x))[0]


def f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def read_elf_symbols(path):
    with open(path, "rb") as fh:
        d = fh.read()
    if d[:4] != b"\x7fELF" or d[4] != 2 or d[5] != 1:
        raise SystemExit("%s is not a little-endian ELF64 file" % path)
    e_shoff = struct.unpack_from("<Q", d, 0x28)[0]
    e_shentsize = struct.unpack_from("<H", d, 0x3A)[0]
    e_shnum = struct.unpack_from("<H", d, 0x3C)[0]
    e_shstrndx = struct.unpack_from("<H", d, 0x3E)[0]

    secs = []
    for i in range(e_shnum):
        off = e_shoff + i * e_shentsize
        (sh_name, sh_type, _flags, sh_addr, sh_offset, sh_size,
         sh_link, _info, _align, sh_entsize) = struct.unpack_from("<IIQQQQIIQQ", d, off)
        secs.append({"name": sh_name, "type": sh_type, "addr": sh_addr,
                     "offset": sh_offset, "size": sh_size, "link": sh_link,
                     "entsize": sh_entsize})

    def cstr(base, off):
        o = base + off
        return d[o:d.index(b"\0", o)].decode("ascii", "replace")

    syms = {}
    for s in secs:
        if s["type"] != 2 or s["entsize"] == 0:   # SHT_SYMTAB
            continue
        strtab = secs[s["link"]]
        for i in range(s["size"] // s["entsize"]):
            o = s["offset"] + i * s["entsize"]
            (st_name, _info, _other, _shndx, st_value, _size) = struct.unpack_from("<IBBHQQ", d, o)
            nm = cstr(strtab["offset"], st_name)
            if nm and nm not in syms:
                syms[nm] = st_value
    return syms


def read_vxbin(path):
    with open(path, "rb") as fh:
        d = fh.read()
    if d[:6] != b"VXBIN\0":
        raise SystemExit("%s is not a VXBIN container" % path)
    version = struct.unpack_from("<H", d, 6)[0]
    min_vma, max_vma = struct.unpack_from("<QQ", d, 8)
    return version, min_vma, max_vma, d[24:]


def build_kargs(grid, block, args, num_args, work_dim=3, kernel_idx=0):
    """kernel_arg_t exactly as vecadd.kernel_wrapper.cpp declares it."""
    ctx = bytearray(64)
    struct.pack_into("<3I", ctx, 0, grid[0], grid[1], grid[2])   # num_groups
    struct.pack_into("<3I", ctx, 12, 0, 0, 0)                    # global_offset
    struct.pack_into("<3I", ctx, 24, block[0], block[1], block[2])  # local_size
    struct.pack_into("<Q", ctx, 40, 0)                           # printf_buffer
    struct.pack_into("<I", ctx, 48, 0)                           # printf_buffer_position
    struct.pack_into("<I", ctx, 52, 0)                           # printf_buffer_capacity
    struct.pack_into("<I", ctx, 56, work_dim)
    struct.pack_into("<I", ctx, 60, 0)                           # dyn_shared_mem_size
    out = bytearray(ctx)
    out += struct.pack("<i", kernel_idx)
    out += struct.pack("<i", num_args)
    for a in args:
        out += struct.pack("<Q", a)
    # args[num_args] is memcpy_symbol_array[0]; zero skips vx_printf and memcpy
    out += struct.pack("<Q", 0)
    return bytes(out)


def write_flat(path, regions):
    with open(path, "w", encoding="ascii") as fh:
        for addr, blob in regions:
            if addr % 4 or len(blob) % 4:
                raise SystemExit("flat region at 0x%x is not word aligned" % addr)
            fh.write("@%08x\n" % (addr // 4))
            for i in range(0, len(blob), 4):
                fh.write("%08x\n" % int.from_bytes(blob[i:i + 4], "little"))


def write_sparse(path, base, blob):
    with open(path, "w", encoding="ascii") as fh:
        for i in range(0, len(blob), 4):
            fh.write("%x %08x\n" % (base + i, int.from_bytes(blob[i:i + 4], "little")))


def write_regions(path, regions):
    with open(path, "w", encoding="ascii") as fh:
        for addr, nbytes in regions:
            fh.write("%x %d\n" % (addr, nbytes))


def host_vectors(n):
    """Host-side input data. Magnitudes stay within 2^-4 .. 2^11 so that the
    double-precision sum of two binary32 values is exact and the golden result
    is the correctly rounded binary32 sum (no double rounding)."""
    a = [f32(0.5 + i * 0.1234567) for i in range(n)]
    b = [f32(1000.0 - i * 0.9876543) for i in range(n)]
    return a, b


def golden(a, b):
    """c[i] = fadd.s(fadd.s(a[i], b[i]), +0.0f), as the kernel computes it."""
    out = []
    for x, y in zip(a, b):
        s = f32(x + y)      # fadd.s fa4,fa4,fa3
        s = f32(s + 0.0)    # fadd.s fa4,fa4,fa5 with fa5 == +0.0f
        out.append(f32_bits(s))
    return out


def word_at(image, base, pc):
    off = pc - base
    if off < 0 or off + 4 > len(image):
        raise SystemExit("address 0x%x is outside the kernel image" % pc)
    return int.from_bytes(image[off:off + 4], "little")


def cmd_prepare(opt):
    with open(os.path.join(ROOT, "configs", opt.config + ".json")) as fh:
        cfg = json.load(fh)
    num_warps = int(cfg["NUM_WARPS"])
    tpw = int(cfg["THREADS_PER_WARP"])
    num_cores = int(cfg["NUM_CORES"])
    num_threads = num_cores * num_warps * tpw

    syms = read_elf_symbols(opt.elf)
    version, min_vma, max_vma, payload = read_vxbin(opt.vxbin)

    for name in ("_edata", "__BSS_END__", "__tbss_size"):
        if name not in syms:
            raise SystemExit("ELF symbol %s not found" % name)
    edata = syms["_edata"]
    bss_end = syms["__BSS_END__"]
    tls_block = syms["__tbss_size"]

    image_len = edata - min_vma
    if image_len > len(payload):
        raise SystemExit("payload (%d bytes) is shorter than _edata-min_vma (%d)"
                         % (len(payload), image_len))
    if len(payload) != image_len:
        print("note: vxbin payload is %d bytes, _edata-min_vma is %d; the trailing "
              "%d bytes are the VXLAYOUT footer and are not loaded"
              % (len(payload), image_len, len(payload) - image_len))
    image = payload[:image_len]

    for pc, word, text in EXPECTED_INIT_REGS + EXPECTED_TLS_INIT:
        got = word_at(image, min_vma, pc)
        if got != word:
            raise SystemExit("ABI cross-check failed at 0x%x: expected %08x (%s), "
                             "image has %08x" % (pc, word, text, got))
    if STACK_BASE != ((0x1FFF << 12) << 7):
        raise SystemExit("STACK_BASE does not reproduce lui sp,0x1fff ; slli sp,sp,7")
    tls_base = TLS_AUIPC_PC + (TLS_AUIPC_IMM << 12) + TLS_ADDI_IMM
    if tls_base != bss_end:
        raise SystemExit("tp base 0x%x does not match __BSS_END__ 0x%x"
                         % (tls_base, bss_end))

    regions = [
        (tls_base, num_threads * tls_block),
        (STACK_BASE - (num_threads << STACK_LOG2), num_threads << STACK_LOG2),
    ]

    pages = set()
    for base, nbytes in regions + [(min_vma, image_len)]:
        if nbytes == 0:
            continue
        first = base >> SPARSE_PAGE_SHIFT
        last = (base + nbytes - 1) >> SPARSE_PAGE_SHIFT
        for p in range(first, last + 1):
            pages.add(p)
    if len(pages) > SPARSE_PAGE_LIMIT:
        raise SystemExit("sparse page budget exceeded: %d pages (limit %d)"
                         % (len(pages), SPARSE_PAGE_LIMIT))

    kargs = build_kargs(GRID, BLOCK, [ADDR_A, ADDR_B, ADDR_C, N_ELEMENTS], 4)
    a, b = host_vectors(N_ELEMENTS)
    blob_a = b"".join(struct.pack("<f", v) for v in a)
    blob_b = b"".join(struct.pack("<f", v) for v in b)
    blob_c = b"".join(struct.pack("<I", C_SENTINEL) for _ in range(N_ELEMENTS))

    out = opt.outdir
    os.makedirs(out, exist_ok=True)
    write_flat(os.path.join(out, "image.hex"),
               [(ADDR_KARGS, kargs), (ADDR_A, blob_a),
                (ADDR_B, blob_b), (ADDR_C, blob_c)])
    write_sparse(os.path.join(out, "program.sparse"), min_vma, image)
    write_regions(os.path.join(out, "regions.map"), regions)
    gold = golden(a, b)
    with open(os.path.join(out, "golden.txt"), "w", encoding="ascii") as fh:
        for w in gold:
            fh.write("%08x\n" % w)

    plusargs = [
        "+SPARSE_IMAGE=" + os.path.join(out, "program.sparse"),
        "+MAPFILE=" + os.path.join(out, "regions.map"),
        "+ENTRY=0x%x" % min_vma,
        "+KARGS=0x%x" % ADDR_KARGS,
        "+GRID_X=1",
        "+GRID_Y=1",
        "+GRID_Z=1",
        "+BLOCK_X=%d" % BLOCK[0],
        "+BLOCK_Y=%d" % BLOCK[1],
        "+BLOCK_Z=%d" % BLOCK[2],
        "+DUMP_FILE=" + os.path.join(out, "c.rtl"),
        "+DUMP_ADDR=0x%x" % ADDR_C,
        "+DUMP_BYTES=%d" % (N_ELEMENTS * 4),
        "+DUMP2_FILE=" + os.path.join(out, "exit.rtl"),
        "+DUMP2_ADDR=0x%x" % ADDR_EXIT,
        "+DUMP2_BYTES=4",
        "+MAX_CYCLES=%d" % opt.max_cycles,
    ]
    with open(os.path.join(out, "launch.args"), "w", encoding="ascii") as fh:
        fh.write("\n".join(plusargs) + "\n")

    # the same launch contract for the functional reference model, so the
    # differential check does not have to be re-derived in the shell
    refargs = [
        "--config", opt.config,
        "--image", os.path.join(out, "image.hex"),
        "--sparse-image", os.path.join(out, "program.sparse"),
        "--entry", "0x%x" % min_vma,
        "--kargs", "0x%x" % ADDR_KARGS,
        "--grid", "1,1,1",
        "--block", "%d,%d,%d" % BLOCK,
        "--dump-addr", "0x%x" % ADDR_C,
        "--dump-bytes", "%d" % (N_ELEMENTS * 4),
        "--out", os.path.join(out, "c.ref"),
    ]
    with open(os.path.join(out, "ref.args"), "w", encoding="ascii") as fh:
        fh.write("\n".join(refargs) + "\n")

    facts = {
        "vxbin_version": version,
        "image_base": "0x%x" % min_vma,
        "image_bytes": image_len,
        "max_vma": "0x%x" % max_vma,
        "bss_end": "0x%x" % bss_end,
        "tls_base": "0x%x" % tls_base,
        "tls_block_bytes": tls_block,
        "stack_base": "0x%x" % STACK_BASE,
        "stack_log2": STACK_LOG2,
        "hardware_threads": num_threads,
        "sparse_pages": len(pages),
        "grid": list(GRID),
        "block": list(BLOCK),
        "n_elements": N_ELEMENTS,
        "kargs_addr": "0x%x" % ADDR_KARGS,
        "kargs_bytes": len(kargs),
        "a_addr": "0x%x" % ADDR_A,
        "b_addr": "0x%x" % ADDR_B,
        "c_addr": "0x%x" % ADDR_C,
        "exit_mailbox": "0x%x" % ADDR_EXIT,
    }
    with open(os.path.join(out, "launch.json"), "w", encoding="ascii") as fh:
        json.dump(facts, fh, indent=2, sort_keys=True)
        fh.write("\n")

    print("kernel image : 0x%x .. 0x%x (%d bytes, vxbin version %d)"
          % (min_vma, min_vma + image_len, image_len, version))
    print("BSS end      : 0x%x   TLS base 0x%x block 0x%x"
          % (bss_end, tls_base, tls_block))
    print("stacks       : 0x%x .. 0x%x (%d threads, stride 0x%x)"
          % (STACK_BASE - (num_threads << STACK_LOG2), STACK_BASE,
             num_threads, 1 << STACK_LOG2))
    print("sparse pages : %d of %d" % (len(pages), SPARSE_PAGE_LIMIT))
    print("kargs        : 0x%x (%d bytes)  grid=%s block=%s n=%d"
          % (ADDR_KARGS, len(kargs), GRID, BLOCK, N_ELEMENTS))
    print("wrote %s" % out)
    return 0


def cmd_check(opt):
    out = opt.outdir
    with open(os.path.join(out, "golden.txt"), encoding="ascii") as fh:
        gold = [int(x, 16) for x in fh.read().split()]
    with open(os.path.join(out, "c.rtl"), encoding="ascii") as fh:
        got = [int(x, 16) for x in fh.read().split()]
    if len(got) != len(gold):
        raise SystemExit("c dump has %d words, golden has %d" % (len(got), len(gold)))
    bad = [(i, g, e) for i, (g, e) in enumerate(zip(got, gold)) if g != e]
    if bad:
        print("FAIL c buffer: %d of %d words differ" % (len(bad), len(gold)))
        for i, g, e in bad[:16]:
            print("  c[%4d] got %08x expected %08x" % (i, g, e))
        return 1
    print("OK c buffer: %d words match the CPU golden" % len(gold))

    exit_path = os.path.join(out, "exit.rtl")
    if not os.path.exists(exit_path):
        print("FAIL no exit mailbox dump")
        return 1
    with open(exit_path, encoding="ascii") as fh:
        words = fh.read().split()
    if not words:
        print("FAIL exit mailbox dump is empty")
        return 1
    code = int(words[0], 16)
    if code != 0:
        print("FAIL exit mailbox: 0x%08x (expected 0)" % code)
        return 1
    print("OK exit mailbox: 0x00000000")
    return 0


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd")
    sub.required = True

    p = sub.add_parser("prepare")
    p.add_argument("--outdir", default=os.path.join(ROOT, "build", "vecadd"))
    p.add_argument("--config", default="minimal")
    p.add_argument("--vxbin",
                   default=os.path.join(ROOT, "results", "toolchain", "vecadd.vxbin"))
    p.add_argument("--elf",
                   default=os.path.join(ROOT, "results", "toolchain", "vecadd.elf"))
    p.add_argument("--max-cycles", type=int, default=4000000)
    p.set_defaults(fn=cmd_prepare)

    c = sub.add_parser("check")
    c.add_argument("--outdir", default=os.path.join(ROOT, "build", "vecadd"))
    c.set_defaults(fn=cmd_check)

    opt = ap.parse_args()
    sys.exit(opt.fn(opt))


if __name__ == "__main__":
    main()
