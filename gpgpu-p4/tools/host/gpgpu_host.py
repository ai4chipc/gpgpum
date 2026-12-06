#!/usr/bin/env python3
"""Generic host driver for a CuPBoP/Vortex CUDA kernel running on our own RTL.

A benchmark directory holds a real CUDA source file plus a ``bench.py`` that
describes the launch.  This driver plays the role the Vortex runtime plays on a
real board:

  * it parses the .vxbin container and the ELF symbol table, so every ABI
    constant (image base, BSS end, TLS block size) comes from the artefact;
  * it *derives* the stack and TLS setup by decoding the instructions that
    vx_start.S actually put in the image, and cross-checks the result against
    the linker symbols, instead of trusting a hand-copied number;
  * it builds the kernel-argument block (kernel_arg_t) in the layout that the
    generated kernel_wrapper.cpp declares;
  * it allocates the device buffers, pre-fills every output with a sentinel so
    an unwritten element cannot pass, and writes the flat image, the sparse
    program image and the pre-mapped region list the testbench needs;
  * it emits one launch contract that both the Verilator model and the
    functional reference model consume, so the differential check does not
    have to be re-derived in the shell.

Sub-commands
  prepare   write image.hex / program.sparse / regions.map / launch.args /
            ref.args / launch.json into --outdir
  check     compare the dumped window against the CPU golden and against the
            reference-model window
"""

import argparse
import importlib.util
import json
import os
import re
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))

# ---- device memory layout (flat 16 MiB window of the testbench) -----------
ADDR_KARGS = 0x00100000
ADDR_ARENA = 0x00200000          # inputs first, then outputs
ARENA_LIMIT = 0x01000000         # the flat window is 16 MiB
ADDR_EXIT = 0x00008348           # _Exit stores the exit code here

SENTINEL = 0xDEADBEEF            # pre-filled into every output word

SPARSE_PAGE_SHIFT = 16
SPARSE_PAGE_LIMIT = 256

# The stack/TLS setup lives in the first part of the image: vx_start.S is linked
# into .init at min_vma.  Searching further would risk matching an unrelated
# prologue in the kernel or in libc.
ABI_SEARCH_BYTES = 0x400


def f32(x):
    """Round a Python float to the nearest IEEE-754 binary32 value."""
    return struct.unpack("<f", struct.pack("<f", x))[0]


def f32_bits(x):
    return struct.unpack("<I", struct.pack("<f", x))[0]


def align_up(x, a):
    return (x + a - 1) // a * a


def read_elf_symbols(path):
    with open(path, "rb") as fh:
        d = fh.read()
    if d[:4] != b"\x7fELF" or d[4] != 2 or d[5] != 1:
        raise SystemExit("%s is not a little-endian ELF64 file" % path)
    e_shoff = struct.unpack_from("<Q", d, 0x28)[0]
    e_shentsize = struct.unpack_from("<H", d, 0x3A)[0]
    e_shnum = struct.unpack_from("<H", d, 0x3C)[0]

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


# ---- decoding the ABI setup that vx_start.S put into the image ------------

def _lui_imm(word, rd):
    """imm20 << 12 when `word` is `lui rd, imm20`, else None."""
    if (word & 0x7F) != 0x37:
        return None
    if ((word >> 7) & 0x1F) != rd:
        return None
    return ((word >> 12) & 0xFFFFF) << 12


def _slli_shamt(word, rd, rs1):
    """shamt when `word` is `slli rd, rs1, shamt`, else None."""
    if (word & 0x7F) != 0x13:
        return None
    if ((word >> 12) & 0x7) != 0x1:
        return None
    if ((word >> 7) & 0x1F) != rd or ((word >> 15) & 0x1F) != rs1:
        return None
    if ((word >> 25) & 0x7F) != 0:
        return None
    return (word >> 20) & 0x3F


def _auipc_imm(word, rd):
    if (word & 0x7F) != 0x17:
        return None
    if ((word >> 7) & 0x1F) != rd:
        return None
    return (word >> 12) & 0xFFFFF


def _addi_imm(word, rd, rs1):
    if (word & 0x7F) != 0x13:
        return None
    if ((word >> 12) & 0x7) != 0x0:
        return None
    if ((word >> 7) & 0x1F) != rd or ((word >> 15) & 0x1F) != rs1:
        return None
    imm = (word >> 20) & 0xFFF
    return imm - 0x1000 if imm & 0x800 else imm


def derive_abi(image, min_vma):
    """Recover the stack/TLS constants from the instructions in the image.

    Returns a dict with stack_base, stack_log2, tls_base and the offsets the
    constants were found at, so the caller can report what was actually decoded.
    """
    words = []
    for off in range(0, min(ABI_SEARCH_BYTES, len(image) - 3), 4):
        words.append((off, int.from_bytes(image[off:off + 4], "little")))

    stack_base = None
    stack_at = None
    for i in range(len(words) - 1):
        off, w = words[i]
        lui = _lui_imm(w, 2)                       # lui sp, imm20
        if lui is None:
            continue
        shamt = _slli_shamt(words[i + 1][1], 2, 2)  # slli sp, sp, shamt
        if shamt is None:
            continue
        stack_base = lui << shamt
        stack_at = off
        break
    if stack_base is None:
        raise SystemExit("ABI: no `lui sp, imm ; slli sp, sp, shamt` pair found"
                         " in the first 0x%x bytes of the image" % ABI_SEARCH_BYTES)

    stack_log2 = None
    log2_at = None
    for off, w in words:
        shamt = _slli_shamt(w, 6, 5)                # slli t1, t0, shamt
        if shamt is not None:
            stack_log2 = shamt
            log2_at = off
            break
    if stack_log2 is None:
        raise SystemExit("ABI: no `slli t1, t0, shamt` found in the first 0x%x bytes"
                         " of the image" % ABI_SEARCH_BYTES)
    if not 12 <= stack_log2 <= 20:
        raise SystemExit("ABI: decoded stack log2 = %d, outside the plausible range"
                         % stack_log2)

    tls_base = None
    tls_at = None
    for i in range(len(words) - 1):
        off, w = words[i]
        hi = _auipc_imm(w, 4)                       # auipc tp, imm20
        if hi is None:
            continue
        lo = _addi_imm(words[i + 1][1], 4, 4)       # addi tp, tp, imm12
        if lo is None:
            continue
        tls_base = (min_vma + off) + (hi << 12) + lo
        tls_at = off
        break
    if tls_base is None:
        raise SystemExit("ABI: no `auipc tp ; addi tp, tp` pair found in the first"
                         " 0x%x bytes of the image" % ABI_SEARCH_BYTES)

    return {"stack_base": stack_base, "stack_at": stack_at,
            "stack_log2": stack_log2, "stack_log2_at": log2_at,
            "tls_base": tls_base, "tls_at": tls_at}


def build_kargs(grid, block, args, num_args, dyn_shared=0, work_dim=3, kernel_idx=0):
    """kernel_arg_t exactly as the generated kernel_wrapper.cpp declares it."""
    ctx = bytearray(64)
    struct.pack_into("<3I", ctx, 0, grid[0], grid[1], grid[2])       # num_groups
    struct.pack_into("<3I", ctx, 12, 0, 0, 0)                        # global_offset
    struct.pack_into("<3I", ctx, 24, block[0], block[1], block[2])   # local_size
    struct.pack_into("<Q", ctx, 40, 0)                               # printf_buffer
    struct.pack_into("<I", ctx, 48, 0)                               # printf_buffer_position
    struct.pack_into("<I", ctx, 52, 0)                               # printf_buffer_capacity
    struct.pack_into("<I", ctx, 56, work_dim)
    struct.pack_into("<I", ctx, 60, dyn_shared)                      # dyn_shared_mem_size
    out = bytearray(ctx)
    out += struct.pack("<i", kernel_idx)
    out += struct.pack("<i", num_args)
    for a in args:
        out += struct.pack("<Q", a & 0xFFFFFFFFFFFFFFFF)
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


def load_bench(path):
    spec = importlib.util.spec_from_file_location("gpgpu_bench", path)
    if spec is None or spec.loader is None:
        raise SystemExit("cannot load benchmark module %s" % path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    if not hasattr(mod, "build"):
        raise SystemExit("%s does not define build()" % path)
    return mod


def static_lmem_bytes(build_dir, kernel_idx=0):
    """The per-CTA static __shared__ byte count the generated wrapper uses.

    main() sets __vx_lmem_per_cta_bytes = kernel_static_lmem_bytes[kernel_idx] +
    dyn_shared_mem_size, and __local_mem(size) slices the CTA window by
    local_group_id * size, so the host must size +LMEM from exactly this number.
    """
    wrapper = os.path.join(build_dir, "kernel_wrapper.cpp")
    if not os.path.exists(wrapper):
        return 0
    with open(wrapper, encoding="utf-8", errors="replace") as fh:
        text = fh.read()
    m = re.search(r"kernel_static_lmem_bytes\[\]\s*=\s*\{([^}]*)\}", text)
    if not m:
        return 0
    vals = [int(v) for v in re.findall(r"(\d+)\s*u", m.group(1))]
    if not vals or kernel_idx >= len(vals):
        return 0
    return vals[kernel_idx]


def lookup_num_args(build_dir, kernel_idx=0):
    """(kernel_idx, mangled name, num_args) from the translator lookup.txt.

    lookup.txt holds one ``<idx> <mangled name> <num_args>`` line per kernel in
    the translation unit.  The generated wrapper dispatches on
    ``kernel_arg->kernel_idx``, so a benchmark may launch any one of them.
    """
    p = os.path.join(build_dir, "lookup.txt")
    if not os.path.exists(p):
        return None
    with open(p, encoding="utf-8", errors="replace") as fh:
        lines = [ln.split() for ln in fh.read().splitlines() if ln.strip()]
    for line in lines:
        if len(line) < 3:
            continue
        try:
            idx, name, nargs = int(line[0]), line[1], int(line[2])
        except ValueError:
            continue
        if idx == kernel_idx:
            return idx, name, nargs
    return None


def cmd_prepare(opt):
    with open(os.path.join(ROOT, "configs", opt.config + ".json")) as fh:
        cfg = json.load(fh)
    num_warps = int(cfg["NUM_WARPS"])
    tpw = int(cfg["THREADS_PER_WARP"])
    num_cores = int(cfg["NUM_CORES"])
    smem_size = int(cfg["SHARED_MEMORY_SIZE"])
    num_threads = num_cores * num_warps * tpw

    bench = load_bench(opt.bench)
    plan = bench.build()

    syms = read_elf_symbols(opt.elf)
    version, min_vma, max_vma, payload = read_vxbin(opt.vxbin)

    for name in ("_edata", "__BSS_END__", "__tls_block_size"):
        if name not in syms:
            raise SystemExit("ELF symbol %s not found" % name)
    edata = syms["_edata"]
    bss_end = syms["__BSS_END__"]
    tls_block = syms["__tls_block_size"]

    image_len = edata - min_vma
    if image_len > len(payload):
        raise SystemExit("payload (%d bytes) is shorter than _edata-min_vma (%d)"
                         % (len(payload), image_len))
    image = payload[:image_len]

    abi = derive_abi(image, min_vma)
    if abi["tls_base"] != bss_end:
        raise SystemExit("ABI cross-check failed: the image sets tp = 0x%x but"
                         " __BSS_END__ is 0x%x" % (abi["tls_base"], bss_end))

    regions = [
        (abi["tls_base"], num_threads * tls_block),
        (abi["stack_base"] - (num_threads << abi["stack_log2"]),
         num_threads << abi["stack_log2"]),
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

    # ---- arena: inputs then outputs, 64-byte aligned ----------------------
    cursor = ADDR_ARENA
    addrs = {}
    flat = []
    for item in plan.get("inputs", []):
        name = item["name"]
        data = item["data"]
        nbytes = item.get("nbytes", len(data))
        if len(data) != nbytes:
            raise SystemExit("input %s: %d bytes of data for a %d byte buffer"
                             % (name, len(data), nbytes))
        if nbytes % 4:
            raise SystemExit("input %s is not a whole number of words" % name)
        addrs[name] = cursor
        flat.append((cursor, data))
        cursor = align_up(cursor + nbytes, 64)

    out_first = cursor
    out_words = []
    for item in plan.get("outputs", []):
        name = item["name"]
        nbytes = item["nbytes"]
        if nbytes % 4:
            raise SystemExit("output %s is not a whole number of words" % name)
        addrs[name] = cursor
        # An output may carry initial data: that is how an in-place buffer such as
        # SAXPY's y is expressed.  Everything else starts as the sentinel, so an
        # element the kernel never writes cannot pass the comparison.
        if "data" in item:
            if len(item["data"]) != nbytes:
                raise SystemExit("output %s: %d bytes of data for a %d byte buffer"
                                 % (name, len(item["data"]), nbytes))
            blob = item["data"]
        else:
            blob = b"".join(struct.pack("<I", SENTINEL) for _ in range(nbytes // 4))
        # The dump window runs to the end of the last buffer, and every buffer is
        # padded to the 64-byte arena alignment, so that padding is inside the
        # window the checker compares.  It has to hold the sentinel as well:
        # otherwise it reads back as whatever the loader leaves in memory the
        # image never wrote, and the comparison fails on bytes no kernel was
        # ever asked to produce.
        nxt = align_up(cursor + nbytes, 64)
        pad = nxt - (cursor + nbytes)
        if pad:
            blob = blob + b"".join(struct.pack("<I", SENTINEL) for _ in range(pad // 4))
        flat.append((cursor, blob))
        out_words.append((name, cursor, nbytes // 4))
        cursor = nxt
    out_last = cursor
    if out_last > ARENA_LIMIT:
        raise SystemExit("buffers end at 0x%x, past the 0x%x flat window"
                         % (out_last, ARENA_LIMIT))

    grid = tuple(plan.get("grid", (1, 1, 1)))
    block = tuple(plan.get("block", (32, 1, 1)))
    dyn_shared = int(plan.get("dyn_shared", 0))

    arg_vals = []
    for a in plan["args"]:
        if isinstance(a, str):
            if a not in addrs:
                raise SystemExit("argument %r names an unknown buffer" % a)
            arg_vals.append(addrs[a])
        elif isinstance(a, float):
            # A CUDA `float` parameter: the generated wrapper loads it out of the
            # low 32 bits of its 64-bit argument slot with flw, so the slot has to
            # hold the binary32 bit pattern.  Passing int(a) instead would hand the
            # kernel a denormal, and both the RTL and the reference model would
            # agree on the wrong answer.
            arg_vals.append(struct.unpack("<I", struct.pack("<f", a))[0])
        elif isinstance(a, tuple) and len(a) == 2 and a[0] == "f64":
            arg_vals.append(struct.unpack("<Q", struct.pack("<d", a[1]))[0])
        else:
            arg_vals.append(int(a))

    kernel_idx = int(plan.get("kernel_idx", 0))
    look = lookup_num_args(opt.build_dir, kernel_idx)
    if look is None and kernel_idx != 0:
        raise SystemExit("the translator lookup.txt has no kernel index %d" % kernel_idx)
    if look is not None and look[2] != len(arg_vals):
        raise SystemExit("the translator reported %d kernel arguments for %s but"
                         " the benchmark passes %d" % (look[2], look[1], len(arg_vals)))

    # ---- local memory sizing ---------------------------------------------
    # __local_mem(size) = LOCAL_MEM_BASE + local_group_id * size, so one hardware
    # CTA must cover groups_per_core slices.  Anything larger than the shared
    # memory array would silently fall out of the local aperture and be treated
    # as ordinary memory by the LSU, so this is checked rather than assumed.
    static_lmem = static_lmem_bytes(opt.build_dir, kernel_idx)
    slice_bytes = static_lmem + dyn_shared
    warps_per_group = (block[0] * block[1] * block[2] + tpw - 1) // tpw
    groups_per_core = max(1, num_warps // max(1, warps_per_group))
    lmem_need = groups_per_core * slice_bytes
    if lmem_need > smem_size:
        raise SystemExit("local memory needs %d bytes (%d groups x %d) but the"
                         " configuration only has %d" % (lmem_need, groups_per_core,
                                                          slice_bytes, smem_size))

    kargs = build_kargs(grid, block, arg_vals, len(arg_vals), dyn_shared,
                         kernel_idx=kernel_idx)
    flat.insert(0, (ADDR_KARGS, kargs))

    out = opt.outdir
    os.makedirs(out, exist_ok=True)
    write_flat(os.path.join(out, "image.hex"), flat)
    write_sparse(os.path.join(out, "program.sparse"), min_vma, image)
    write_regions(os.path.join(out, "regions.map"), regions)

    hw_grid = plan.get("hw_grid")
    if hw_grid is None:
        hw_grid = (num_cores, 1, 1)

    plusargs = [
        "+IMAGE=" + os.path.join(out, "image.hex"),
        "+SPARSE_IMAGE=" + os.path.join(out, "program.sparse"),
        "+MAPFILE=" + os.path.join(out, "regions.map"),
        "+ENTRY=0x%x" % min_vma,
        "+KARGS=0x%x" % ADDR_KARGS,
        "+GRID_X=%d" % hw_grid[0],
        "+GRID_Y=%d" % hw_grid[1],
        "+GRID_Z=%d" % hw_grid[2],
        "+BLOCK_X=%d" % block[0],
        "+BLOCK_Y=%d" % block[1],
        "+BLOCK_Z=%d" % block[2],
        "+LMEM=%d" % lmem_need,
        # A CuPBoP kernel is built without KMU_ENABLE, so vx_start.S enters on
        # warp 0 and brings the other warps up itself with vx_wspawn.  The
        # hardware must therefore not pre-activate them.
        "+ENTRY_WARPS=1",
        "+DUMP_FILE=" + os.path.join(out, "out.rtl"),
        "+DUMP_ADDR=0x%x" % out_first,
        "+DUMP_BYTES=%d" % (out_last - out_first),
        "+DUMP2_FILE=" + os.path.join(out, "exit.rtl"),
        "+DUMP2_ADDR=0x%x" % ADDR_EXIT,
        "+DUMP2_BYTES=4",
        "+MAX_CYCLES=%d" % int(plan.get("max_cycles", opt.max_cycles)),
    ]
    with open(os.path.join(out, "launch.args"), "w", encoding="ascii") as fh:
        fh.write("\n".join(plusargs) + "\n")

    refargs = [
        "--config", opt.config,
        "--image", os.path.join(out, "image.hex"),
        "--sparse-image", os.path.join(out, "program.sparse"),
        "--entry", "0x%x" % min_vma,
        "--kargs", "0x%x" % ADDR_KARGS,
        "--grid", "%d,%d,%d" % hw_grid,
        "--block", "%d,%d,%d" % block,
        "--lmem", "%d" % lmem_need,
        "--entry-warps", "1",
        "--dump-addr", "0x%x" % out_first,
        "--dump-bytes", "%d" % (out_last - out_first),
        "--out", os.path.join(out, "out.ref"),
    ]
    with open(os.path.join(out, "ref.args"), "w", encoding="ascii") as fh:
        fh.write("\n".join(refargs) + "\n")

    facts = {
        "bench": os.path.basename(os.path.dirname(os.path.abspath(opt.bench))),
        "vxbin_version": version,
        "image_base": "0x%x" % min_vma,
        "image_bytes": image_len,
        "max_vma": "0x%x" % max_vma,
        "bss_end": "0x%x" % bss_end,
        "tls_base": "0x%x" % abi["tls_base"],
        "tls_base_decoded_at": "0x%x" % (min_vma + abi["tls_at"]),
        "tls_block_bytes": tls_block,
        "stack_base": "0x%x" % abi["stack_base"],
        "stack_base_decoded_at": "0x%x" % (min_vma + abi["stack_at"]),
        "stack_log2": abi["stack_log2"],
        "stack_log2_decoded_at": "0x%x" % (min_vma + abi["stack_log2_at"]),
        "hardware_threads": num_threads,
        "sparse_pages": len(pages),
        "cuda_grid": list(grid),
        "cuda_block": list(block),
        "hw_grid": list(hw_grid),
        "kernel_idx": kernel_idx,
        "kernel_name": look[1] if look is not None else None,
        "static_lmem_bytes": static_lmem,
        "dyn_shared_bytes": dyn_shared,
        "warps_per_group": warps_per_group,
        "groups_per_core": groups_per_core,
        "lmem_bytes": lmem_need,
        "shared_memory_size": smem_size,
        "kargs_addr": "0x%x" % ADDR_KARGS,
        "kargs_bytes": len(kargs),
        "arena": "0x%x..0x%x" % (ADDR_ARENA, out_last),
        "dump_addr": "0x%x" % out_first,
        "dump_bytes": out_last - out_first,
        "outputs": [{"name": n, "addr": "0x%x" % a, "words": w}
                    for n, a, w in out_words],
        "exit_mailbox": "0x%x" % ADDR_EXIT,
    }
    with open(os.path.join(out, "launch.json"), "w", encoding="ascii") as fh:
        json.dump(facts, fh, indent=2, sort_keys=True)
        fh.write("\n")

    print("kernel image : 0x%x .. 0x%x (%d bytes, vxbin version %d)"
          % (min_vma, min_vma + image_len, image_len, version))
    print("ABI decoded  : stack base 0x%x (log2 %d), tp 0x%x  [checked vs __BSS_END__]"
          % (abi["stack_base"], abi["stack_log2"], abi["tls_base"]))
    print("stacks       : 0x%x .. 0x%x (%d threads, stride 0x%x)"
          % (abi["stack_base"] - (num_threads << abi["stack_log2"]), abi["stack_base"],
             num_threads, 1 << abi["stack_log2"]))
    print("sparse pages : %d of %d" % (len(pages), SPARSE_PAGE_LIMIT))
    print("launch       : cuda grid=%s block=%s  hw grid=%s"
          % (grid, block, tuple(hw_grid)))
    print("local memory : %d bytes (%d groups x %d) of %d"
          % (lmem_need, groups_per_core, slice_bytes, smem_size))
    print("arena        : 0x%x .. 0x%x, dump %d bytes at 0x%x"
          % (ADDR_ARENA, out_last, out_last - out_first, out_first))
    print("wrote %s" % out)
    return 0


def _read_words(path):
    with open(path, encoding="ascii") as fh:
        return [int(x, 16) for x in fh.read().split()]


def cmd_check(opt):
    out = opt.outdir
    with open(os.path.join(out, "launch.json")) as fh:
        facts = json.load(fh)
    bench = load_bench(opt.bench)
    plan = bench.build()

    got = _read_words(os.path.join(out, "out.rtl"))
    if len(got) != facts["dump_bytes"] // 4:
        raise SystemExit("RTL dump has %d words, the window holds %d"
                         % (len(got), facts["dump_bytes"] // 4))

    # rebuild the expected window from the golden, in the same output order
    golden = plan.get("golden")
    rc = 0
    if golden is not None:
        expect = []
        for o in facts["outputs"]:
            words = golden.get(o["name"])
            if words is None:
                raise SystemExit("no golden for output %s" % o["name"])
            if len(words) != o["words"]:
                raise SystemExit("golden for %s has %d words, the buffer holds %d"
                                 % (o["name"], len(words), o["words"]))
            expect.extend(words)
        # the driver pads each output up to a 64-byte boundary; those gap words
        # were never written, so they must still hold the sentinel
        pos = 0
        expect_padded = []
        for o in facts["outputs"]:
            expect_padded.extend(expect[pos:pos + o["words"]])
            pos += o["words"]
            pad = (-o["words"]) % 16
            expect_padded.extend([SENTINEL] * pad)
        if len(expect_padded) != len(got):
            raise SystemExit("expected window is %d words, the dump has %d"
                             % (len(expect_padded), len(got)))
        bad = [(i, g, e) for i, (g, e) in enumerate(zip(got, expect_padded)) if g != e]
        if bad:
            print("FAIL %s: %d of %d words differ from the CPU golden"
                  % (facts["bench"], len(bad), len(got)))
            for i, g, e in bad[:16]:
                print("  word %5d got %08x expected %08x" % (i, g, e))
            rc = 1
        else:
            print("OK %s: %d words match the CPU golden" % (facts["bench"], len(got)))

    ref_path = os.path.join(out, "out.ref")
    if os.path.exists(ref_path):
        ref = _read_words(ref_path)
        if len(ref) != len(got):
            print("FAIL reference dump has %d words, the RTL dump has %d"
                  % (len(ref), len(got)))
            rc = 1
        else:
            bad = [(i, g, e) for i, (g, e) in enumerate(zip(got, ref)) if g != e]
            if bad:
                print("FAIL %s: RTL and reference model disagree on %d of %d words"
                      % (facts["bench"], len(bad), len(got)))
                for i, g, e in bad[:16]:
                    print("  word %5d rtl %08x ref %08x" % (i, g, e))
                rc = 1
            else:
                print("OK %s: %d words identical to the reference model"
                      % (facts["bench"], len(got)))

    exit_path = os.path.join(out, "exit.rtl")
    if not os.path.exists(exit_path):
        print("FAIL no exit mailbox dump")
        return 1
    words = _read_words(exit_path)
    if not words or words[0] != 0:
        print("FAIL exit mailbox: %s (expected 0)"
              % ("empty" if not words else "0x%08x" % words[0]))
        rc = 1
    else:
        print("OK exit mailbox: 0x00000000")
    return rc


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd")
    sub.required = True

    p = sub.add_parser("prepare")
    p.add_argument("--bench", required=True, help="path to the benchmark bench.py")
    p.add_argument("--outdir", required=True)
    p.add_argument("--build-dir", required=True,
                   help="directory holding the compiled .elf/.vxbin/kernel_wrapper.cpp")
    p.add_argument("--config", default="minimal")
    p.add_argument("--max-cycles", type=int, default=4000000)
    p.add_argument("--elf", required=True)
    p.add_argument("--vxbin", required=True)
    p.set_defaults(fn=cmd_prepare)

    c = sub.add_parser("check")
    c.add_argument("--bench", required=True)
    c.add_argument("--outdir", required=True)
    c.set_defaults(fn=cmd_check)

    opt = ap.parse_args()
    sys.exit(opt.fn(opt))


if __name__ == "__main__":
    main()
