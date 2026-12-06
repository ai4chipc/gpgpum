#!/usr/bin/env python3
"""Prepare the artefacts and the CPU golden for one host side board test.

This helper reuses tools/host/gpgpu_host.py as the single source of truth:

  * with --elf/--vxbin it calls that tool's "prepare" sub-command, so the
    artefacts are exactly the ones the RTL testbench consumes;
  * without them it rebuilds the same flat image layout from the benchmark
    description alone.  That path exists because the CUDA toolchain (Vortex /
    CuPBoP) is not installed everywhere; the kernel program is then only a
    placeholder and the artefact directory says so in launch.json.  The CPU
    golden is always the real one, taken from the benchmark's bench.py.

In both cases the golden window is written to golden.hex (one 32 bit hex word
per line, the same format the testbench dumps) and is cross checked against
tools/host/gpgpu_host.py: the shared tool is run with the golden substituted
for the RTL dump and it has to report that the words match its own CPU golden.

The result window is NOT produced by this script in any way that could be
mistaken for a hardware result: it is the CPU golden of the benchmark.
"""

import argparse
import contextlib
import importlib.util
import io
import json
import os
import struct
import sys


def repo_root(explicit):
    if explicit:
        return os.path.abspath(explicit)
    here = os.path.dirname(os.path.abspath(__file__))
    # <root>/fpga/xilinx/host/golden.py -> <root>
    return os.path.abspath(os.path.join(here, "..", "..", ".."))


def parse_override(text):
    """--set NAME=VALUE: a module level constant of the benchmark."""
    if "=" not in text:
        raise SystemExit("--set needs NAME=VALUE, got %r" % text)
    name, value = text.split("=", 1)
    name = name.strip()
    value = value.strip()
    try:
        parsed = int(value, 0)
    except ValueError:
        try:
            parsed = float(value)
        except ValueError:
            parsed = value
    return name, parsed


def load_host_tool(root):
    path = os.path.join(root, "tools", "host", "gpgpu_host.py")
    if not os.path.exists(path):
        raise SystemExit("cannot find %s" % path)
    spec = importlib.util.spec_from_file_location("gpgpu_host", path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def arg_values(mod, plan, addrs):
    """The kernel argument values, exactly as tools/host/gpgpu_host.py builds
    them (a buffer name, a float, an f64 pair or a plain integer)."""
    values = []
    for a in plan["args"]:
        if isinstance(a, str):
            if a not in addrs:
                raise SystemExit("argument %r names an unknown buffer" % a)
            values.append(addrs[a])
        elif isinstance(a, float):
            values.append(struct.unpack("<I", struct.pack("<f", a))[0])
        elif isinstance(a, tuple) and len(a) == 2 and a[0] == "f64":
            values.append(struct.unpack("<Q", struct.pack("<d", a[1]))[0])
        else:
            values.append(int(a))
    return values


def golden_window(mod, plan):
    """The expected result window: the golden of every output buffer, each
    padded up to a 64 byte boundary with the sentinel, exactly as
    tools/host/gpgpu_host.py expects it."""
    golden = plan.get("golden")
    if golden is None:
        raise SystemExit("the benchmark has no golden")
    words = []
    for item in plan["outputs"]:
        name = item["name"]
        if name not in golden:
            raise SystemExit("no golden for output %s" % name)
        data = golden[name]
        nwords = item["nbytes"] // 4
        if len(data) != nwords:
            raise SystemExit("the golden for %s has %d words, the buffer holds %d"
                             % (name, len(data), nwords))
        words.extend(data)
        words.extend([mod.SENTINEL] * ((-nwords) % 16))
    return words


def build_synthetic(mod, bench_path, outdir, config, root):
    """Rebuild the prepared artefact layout without a kernel binary."""
    cfg = json.load(open(os.path.join(root, "configs", config + ".json")))
    num_warps = int(cfg["NUM_WARPS"])
    tpw = int(cfg["THREADS_PER_WARP"])
    num_cores = int(cfg["NUM_CORES"])

    bench = mod.load_bench(bench_path)
    plan = bench.build()

    cursor = mod.ADDR_ARENA
    addrs = {}
    flat = []
    for item in plan.get("inputs", []):
        name = item["name"]
        data = item["data"]
        nbytes = item.get("nbytes", len(data))
        if len(data) != nbytes or nbytes % 4:
            raise SystemExit("input %s is malformed" % name)
        addrs[name] = cursor
        flat.append((cursor, data))
        cursor = mod.align_up(cursor + nbytes, 64)

    out_first = cursor
    out_words = []
    for item in plan.get("outputs", []):
        name = item["name"]
        nbytes = item["nbytes"]
        if nbytes % 4:
            raise SystemExit("output %s is not a whole number of words" % name)
        addrs[name] = cursor
        if "data" in item:
            blob = item["data"]
            if len(blob) != nbytes:
                raise SystemExit("output %s: %d bytes of data for a %d byte buffer"
                                 % (name, len(blob), nbytes))
        else:
            blob = b"".join(struct.pack("<I", mod.SENTINEL) for _ in range(nbytes // 4))
        nxt = mod.align_up(cursor + nbytes, 64)
        blob = blob + b"".join(struct.pack("<I", mod.SENTINEL)
                               for _ in range((nxt - (cursor + nbytes)) // 4))
        flat.append((cursor, blob))
        out_words.append((name, cursor, nbytes // 4))
        cursor = nxt
    out_last = cursor
    if out_last > mod.ARENA_LIMIT:
        raise SystemExit("the buffers end at 0x%x, past the 0x%x flat window"
                         % (out_last, mod.ARENA_LIMIT))

    grid = tuple(plan.get("grid", (1, 1, 1)))
    block = tuple(plan.get("block", (32, 1, 1)))
    dyn_shared = int(plan.get("dyn_shared", 0))
    kernel_idx = int(plan.get("kernel_idx", 0))

    values = arg_values(mod, plan, addrs)
    kargs = mod.build_kargs(grid, block, values, len(values), dyn_shared,
                            kernel_idx=kernel_idx)
    flat.insert(0, (mod.ADDR_KARGS, kargs))

    # The same local memory sizing as tools/host/gpgpu_host.py: without a
    # translation unit there is no static __shared__ block, so only the
    # dynamic part counts.
    warps_per_group = (block[0] * block[1] * block[2] + tpw - 1) // tpw
    groups_per_core = max(1, num_warps // max(1, warps_per_group))
    lmem = groups_per_core * dyn_shared

    os.makedirs(outdir, exist_ok=True)
    mod.write_flat(os.path.join(outdir, "image.hex"), flat)

    # Placeholder program image: the sim backend executes no code, so this
    # only has to occupy the aperture so that the memory span check is
    # meaningful.  It is NOT a kernel.
    placeholder = b"".join(struct.pack("<I", 0) for _ in range(256))
    mod.write_sparse(os.path.join(outdir, "program.sparse"), 0x180000000, placeholder)
    mod.write_regions(os.path.join(outdir, "regions.map"), [])

    plusargs = [
        "+IMAGE=" + os.path.join(outdir, "image.hex"),
        "+ENTRY=0x%x" % 0x180000000,
        "+KARGS=0x%x" % mod.ADDR_KARGS,
        "+GRID_X=%d" % num_cores,
        "+GRID_Y=1",
        "+GRID_Z=1",
        "+BLOCK_X=%d" % block[0],
        "+BLOCK_Y=%d" % block[1],
        "+BLOCK_Z=%d" % block[2],
        "+LMEM=%d" % lmem,
        "+ENTRY_WARPS=1",
        "+DUMP_FILE=" + os.path.join(outdir, "out.rtl"),
        "+DUMP_ADDR=0x%x" % out_first,
        "+DUMP_BYTES=%d" % (out_last - out_first),
        "+DUMP2_FILE=" + os.path.join(outdir, "exit.rtl"),
        "+DUMP2_ADDR=0x%x" % mod.ADDR_EXIT,
        "+DUMP2_BYTES=4",
        "+MAX_CYCLES=%d" % int(plan.get("max_cycles", 4000000)),
    ]
    with open(os.path.join(outdir, "launch.args"), "w", encoding="ascii") as fh:
        fh.write("\n".join(plusargs) + "\n")

    facts = {
        "bench": os.path.basename(os.path.dirname(os.path.abspath(bench_path))),
        "synthetic": True,
        "note": "no kernel binary: the kernel image is a placeholder and the"
                " sim backend executes no code; only the CPU golden is real",
        "image_base": "0x%x" % 0x180000000,
        "image_bytes": len(placeholder),
        "cuda_grid": list(grid),
        "cuda_block": list(block),
        "hw_grid": [num_cores, 1, 1],
        "kargs_addr": "0x%x" % mod.ADDR_KARGS,
        "arena": "0x%x..0x%x" % (mod.ADDR_ARENA, out_last),
        "dump_addr": "0x%x" % out_first,
        "dump_bytes": out_last - out_first,
        "exit_mailbox": "0x%x" % mod.ADDR_EXIT,
        "lmem_bytes": lmem,
        "outputs": [{"name": n, "addr": "0x%x" % a, "words": w}
                    for n, a, w in out_words],
    }
    with open(os.path.join(outdir, "launch.json"), "w", encoding="utf-8") as fh:
        json.dump(facts, fh, indent=2, sort_keys=True)
        fh.write("\n")
    return facts


def validate_against_shared_tool(mod, bench_path, outdir, words):
    """Run tools/host/gpgpu_host.py's check with the golden substituted for
    the RTL dump: the shared tool has to agree that the words are its own CPU
    golden.  This is what keeps the two from drifting apart."""
    class Opt(object):
        pass

    opt = Opt()
    opt.outdir = outdir
    opt.bench = bench_path

    original = mod._read_words
    mod._read_words = lambda path: list(words)
    captured = io.StringIO()
    try:
        with contextlib.redirect_stdout(captured):
            try:
                mod.cmd_check(opt)
            except SystemExit as exc:
                pass
    finally:
        mod._read_words = original

    text = captured.getvalue()
    if "match the CPU golden" not in text or "OK" not in text:
        raise SystemExit("the golden does not agree with tools/host/gpgpu_host.py:"
                         "\n" + text)
    for line in text.splitlines():
        if "match the CPU golden" in line:
            print("golden check: %s" % line.strip())


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--bench", required=True, help="path to the benchmark bench.py")
    ap.add_argument("--outdir", required=True, help="artefact directory to write")
    ap.add_argument("--repo-root", default=None)
    ap.add_argument("--config", default="minimal")
    ap.add_argument("--elf", default=None, help="kernel ELF (real artefacts)")
    ap.add_argument("--vxbin", default=None, help="kernel vxbin (real artefacts)")
    ap.add_argument("--build-dir", default=None,
                    help="translation unit directory (real artefacts)")
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE",
                    help="override a module level constant of the benchmark,"
                         " e.g. --set N_ELEMENTS=256 (the problem size)")
    ap.add_argument("--max-arena-bytes", type=int, default=0,
                    help="capacity budget for the arena; the helper fails"
                         " loudly when the buffers do not fit into it")
    args = ap.parse_args()

    root = repo_root(args.repo_root)
    mod = load_host_tool(root)

    # The problem size is a module level constant of the benchmark (N_ELEMENTS,
    # N, ...).  Overriding it here keeps the benchmark sources untouched and
    # makes a reduced problem size a command line option.
    overrides = [parse_override(s) for s in args.set]
    if overrides:
        original_load_bench = mod.load_bench

        def load_bench_with_overrides(path):
            module = original_load_bench(path)
            for name, value in overrides:
                if not hasattr(module, name):
                    raise SystemExit("the benchmark module %s has no constant"
                                     " %r" % (path, name))
                setattr(module, name, value)
            return module

        mod.load_bench = load_bench_with_overrides
        print("problem size overrides: %s"
              ", ".join("%s=%s" % (n, v) for n, v in overrides))

    bench_path = os.path.abspath(args.bench)
    outdir = os.path.abspath(args.outdir)
    os.makedirs(outdir, exist_ok=True)

    real = bool(args.elf and args.vxbin)
    if real:
        class Opt(object):
            pass

        opt = Opt()
        opt.bench = bench_path
        opt.outdir = outdir
        opt.build_dir = args.build_dir or outdir
        opt.config = args.config
        opt.elf = args.elf
        opt.vxbin = args.vxbin
        opt.max_cycles = 4000000
        mod.cmd_prepare(opt)
        facts = json.load(open(os.path.join(outdir, "launch.json")))
    else:
        facts = build_synthetic(mod, bench_path, outdir, args.config, root)

    bench = mod.load_bench(bench_path)
    plan = bench.build()

    arena = facts.get("arena", "")
    arena_end = 0
    if ".." in arena:
        arena_end = int(arena.split("..")[1], 0)
    arena_bytes = arena_end - mod.ADDR_ARENA if arena_end else 0
    if args.max_arena_bytes and arena_bytes > args.max_arena_bytes:
        raise SystemExit("the buffers need %d bytes of arena (they end at"
                         " 0x%x) but the budget is %d bytes: reduce the"
                         " problem size (see --set)"
                         % (arena_bytes, arena_end, args.max_arena_bytes))

    words = golden_window(mod, plan)
    validate_against_shared_tool(mod, bench_path, outdir, words)

    golden_path = os.path.join(outdir, "golden.hex")
    with open(golden_path, "w", encoding="ascii") as fh:
        for w in words:
            fh.write("%08x\n" % w)

    print("artefacts  : %s (%s)" % (outdir, "real kernel binary" if real
                                    else "synthetic, no kernel binary"))
    print("golden     : %s (%d words)" % (golden_path, len(words)))
    print("result win : %s .. %s" % (facts.get("dump_addr"),
                                     facts.get("dump_bytes")))
    print("arena       : %s (%d bytes, aperture 0 must cover it)"
          % (arena, arena_bytes))
    return 0


if __name__ == "__main__":
    sys.exit(main())
