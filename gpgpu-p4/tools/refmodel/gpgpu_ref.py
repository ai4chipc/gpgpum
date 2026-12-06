#!/usr/bin/env python3
"""Functional reference model for the independent GPGPU.

This is an independent, instruction-accurate interpreter of the ISA described
in spec/isa.md and spec/abi.md. It exists to provide *expected* results for
differential verification against the SystemVerilog RTL: the same memory image
and the same launch parameters are fed to both, and the resulting memory
windows are compared word by word.

It is deliberately written from the specification, not from the RTL. Where the
RTL deviates from the specification, this model follows the specification and
the differential check is expected to fail -- that is the point.

Model
-----
* 32 logical threads per warp, executed together, one instruction at a time.
* Warps of a CTA are scheduled round-robin; a blocked warp (barrier / wsync /
  wspawn-join) is skipped.
* One CTA runs at a time, matching the rev-1 command processor.
* Divergence uses the split/join stack of spec/isa.md 4.3-4.5.

Not covered (raises RefModelError if encountered):
* vx_wgather and vx_tex (opcode 0x2B)

Floating point is delegated to tools/refmodel/fpu_ref.py, which is an exact
IEEE-754 model built on rational arithmetic with a single rounding step. It is
the same model the standalone FPU testbench is checked against, so the core-level
differential test and the unit-level test share one reference.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import fpu_ref  # noqa: E402

XLEN = 64
MASK64 = (1 << 64) - 1
MASK32 = (1 << 32) - 1
THREADS_PER_WARP = 32
NUM_WARPS = 4
NUM_CORES = 1
NUM_BARRIERS = 4
SHARED_MEMORY_SIZE = 16384
# rtl/core/gpu_thread_state.sv raises ERR_DIVSTACK when the per-warp stack
# pointer reaches DIV_DEPTH, so the model must use the configured depth and
# not a constant of its own.
DIVERGENCE_STACK_DEPTH = 8
MAX_DIV_DEPTH = 0
LOCAL_MEM_BASE = 0x1FFFF0000
SMEM_BANKS = 4
LMEM_GRAN = 4 * SMEM_BANKS

# The model runs one CTA at a time.  That is equivalent to running the CTAs of
# a grid in parallel on several cores only for a kernel whose CTAs do not race
# on shared memory, which is the case for every test in this project.  A kernel
# with a genuine cross-CTA data race has no single reference answer, so the
# sequential order is the defined one.

# CSR addresses (spec/isa.md section 3)
CSR_FFLAGS = 0x001
CSR_FRM = 0x002
CSR_FCSR = 0x003
CSR_SATP = 0x180
CSR_MSTATUS = 0x300
CSR_MISA = 0x301
CSR_MEDELEG = 0x302
CSR_MIDELEG = 0x303
CSR_MIE = 0x304
CSR_MTVEC = 0x305
CSR_MSCRATCH = 0x340
CSR_MEPC = 0x341
CSR_MCAUSE = 0x342
CSR_MTVAL = 0x343
CSR_PMPCFG0 = 0x3A0
CSR_PMPADDR0 = 0x3B0
CSR_MNSTATUS = 0x744
CSR_MCYCLE = 0xB00
CSR_MCYCLE_H = 0xB80
CSR_MINSTRET = 0xB02
CSR_MINSTRET_H = 0xB82
CSR_MVENDORID = 0xF11
CSR_MARCHID = 0xF12
CSR_MIMPID = 0xF13
CSR_MHARTID = 0xF14
CSR_THREAD_ID = 0xCC0
CSR_WARP_ID = 0xCC1
CSR_CORE_ID = 0xCC2
CSR_ACTIVE_WARPS = 0xCC3
CSR_ACTIVE_THREADS = 0xCC4
CSR_CTA_ID = 0xCD0
CSR_CTA_RANK = 0xCD1
CSR_CTA_SIZE = 0xCD2
CSR_CTA_TID_X = 0xCD3
CSR_CTA_TID_Y = 0xCD4
CSR_CTA_TID_Z = 0xCD5
CSR_CTA_BID_X = 0xCD6
CSR_CTA_BID_Y = 0xCD7
CSR_CTA_BID_Z = 0xCD8
CSR_CTA_BDIM_X = 0xCD9
CSR_CTA_BDIM_Y = 0xCDA
CSR_CTA_BDIM_Z = 0xCDB
CSR_CTA_GDIM_X = 0xCDC
CSR_CTA_GDIM_Y = 0xCDD
CSR_CTA_GDIM_Z = 0xCDE
CSR_CTA_LMEM_ADDR = 0xCDF
CSR_CTA_CLUSTER = 0xCE0
CSR_CTA_ENTRY = 0xCE1
CSR_NUM_THREADS = 0xFC0
CSR_NUM_WARPS = 0xFC1
CSR_NUM_CORES = 0xFC2
CSR_LOCAL_MEM_BASE = 0xFC3
CSR_NUM_BARRIERS = 0xFC4


class RefModelError(Exception):
    pass


def s64(v):
    v &= MASK64
    return v - (1 << 64) if (v >> 63) else v


def s32(v):
    v &= MASK32
    return v - (1 << 32) if (v >> 31) else v


def sext(v, bits):
    v &= (1 << bits) - 1
    if v >> (bits - 1):
        v -= 1 << bits
    return v & MASK64


class Memory:
    """Byte-addressable main memory plus the CTA local-memory aperture."""

    def __init__(self):
        self.mem = {}
        self.smem = bytearray(SHARED_MEMORY_SIZE)

    def load_image(self, path):
        index = 0
        with open(path, "r", encoding="ascii") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                if line.startswith("@"):
                    index = int(line[1:], 16)
                    continue
                self.mem[index * 4] = int(line, 16) & 0xFF
                self.mem[index * 4 + 1] = (int(line, 16) >> 8) & 0xFF
                self.mem[index * 4 + 2] = (int(line, 16) >> 16) & 0xFF
                self.mem[index * 4 + 3] = (int(line, 16) >> 24) & 0xFF
                index += 1

    def load_sparse(self, path):
        """Load a sparse image: one "<64-bit addr hex> <32-bit word hex>" record
        per line, absolute addresses, matching the testbench loader."""
        with open(path, "r", encoding="ascii") as f:
            for line in f:
                line = line.strip()
                if not line:
                    continue
                a, d = line.split()
                a = int(a, 16)
                d = int(d, 16)
                for i in range(4):
                    self.mem[a + i] = (d >> (8 * i)) & 0xFF

    def _is_local(self, addr, lmem_base):
        return lmem_base <= addr < lmem_base + SHARED_MEMORY_SIZE

    def read(self, addr, size, lmem_base):
        if self._is_local(addr, lmem_base):
            off = addr - lmem_base
            return int.from_bytes(self.smem[off:off + size], "little")
        val = 0
        for i in range(size):
            val |= self.mem.get(addr + i, 0) << (8 * i)
        return val

    def write(self, addr, size, value, lmem_base):
        if self._is_local(addr, lmem_base):
            off = addr - lmem_base
            self.smem[off:off + size] = (value & ((1 << (8 * size)) - 1)).to_bytes(size, "little")
            return
        for i in range(size):
            self.mem[addr + i] = (value >> (8 * i)) & 0xFF

    def word32(self, addr):
        return self.read(addr, 4, 0)


class Warp:
    def __init__(self, index):
        self.index = index
        self.active = False
        self.waiting = False
        self.pc = 0
        self.mask = 0
        self.pred = 0
        self.cta_id = 0
        self.cta_rank = 0
        self.cta_size = 0
        self.regs = [[0] * 32 for _ in range(THREADS_PER_WARP)]
        # the floating-point register file is separate from the integer one,
        # and f0 is an ordinary writable register
        self.fregs = [[0] * 32 for _ in range(THREADS_PER_WARP)]
        self.stack = []          # entries: [M, A, pc, phase]
        self.mscratch = 0
        # one LR/SC reservation per lane: (address, write epoch) or None.  A
        # single slot per warp cannot express a warp-wide SC, where the first
        # lane to succeed has to make the rest of the instruction fail.
        self.resv = [None] * THREADS_PER_WARP
        self.bar_wait = None     # (barrier_id, phase) while blocked on wait


class Model:
    def __init__(self, mem, entry, kargs, grid, block, lmem_size, entry_warps=0):
        self.mem = mem
        self.entry = entry
        self.kargs = kargs
        self.gx, self.gy, self.gz = grid
        self.bx, self.by, self.bz = block
        self.lmem_size = ((lmem_size + LMEM_GRAN - 1) // LMEM_GRAN) * LMEM_GRAN
        self.warps = [Warp(i) for i in range(NUM_WARPS)]
        self.cta = {}
        self.block_size = self.bx * self.by * self.bz
        self.num_warps = (self.block_size + 31) // 32
        # Warps the CTA enters with.  0 keeps the KMU behaviour of one warp per
        # 32 threads of the block, all starting at the entry PC.  A program
        # built without KMU_ENABLE (vx_start.S is compiled that way by
        # scripts/gpgpu-cc) enters on warp 0 alone and brings the other warps
        # up itself with vx_wspawn, so pre-activating them would make that
        # vx_wspawn land on an occupied slot.  This mirrors DCR_ENTRY_WARPS in
        # rtl/control/gpu_cta_dispatch.sv.
        self.entry_warps = entry_warps if entry_warps else self.num_warps
        self.entry_warps = min(self.entry_warps, NUM_WARPS)
        self.mcycle = 0
        self.minstret = 0
        self.core_id = 0
        # Every write to memory bumps this, which invalidates every LR
        # reservation taken before it: an SC succeeds only when no write landed
        # between its LR and itself, and a reservation is per lane so that the
        # first lane of a warp-wide SC to succeed makes the others fail.
        self.write_epoch = 0
        # barrier state
        self.b_arr = [0] * NUM_BARRIERS
        self.b_valid = [False] * NUM_BARRIERS
        self.b_cta = [None] * NUM_BARRIERS
        self.b_cnt = [0] * NUM_BARRIERS
        self.b_phase = [0] * NUM_BARRIERS
        self.b_wait = [set() for _ in range(NUM_BARRIERS)]
        self.b_wphase = [0] * NUM_BARRIERS
        # a barrier id is reused for every round, so a generation counter keeps
        # a warp that is still parked on the previous round from being held by
        # the next one
        self.b_gen = [0] * NUM_BARRIERS
        # fcsr is per warp: the rounding mode and the accrued exception
        # flags belong to the warp that executed the instruction
        self.fcsr = [0] * NUM_WARPS
        self.satp = 0
        self.mie = 0
        self.mtvec = 0
        self.mepc = 0
        self.mcause = 0
        self.mtval = 0
        self.cta_done = 0

    # ---- CTA setup ------------------------------------------------------
    def start_cta(self, cta_idx):
        bid_x = cta_idx % self.gx if self.gx else 0
        bid_y = (cta_idx // self.gx) % self.gy if (self.gx and self.gy) else 0
        bid_z = (cta_idx // (self.gx * self.gy)) if (self.gx and self.gy) else 0
        self.core_id = cta_idx % NUM_CORES if NUM_CORES else 0
        lmem_base = LOCAL_MEM_BASE + cta_idx * self.lmem_size
        self.cta = {
            "bid_x": bid_x, "bid_y": bid_y, "bid_z": bid_z,
            "bdim_x": self.bx, "bdim_y": self.by, "bdim_z": self.bz,
            "gdim_x": self.gx, "gdim_y": self.gy, "gdim_z": self.gz,
            "lmem_base": lmem_base,
            "kernel_entry": self.entry,
            "kargs_ptr": self.kargs,
            "cta_id": cta_idx,
        }
        for i in range(self.entry_warps):
            w = self.warps[i]
            threads = self.block_size - i * 32
            if threads >= 32:
                mask = 0xFFFFFFFF
            elif threads > 0:
                mask = (1 << threads) - 1
            else:
                mask = 0
            w.active = True
            w.waiting = False
            w.pc = self.entry
            w.mask = mask
            w.pred = 0xFFFFFFFF
            w.stack = []
            w.cta_id = cta_idx
            w.cta_rank = i
            w.cta_size = self.num_warps
            w.mscratch = self.kargs
            w.regs = [[0] * 32 for _ in range(THREADS_PER_WARP)]
            w.fregs = [[0] * 32 for _ in range(THREADS_PER_WARP)]
            w.resv = [None] * THREADS_PER_WARP
            w.bar_wait = None
        for i in range(self.entry_warps, NUM_WARPS):
            self.warps[i].active = False

    # ---- helpers -------------------------------------------------------
    def active_mask_of(self):
        m = 0
        for w in self.warps:
            if w.active:
                m |= 1 << w.index
        return m

    def lowest_active(self, warp):
        for t in range(THREADS_PER_WARP):
            if warp.mask >> t & 1:
                return t
        return 0

    def lin_tid(self, warp, t):
        return warp.cta_rank * THREADS_PER_WARP + t

    def csr_read(self, warp, addr, t):
        c = self.cta
        lin = self.lin_tid(warp, t)
        bx, by, bz = c["bdim_x"], c["bdim_y"], c["bdim_z"]
        if addr == CSR_FFLAGS:
            return self.fcsr[warp.index] & 0x1F
        if addr == CSR_FRM:
            return (self.fcsr[warp.index] >> 5) & 0x7
        if addr == CSR_FCSR:
            return self.fcsr[warp.index]
        if addr == CSR_SATP:
            return self.satp
        if addr in (CSR_MSTATUS, CSR_MISA, CSR_MEDELEG, CSR_MIDELEG,
                    CSR_PMPCFG0, CSR_PMPADDR0, CSR_MNSTATUS,
                    CSR_MVENDORID, CSR_MARCHID, CSR_MIMPID):
            return 0
        if addr == CSR_MIE:
            return self.mie
        if addr == CSR_MTVEC:
            return self.mtvec
        if addr == CSR_MSCRATCH:
            return warp.mscratch
        if addr == CSR_MEPC:
            return self.mepc
        if addr == CSR_MCAUSE:
            return self.mcause
        if addr == CSR_MTVAL:
            return self.mtval
        if addr == CSR_MCYCLE:
            return self.mcycle
        if addr == CSR_MCYCLE_H:
            return (self.mcycle >> 32) & MASK32
        if addr == CSR_MINSTRET:
            return self.minstret
        if addr == CSR_MINSTRET_H:
            return (self.minstret >> 32) & MASK32
        # mhartid and VX_CSR_THREAD_ID are warp-local: the pinned software
        # derives block indices from them, so they must stay inside [0,32)
        if addr == CSR_MHARTID:
            return warp.index * THREADS_PER_WARP + t
        if addr == CSR_THREAD_ID:
            return t
        if addr == CSR_WARP_ID:
            return warp.index
        if addr == CSR_CORE_ID:
            # hardware dispatches CTA i to core i for a grid that fits the
            # cores, and vx_spawn_threads picks a disjoint group subset from
            # the core id, so the sequential replay has to do the same
            return self.core_id
        if addr == CSR_ACTIVE_WARPS:
            return self.active_mask_of()
        if addr == CSR_ACTIVE_THREADS:
            return warp.mask
        if addr == CSR_NUM_THREADS:
            return THREADS_PER_WARP
        if addr == CSR_NUM_WARPS:
            return NUM_WARPS
        if addr == CSR_NUM_CORES:
            return NUM_CORES
        if addr in (CSR_LOCAL_MEM_BASE, CSR_CTA_LMEM_ADDR):
            return c["lmem_base"]
        if addr == CSR_NUM_BARRIERS:
            return NUM_BARRIERS
        if addr == CSR_CTA_ID:
            return c["cta_id"]
        if addr == CSR_CTA_RANK:
            return warp.cta_rank
        if addr == CSR_CTA_SIZE:
            return warp.cta_size
        if addr == CSR_CTA_TID_X:
            return (lin % bx) if bx else 0
        if addr == CSR_CTA_TID_Y:
            return ((lin // bx) % by) if (bx and by) else 0
        if addr == CSR_CTA_TID_Z:
            return (lin // (bx * by)) if (bx and by) else 0
        if addr == CSR_CTA_BID_X:
            return c["bid_x"]
        if addr == CSR_CTA_BID_Y:
            return c["bid_y"]
        if addr == CSR_CTA_BID_Z:
            return c["bid_z"]
        if addr == CSR_CTA_BDIM_X:
            return c["bdim_x"]
        if addr == CSR_CTA_BDIM_Y:
            return c["bdim_y"]
        if addr == CSR_CTA_BDIM_Z:
            return c["bdim_z"]
        if addr == CSR_CTA_GDIM_X:
            return c["gdim_x"]
        if addr == CSR_CTA_GDIM_Y:
            return c["gdim_y"]
        if addr == CSR_CTA_GDIM_Z:
            return c["gdim_z"]
        if addr == CSR_CTA_CLUSTER:
            return 1
        if addr == CSR_CTA_ENTRY:
            return c["kernel_entry"]
        return 0

    def csr_write(self, warp, addr, value):
        if addr == CSR_FFLAGS:
            f = self.fcsr[warp.index]
            self.fcsr[warp.index] = (f & ~0x1F) | (value & 0x1F)
        elif addr == CSR_FRM:
            f = self.fcsr[warp.index]
            self.fcsr[warp.index] = (f & ~0xE0) | ((value & 0x7) << 5)
        elif addr == CSR_FCSR:
            self.fcsr[warp.index] = value & 0xFF
        elif addr == CSR_SATP:
            self.satp = value & MASK64
        elif addr == CSR_MIE:
            self.mie = value & MASK64
        elif addr == CSR_MTVEC:
            self.mtvec = value & MASK64
        elif addr == CSR_MSCRATCH:
            warp.mscratch = value & MASK64
        elif addr == CSR_MEPC:
            self.mepc = value & MASK64
        elif addr == CSR_MCAUSE:
            self.mcause = value & MASK64
        elif addr == CSR_MTVAL:
            self.mtval = value & MASK64

    # ---- execution -----------------------------------------------------
    def step(self, warp):
        instr = self.mem.word32(warp.pc)
        pc = warp.pc
        opcode = instr & 0x7F
        rd = (instr >> 7) & 0x1F
        funct3 = (instr >> 12) & 0x7
        rs1 = (instr >> 15) & 0x1F
        rs2 = (instr >> 20) & 0x1F
        funct7 = (instr >> 25) & 0x7F
        funct5 = (instr >> 27) & 0x1F
        rs3 = (instr >> 27) & 0x1F

        imm_i = sext(instr >> 20, 12)
        imm_s = sext(((instr >> 25) << 5) | ((instr >> 7) & 0x1F), 12)
        imm_b = sext((((instr >> 31) & 1) << 12) | (((instr >> 7) & 1) << 11) |
                     (((instr >> 25) & 0x3F) << 5) | (((instr >> 8) & 0xF) << 1), 13)
        imm_u = sext(instr & 0xFFFFF000, 32)
        imm_j = sext((((instr >> 31) & 1) << 20) | (((instr >> 12) & 0xFF) << 12) |
                     (((instr >> 20) & 1) << 11) | (((instr >> 21) & 0x3FF) << 1), 21)

        next_pc = (pc + 4) & MASK64

        # ---------------- warp control (CUSTOM0) ------------------------
        if opcode == 0x0B and funct7 == 0:
            return self.warp_ctrl(warp, instr, pc, funct3, rd, rs1, rs2, next_pc)

        if opcode == 0x0B and funct7 == 1:
            return self.vote(warp, instr, pc, funct3, rd, rs1, rs2, next_pc)

        if opcode == 0x2B:
            raise RefModelError("vx_wgather / vx_tex is not covered by the reference model")

        if opcode == 0x53 or opcode in (0x43, 0x47, 0x4B, 0x4F):
            return self.fp_exec(warp, instr, pc, opcode, rd, funct3,
                                rs1, rs2, rs3, next_pc)

        # ---------------- per-thread execution --------------------------
        results = {}
        fresults = {}
        taken = {}
        mem_effects = []

        for t in range(THREADS_PER_WARP):
            if not (warp.mask >> t & 1):
                continue
            r = warp.regs[t]
            v1 = r[rs1]
            v2 = r[rs2]
            res = None
            dest = rd
            dest_fp = False

            if opcode == 0x37:                      # LUI
                res = imm_u
            elif opcode == 0x17:                    # AUIPC
                res = (pc + imm_u) & MASK64
            elif opcode == 0x6F:                    # JAL
                res = (pc + 4) & MASK64
                taken[t] = (pc + imm_j) & MASK64
            elif opcode == 0x67:                    # JALR
                res = (pc + 4) & MASK64
                taken[t] = ((v1 + imm_i) & ~1) & MASK64
            elif opcode == 0x63:                    # branches
                if funct3 == 0:
                    cond = s64(v1) == s64(v2)
                elif funct3 == 1:
                    cond = s64(v1) != s64(v2)
                elif funct3 == 4:
                    cond = s64(v1) < s64(v2)
                elif funct3 == 5:
                    cond = s64(v1) >= s64(v2)
                elif funct3 == 6:
                    cond = (v1 & MASK64) < (v2 & MASK64)
                elif funct3 == 7:
                    cond = (v1 & MASK64) >= (v2 & MASK64)
                else:
                    raise RefModelError("illegal branch funct3=%d" % funct3)
                taken[t] = (pc + imm_b) & MASK64 if cond else next_pc
            elif opcode == 0x03:                    # loads
                addr = (v1 + imm_i) & MASK64
                size = {0: 1, 1: 2, 2: 4, 3: 8, 4: 1, 5: 2, 6: 4}.get(funct3)
                if size is None:
                    raise RefModelError("illegal load funct3=%d" % funct3)
                raw = self.mem.read(addr, size, self.cta["lmem_base"])
                if funct3 in (0, 1, 2):
                    res = sext(raw, size * 8)
                else:
                    res = raw
            elif opcode == 0x07:                    # FP loads
                addr = (v1 + imm_i) & MASK64
                if funct3 == 2:
                    # FLW NaN-boxes the 32-bit word into the 64-bit register
                    res = 0xFFFFFFFF00000000 | self.mem.read(addr, 4, self.cta["lmem_base"])
                    dest_fp = True
                elif funct3 == 3:
                    res = self.mem.read(addr, 8, self.cta["lmem_base"])
                    dest_fp = True
                else:
                    raise RefModelError("illegal FP load funct3=%d" % funct3)
            elif opcode == 0x27:                    # FP stores
                addr = (v1 + imm_s) & MASK64
                if funct3 == 2:
                    mem_effects.append((addr, 4, warp.fregs[t][rs2] & 0xFFFFFFFF))
                elif funct3 == 3:
                    mem_effects.append((addr, 8, warp.fregs[t][rs2]))
                else:
                    raise RefModelError("illegal FP store funct3=%d" % funct3)
            elif opcode == 0x23:                    # stores
                addr = (v1 + imm_s) & MASK64
                size = {0: 1, 1: 2, 2: 4, 3: 8}.get(funct3)
                if size is None:
                    raise RefModelError("illegal store funct3=%d" % funct3)
                mem_effects.append((addr, size, v2))
            elif opcode == 0x13:                    # OP-IMM
                res = self.alu_imm(funct3, funct7, v1, imm_i, instr)
            elif opcode == 0x1B:                    # OP-IMM-32
                res = self.alu_imm32(funct3, funct7, v1, imm_i, instr)
            elif opcode == 0x33:                    # OP
                res = self.alu_op(funct3, funct7, v1, v2)
            elif opcode == 0x3B:                    # OP-32
                res = self.alu_op32(funct3, funct7, v1, v2)
            elif opcode == 0x0F:                    # FENCE
                res = None
            elif opcode == 0x2F:                    # AMO
                # applied inside amo(): a deferred effect would let every lane
                # read the same old value and lose all but the last update
                res = self.amo(warp, t, instr, funct3, funct5, rd, rs1, rs2)
            elif opcode == 0x73:                    # SYSTEM / CSR
                if funct3 == 0:
                    raise RefModelError("ecall/ebreak are not implemented")
                addr_csr = (instr >> 20) & 0xFFF
                src = (rs1 & 0x1F) if (funct3 & 0x3) == 0x3 else v1
                old = self.csr_read(warp, addr_csr, t)
                if funct3 in (1, 5):
                    self.csr_write(warp, addr_csr, src)
                    new = src
                elif funct3 in (2, 6):
                    new = old | src
                    self.csr_write(warp, addr_csr, new)
                elif funct3 in (3, 7):
                    new = old & ~src & MASK64
                    self.csr_write(warp, addr_csr, new)
                else:
                    raise RefModelError("illegal CSR funct3=%d" % funct3)
                res = old
            else:
                raise RefModelError("illegal opcode 0x%02x at pc=0x%08x" % (opcode, pc))

            if res is not None:
                if dest_fp:
                    fresults[t] = res & MASK64
                elif dest != 0:
                    results[t] = res & MASK64

        for addr, size, value in mem_effects:
            self.mem.write(addr, size, value, self.cta["lmem_base"])
        if mem_effects:
            self.write_epoch += 1

        for t, value in results.items():
            warp.regs[t][rd] = value

        for t, value in fresults.items():
            warp.fregs[t][rd] = value

        # control flow must be uniform across the active threads
        if taken:
            targets = set(taken.values())
            if len(targets) > 1:
                raise RefModelError(
                    "divergent control flow at pc=0x%08x (instr=0x%08x); "
                    "the program must use vx_split/vx_join" % (pc, instr))
            next_pc = targets.pop()

        warp.pc = next_pc
        self.minstret += 1
        return True

    # ---- floating point -------------------------------------------------
    # opcode -> operation number of tools/refmodel/fpu_ref.py, which uses the same
    # numbering as FPU_* in rtl/common/gpu_pkg.sv
    FP_OP = {
        0x43: 5,    # fmadd:  a*b+c
        0x47: 6,    # fmsub:  a*b-c
        0x4B: 7,    # fnmsub: -(a*b)+c
        0x4F: 8,    # fnmadd: -(a*b)-c
    }

    def fp_exec(self, warp, instr, pc, opcode, rd, funct3, rs1, rs2, rs3, next_pc):
        fmt = (instr >> 25) & 0x3
        funct5 = (instr >> 27) & 0x1F
        if fmt not in (0, 1):
            raise RefModelError("reserved floating-point format %d at pc=0x%x" % (fmt, pc))
        dbl = (fmt == 1)

        op = None
        rd_int = False
        src_int = [False, False, False]

        if opcode in self.FP_OP:
            op = self.FP_OP[opcode]
        elif funct5 == 0b00000:
            op = 0
        elif funct5 == 0b00001:
            op = 1
        elif funct5 == 0b00010:
            op = 2
        elif funct5 == 0b00011:
            op = 3
        elif funct5 == 0b01011:
            if rs2 != 0:
                raise RefModelError("fsqrt with a non-zero rs2 field at pc=0x%x" % pc)
            op = 4
        elif funct5 == 0b00100:
            op = {0: 9, 1: 10, 2: 11}.get(funct3)
        elif funct5 == 0b00101:
            op = {0: 12, 1: 13}.get(funct3)
        elif funct5 == 0b10100:
            rd_int = True
            op = {2: 14, 1: 15, 0: 16}.get(funct3)
        elif funct5 == 0b01000:
            if fmt == 0:
                if rs2 != 1:
                    raise RefModelError("fcvt.s.d requires rs2=1 at pc=0x%x" % pc)
                op = 25
            else:
                if rs2 != 0:
                    raise RefModelError("fcvt.d.s requires rs2=0 at pc=0x%x" % pc)
                op = 26
        elif funct5 == 0b11000:
            rd_int = True
            if rs2 > 3:
                raise RefModelError("reserved fcvt integer width %d at pc=0x%x" % (rs2, pc))
            op = 21 + rs2
        elif funct5 == 0b11010:
            src_int[0] = True
            if rs2 > 3:
                raise RefModelError("reserved fcvt integer width %d at pc=0x%x" % (rs2, pc))
            op = 17 + rs2
        elif funct5 == 0b11100:
            rd_int = True
            if rs2 != 0:
                raise RefModelError("fmv.x.w / fclass with a non-zero rs2 field at pc=0x%x" % pc)
            op = {0: 27, 1: 29}.get(funct3)
        elif funct5 == 0b11110:
            src_int[0] = True
            if funct3 != 0 or rs2 != 0:
                raise RefModelError("malformed fmv.w.x encoding at pc=0x%x" % pc)
            op = 28
        if op is None:
            raise RefModelError("illegal floating-point instruction 0x%08x at pc=0x%x"
                                % (instr, pc))

        # Only these operations carry a rounding-mode field in funct3; for the
        # others funct3 selects the operation and the mode is irrelevant.
        uses_rm = op in (0, 1, 2, 3, 4, 5, 6, 7, 8,
                         17, 18, 19, 20, 21, 22, 23, 24, 25, 26)
        if uses_rm:
            if funct3 in (5, 6):
                raise RefModelError("reserved rounding mode %d at pc=0x%x" % (funct3, pc))
            rm = ((self.fcsr[warp.index] >> 5) & 0x7) if funct3 == 7 else funct3
        else:
            rm = 0

        flags = 0
        for t in range(THREADS_PER_WARP):
            if not (warp.mask >> t & 1):
                continue
            ri = warp.regs[t]
            rf = warp.fregs[t]
            a = (ri if src_int[0] else rf)[rs1]
            b = (ri if src_int[1] else rf)[rs2]
            c = (ri if src_int[2] else rf)[rs3]
            res, fl = fpu_ref.fpu_op(op, dbl, rm, a, b, c)
            flags |= fl
            if rd_int:
                if rd != 0:
                    ri[rd] = res & MASK64
            else:
                rf[rd] = res & MASK64

        self.fcsr[warp.index] |= flags & 0x1F
        warp.pc = next_pc
        self.minstret += 1
        return True
    # ---- ALU helpers ---------------------------------------------------
    def alu_imm(self, funct3, funct7, v1, imm, instr):
        shamt = (instr >> 20) & 0x3F
        if funct3 == 0:
            return (v1 + imm) & MASK64
        if funct3 == 2:
            return 1 if s64(v1) < s64(imm) else 0
        if funct3 == 3:
            return 1 if (v1 & MASK64) < (imm & MASK64) else 0
        if funct3 == 4:
            return v1 ^ imm
        if funct3 == 6:
            return v1 | imm
        if funct3 == 7:
            return v1 & imm
        if funct3 == 1:
            # RV64: funct7[0] carries shamt[5], so funct7[6:1] must be zero
            if (funct7 >> 1) != 0:
                raise RefModelError("illegal SLLI funct7=0x%02x" % funct7)
            return (v1 << shamt) & MASK64
        if funct3 == 5:
            if (funct7 >> 1) == 0:
                return (v1 & MASK64) >> shamt
            if (funct7 >> 1) == 0x10:
                return (s64(v1) >> shamt) & MASK64
            raise RefModelError("illegal shift funct7=0x%02x" % funct7)
        raise RefModelError("illegal OP-IMM funct3=%d" % funct3)

    def alu_imm32(self, funct3, funct7, v1, imm, instr):
        shamt = (instr >> 20) & 0x1F
        if funct3 == 0:
            return sext((v1 + imm) & MASK32, 32)
        if funct3 == 1:
            return sext((v1 << shamt) & MASK32, 32)
        if funct3 == 5:
            if funct7 == 0:
                return sext(((v1 & MASK32) >> shamt) & MASK32, 32)
            if funct7 == 0x20:
                return sext((s32(v1) >> shamt) & MASK32, 32)
        raise RefModelError("illegal OP-IMM-32 funct3=%d" % funct3)

    def alu_op(self, funct3, funct7, v1, v2):
        if funct7 == 1:                              # M extension
            return self.mul_div(funct3, v1, v2, 64)
        if funct7 == 7:                              # Zicond
            if funct3 == 5:
                return 0 if v2 == 0 else v1
            if funct3 == 7:
                return v1 if v2 == 0 else 0
            raise RefModelError("illegal Zicond funct3=%d" % funct3)
        if funct3 == 0:
            if funct7 == 0:
                return (v1 + v2) & MASK64
            if funct7 == 0x20:
                return (v1 - v2) & MASK64
        elif funct3 == 1 and funct7 == 0:
            return (v1 << (v2 & 0x3F)) & MASK64
        elif funct3 == 2 and funct7 == 0:
            return 1 if s64(v1) < s64(v2) else 0
        elif funct3 == 3 and funct7 == 0:
            return 1 if (v1 & MASK64) < (v2 & MASK64) else 0
        elif funct3 == 4 and funct7 == 0:
            return v1 ^ v2
        elif funct3 == 5:
            if funct7 == 0:
                return (v1 & MASK64) >> (v2 & 0x3F)
            if funct7 == 0x20:
                return (s64(v1) >> (v2 & 0x3F)) & MASK64
        elif funct3 == 6 and funct7 == 0:
            return v1 | v2
        elif funct3 == 7 and funct7 == 0:
            return v1 & v2
        raise RefModelError("illegal OP funct3=%d funct7=0x%02x" % (funct3, funct7))

    def alu_op32(self, funct3, funct7, v1, v2):
        if funct7 == 1:
            return self.mul_div(funct3, v1, v2, 32)
        if funct7 == 7:
            if funct3 == 5:
                return 0 if (v2 & MASK32) == 0 else sext(v1 & MASK32, 32)
            if funct3 == 7:
                return sext(v1 & MASK32, 32) if (v2 & MASK32) == 0 else 0
            raise RefModelError("illegal Zicond-32 funct3=%d" % funct3)
        if funct3 == 0:
            if funct7 == 0:
                return sext((v1 + v2) & MASK32, 32)
            if funct7 == 0x20:
                return sext((v1 - v2) & MASK32, 32)
        elif funct3 == 1 and funct7 == 0:
            return sext((v1 << (v2 & 0x1F)) & MASK32, 32)
        elif funct3 == 5:
            if funct7 == 0:
                return sext(((v1 & MASK32) >> (v2 & 0x1F)) & MASK32, 32)
            if funct7 == 0x20:
                return sext((s32(v1) >> (v2 & 0x1F)) & MASK32, 32)
        raise RefModelError("illegal OP-32 funct3=%d funct7=0x%02x" % (funct3, funct7))

    def mul_div(self, funct3, v1, v2, width):
        if width == 64:
            a, b = s64(v1), s64(v2)
            ua, ub = v1 & MASK64, v2 & MASK64
            if funct3 == 0:
                return (ua * ub) & MASK64
            if funct3 == 1:
                return ((a * b) >> 64) & MASK64
            if funct3 == 2:
                return ((a * ub) >> 64) & MASK64
            if funct3 == 3:
                return ((ua * ub) >> 64) & MASK64
            if funct3 == 4:
                if b == 0:
                    return MASK64
                q = abs(a) // abs(b)
                if (a < 0) != (b < 0):
                    q = -q
                return q & MASK64
            if funct3 == 5:
                return MASK64 if ub == 0 else (ua // ub) & MASK64
            if funct3 == 6:
                if b == 0:
                    return a & MASK64
                r = abs(a) % abs(b)
                if a < 0:
                    r = -r
                return r & MASK64
            if funct3 == 7:
                return ua if ub == 0 else (ua % ub) & MASK64
        else:
            a, b = s32(v1), s32(v2)
            ua, ub = v1 & MASK32, v2 & MASK32
            if funct3 == 0:
                return sext((ua * ub) & MASK32, 32)
            if funct3 == 4:
                if b == 0:
                    return MASK64
                q = abs(a) // abs(b)
                if (a < 0) != (b < 0):
                    q = -q
                return sext(q & MASK32, 32)
            if funct3 == 5:
                return MASK64 if ub == 0 else sext((ua // ub) & MASK32, 32)
            if funct3 == 6:
                if b == 0:
                    return sext(a & MASK32, 32)
                r = abs(a) % abs(b)
                if a < 0:
                    r = -r
                return sext(r & MASK32, 32)
            if funct3 == 7:
                return sext(ua if ub == 0 else (ua % ub) & MASK32, 32)
        raise RefModelError("illegal M funct3=%d width=%d" % (funct3, width))

    # ---- atomics -------------------------------------------------------
    def amo(self, warp, t, instr, funct3, funct5, rd, rs1, rs2):
        """One lane of an AMO, applied immediately.

        The write has to land before the next lane reads the same address:
        hardware serialises the lanes of a warp-wide AMO, so deferring the
        effects until the whole instruction is decoded would let every lane
        read the same old value and lose all but the last update.
        """
        if funct3 not in (2, 3):
            raise RefModelError("illegal AMO width funct3=%d" % funct3)
        size = 4 if funct3 == 2 else 8
        addr = warp.regs[t][rs1] & MASK64
        r = warp.regs[t]
        lmem = self.cta["lmem_base"]
        mask = (1 << (8 * size)) - 1
        old = self.mem.read(addr, size, lmem)

        if funct5 == 0b00010:                        # LR
            warp.resv[t] = (addr, self.write_epoch)
            return sext(old, size * 8) if size == 4 else old
        if funct5 == 0b00011:                        # SC
            ok = warp.resv[t] == (addr, self.write_epoch)
            warp.resv[t] = None
            if ok:
                self.mem.write(addr, size, r[rs2] & mask, lmem)
                self.write_epoch += 1
                return 0
            return 1
        if funct5 == 0b00101:                        # amocas: rd = expected, rs2 = new
            if old == (r[rd] & mask):
                self.mem.write(addr, size, r[rs2] & mask, lmem)
                self.write_epoch += 1
            return sext(old, 32) if size == 4 else old

        a = sext(old, size * 8)
        b = sext(r[rs2], size * 8)
        # sext() returns the sign-extended bit pattern, so amomin/amomax must
        # compare through s64/s32 to get a signed ordering
        if size == 8:
            sa, sb = s64(a), s64(b)
        else:
            sa, sb = s32(a), s32(b)
        if funct5 == 0b00000:
            new = a + b
        elif funct5 == 0b00001:
            new = b
        elif funct5 == 0b00100:
            new = a ^ b
        elif funct5 == 0b01000:                   # amoor
            new = a | b
        elif funct5 == 0b01100:                   # amoand
            new = a & b
        elif funct5 == 0b10000:                   # amomin, signed
            new = a if sa < sb else b
        elif funct5 == 0b10100:                   # amomax, signed
            new = a if sa > sb else b
        elif funct5 == 0b11000:
            new = min(old, r[rs2] & ((1 << (8 * size)) - 1))
        elif funct5 == 0b11100:
            new = max(old, r[rs2] & ((1 << (8 * size)) - 1))
        else:
            raise RefModelError("illegal AMO funct5=0x%02x" % funct5)
        self.mem.write(addr, size, new & mask, lmem)
        self.write_epoch += 1
        return sext(old, 32) if size == 4 else old

    # ---- warp control --------------------------------------------------
    def warp_ctrl(self, warp, instr, pc, funct3, rd, rs1, rs2, next_pc):
        global MAX_DIV_DEPTH
        lead = self.lowest_active(warp)
        a = warp.regs[lead][rs1]
        b = warp.regs[lead][rs2]
        self.minstret += 1

        if funct3 == 0:                              # vx_tmc
            new_mask = a & 0xFFFFFFFF
            if new_mask == 0:
                warp.active = False
                warp.mask = 0
                warp.pred = 0
                warp.stack = []
            else:
                warp.mask = new_mask
            warp.pc = next_pc
            return True

        if funct3 == 1:                              # vx_wspawn
            count = a
            addr = b & MASK64
            # vx_wspawn N,pc counts the issuing warp, so N-1 warps are spawned.
            # N <= 1 with pc == 0 is the join: the issuing warp parks until every
            # other warp of its CTA has retired. N <= 1 with pc != 0 does nothing.
            if count <= 1:
                if addr == 0:
                    others = any(w is not warp and w.active and w.cta_id == warp.cta_id
                                 for w in self.warps)
                    if others:
                        warp.waiting = True
                        warp.bar_wait = ("wsync",)
                warp.pc = next_pc
                return True
            for i in range(1, int(count)):
                idx = warp.index + i
                if idx >= NUM_WARPS:
                    raise RefModelError("vx_wspawn needs more warp slots than exist")
                w = self.warps[idx]
                if w.active:
                    raise RefModelError("vx_wspawn onto an active warp")
                w.active = True
                w.waiting = False
                w.pc = addr
                w.mask = 0xFFFFFFFF
                w.pred = 0xFFFFFFFF
                w.stack = []
                w.cta_id = warp.cta_id
                w.cta_rank = idx
                w.cta_size = warp.cta_size
                w.mscratch = warp.mscratch
                # The register file is NOT cleared.  vx_wspawn only sets the
                # target warp's pc, thread mask and CTA record (rtl/core/
                # gpu_core.sv emits a CTRL_ACTIVATE that touches pc, mask, cta
                # and MSCRATCH only; gpu_regfile.sv has no clear other than
                # rst_n).  Clearing here loses whatever the warp had already
                # set up: vx_start.S spawns every warp to init_regs_all, which
                # installs the per-thread TLS pointer in tp, and vx_spawn_threads
                # later re-spawns those same warps to process_thread_groups_stub.
                # With tp reset to zero every lane of a re-spawned warp reads and
                # writes threadIdx/blockIdx at one address instead of its own.
            warp.pc = next_pc
            return True

        if funct3 == 2:                              # vx_split / vx_split_n
            negate = bool(rs2 & 1)
            bits = 0
            for t in range(THREADS_PER_WARP):
                if warp.mask >> t & 1:
                    cond = warp.regs[t][rs1] != 0
                    if negate:
                        cond = not cond
                    if cond:
                        bits |= 1 << t
            # the split selects on its own rs1 operand only; the predicate
            # state written by vx_pred/vx_pred_n is not consulted
            path_a = bits & warp.mask
            m = warp.mask
            if len(warp.stack) >= DIVERGENCE_STACK_DEPTH:
                raise RefModelError(
                    "divergence stack overflow (depth %d)"
                    % DIVERGENCE_STACK_DEPTH)
            token = len(warp.stack) + 1
            # An empty path A must not consume issue slots or produce side effects
            # (spec/isa.md 4.3). No thread of an empty path can reach its own
            # vx_join, so the split applies that join itself: the entry starts in
            # phase 1 ("path A finished") and the warp carries on with path
            # B = M & ~A, which for A == 0 is the unchanged mask.
            phase = 1 if path_a == 0 else 0
            warp.stack.append([m, path_a, next_pc, phase])
            if len(warp.stack) > MAX_DIV_DEPTH:
                MAX_DIV_DEPTH = len(warp.stack)
            # the token goes to every thread that was active at the split, not
            # only to path A: the parked path B must be able to join with it
            if rd != 0:
                for t in range(THREADS_PER_WARP):
                    if m >> t & 1:
                        warp.regs[t][rd] = token
            warp.mask = path_a if path_a else (m & ~path_a & 0xFFFFFFFF)
            warp.pred = 0xFFFFFFFF
            warp.pc = next_pc
            return True

        if funct3 == 3:                              # vx_join
            token = a
            if not warp.stack or token == 0 or token != len(warp.stack):
                raise RefModelError("vx_join with a token that is not on the stack")
            m, path_a, saved_pc, phase = warp.stack[-1]
            path_b = m & ~path_a & 0xFFFFFFFF
            if phase == 0 and path_b != 0:
                warp.stack[-1][3] = 1
                warp.mask = path_b
                warp.pc = saved_pc
                return True
            warp.mask = m
            warp.stack.pop()
            warp.pc = next_pc
            return True

        if funct3 == 4:                              # vx_bar
            # rs1 carries the barrier id as a whole: __syncthreads() is
            # vx_barrier(get_local_group_id(), get_num_sub_groups()), so the id
            # is the local group id and two groups running concurrently on one
            # core use two different slots.  The slot is tagged with the
            # hardware CTA, and a request from another CTA starts the slot over.
            bar_id = (a & 0xFFFFFFFF) % NUM_BARRIERS
            cta = self.cta["cta_id"]
            count = b if b != 0 else 1
            fresh = (not self.b_valid[bar_id]) or (self.b_cta[bar_id] != cta)
            base = 0 if fresh else self.b_arr[bar_id]
            self.b_valid[bar_id] = True
            self.b_cta[bar_id] = cta
            self.b_arr[bar_id] = base | (1 << warp.index)
            if bin(self.b_arr[bar_id]).count("1") >= count:
                # the barrier is satisfied: bumping the generation releases every
                # warp that is parked on this round (see Model.unblock)
                old_gen = self.b_gen[bar_id]
                self.b_arr[bar_id] = 0
                self.b_valid[bar_id] = False
                self.b_cta[bar_id] = None
                self.b_gen[bar_id] += 1
                # Every warp that arrived in this round is released together:
                # the RTL puts the whole arrival mask into the release mask, so
                # letting only the warp that completed the count run on would
                # let it race ahead of the warps still parked here and read
                # shared memory they have not finished writing.
                for w in self.warps:
                    if (w is not warp and w.active and w.waiting
                            and w.bar_wait is not None
                            and w.bar_wait[0] == "bar"
                            and w.bar_wait[1] == bar_id
                            and w.bar_wait[3] == old_gen):
                        w.waiting = False
                        w.bar_wait = None
                warp.pc = next_pc
                return True
            warp.waiting = True
            warp.bar_wait = ("bar", bar_id, cta, self.b_gen[bar_id])
            warp.pc = next_pc
            return True

        if funct3 == 5:                              # vx_pred / vx_pred_n
            negate = bool(rd & 1)
            restore = b & 0xFFFFFFFF
            bits = 0
            for t in range(THREADS_PER_WARP):
                if warp.mask >> t & 1:
                    cond = warp.regs[t][rs1] != 0
                    if negate:
                        cond = not cond
                    if cond:
                        bits |= 1 << t
            warp.pred = (warp.pred & ~restore) | (bits & restore)
            warp.pred &= 0xFFFFFFFF
            warp.pc = next_pc
            return True

        if funct3 == 6:                              # vx_barrier arrive / wait
            bar_id = (a & 0xFFFFFFFF) % NUM_BARRIERS
            cta = self.cta["cta_id"]
            if (not self.b_valid[bar_id]) or (self.b_cta[bar_id] != cta):
                # a slot owned by another CTA starts over: its count and its
                # parked waits are stale
                self.b_cnt[bar_id] = 0
                self.b_wait[bar_id] = set()
            self.b_valid[bar_id] = True
            self.b_cta[bar_id] = cta
            if rd != 0:                              # arrive
                count = b if b != 0 else 1
                self.b_cnt[bar_id] += 1
                phase = self.b_phase[bar_id]
                if self.b_cnt[bar_id] >= count:
                    self.b_cnt[bar_id] = 0
                    self.b_phase[bar_id] ^= 1
                for t in range(THREADS_PER_WARP):
                    if warp.mask >> t & 1:
                        warp.regs[t][rd] = phase
                warp.pc = next_pc
                return True
            phase = b & 1                            # wait
            self.b_wait[bar_id].add(warp.index)
            self.b_wphase[bar_id] = phase
            if self.b_phase[bar_id] != phase:
                self.b_wait[bar_id].discard(warp.index)
                warp.pc = next_pc
                return True
            warp.waiting = True
            warp.bar_wait = ("wait", bar_id, phase)
            warp.pc = next_pc
            return True

        if funct3 == 7:                              # vx_wsync
            others = False
            for w in self.warps:
                if w is not warp and w.active and w.cta_id == warp.cta_id:
                    others = True
            if others:
                warp.waiting = True
                warp.bar_wait = ("wsync",)
            warp.pc = next_pc
            return True

        raise RefModelError("illegal CUSTOM0 funct3=%d" % funct3)

    # ---- vote / shuffle ------------------------------------------------
    def vote(self, warp, instr, pc, funct3, rd, rs1, rs2, next_pc):
        if funct3 >= 4:
            return self.shfl(warp, instr, pc, funct3, rd, rs1, rs2, next_pc)
        bits = 0
        for t in range(THREADS_PER_WARP):
            if warp.mask >> t & 1 and warp.regs[t][rs1] != 0:
                bits |= 1 << t
        active = bin(warp.mask).count("1")
        if funct3 == 0:
            val = 1 if bin(bits).count("1") == active else 0
        elif funct3 == 1:
            val = 1 if bits else 0
        elif funct3 == 2:
            val = 1 if bin(bits).count("1") in (0, active) else 0
        elif funct3 == 3:
            val = bits
        else:
            raise RefModelError("vx_shfl_* is not covered by the reference model")
        if rd != 0:
            for t in range(THREADS_PER_WARP):
                if warp.mask >> t & 1:
                    warp.regs[t][rd] = val
        warp.pc = next_pc
        self.minstret += 1
        return True

    # ---- shuffle -------------------------------------------------------
    # Mirrors eval_lane() in rtl/execution/gpu_sfu.sv, statement for statement.
    # Two details matter and are easy to get wrong: the value being shuffled is
    # rs1 of *every* lane of the warp, active or not, because the operand
    # collector supplies all 32; and the control word is rs2 of the lowest
    # active lane. A source lane that is out of range, or that is not active,
    # leaves the lane holding its own value.
    def shfl(self, warp, instr, pc, funct3, rd, rs1, rs2, next_pc):
        val = [warp.regs[t][rs1] & MASK64 for t in range(THREADS_PER_WARP)]
        bc = 0
        for t in range(THREADS_PER_WARP):
            if warp.mask >> t & 1:
                bc = warp.regs[t][rs2] & MASK64
                break
        b5 = bc & 0x1F
        c5 = (bc >> 6) & 0x1F
        m5 = (bc >> 12) & 0x1F
        res = list(val)
        for t in range(THREADS_PER_WARP):
            base5 = t & m5
            if funct3 == 4:                        # vx_shfl_up
                src5 = (t - b5) & 0x1F
                ok = (t - b5) >= base5
            elif funct3 == 5:                      # vx_shfl_down
                src5 = (t + b5) & 0x1F
                ok = (t + b5) <= base5 + c5
            elif funct3 == 6:                      # vx_shfl_bfly
                src5 = (t ^ b5) & 0x1F
                ok = True
            elif funct3 == 7:                      # vx_shfl_idx
                src5 = (base5 + b5) & 0x1F
                ok = b5 <= c5
            else:
                raise RefModelError("illegal CUSTOM0 funct3=%d" % funct3)
            # src5 is five bits wide in the RTL, so the first test is always
            # true; it is kept because the hardware evaluates it.
            if ok and src5 < THREADS_PER_WARP and src5 >= base5 and \
                    src5 <= base5 + c5 and (warp.mask >> src5 & 1):
                res[t] = val[src5]
        if rd != 0:
            for t in range(THREADS_PER_WARP):
                if warp.mask >> t & 1:
                    warp.regs[t][rd] = res[t]
        warp.pc = next_pc
        self.minstret += 1
        return True

    # ---- scheduling ----------------------------------------------------
    def unblock(self):
        changed = False
        for w in self.warps:
            if not w.active or not w.waiting:
                continue
            if w.bar_wait is None:
                w.waiting = False
                changed = True
                continue
            kind = w.bar_wait[0]
            if kind == "wsync":
                others = any(o is not w and o.active and o.cta_id == w.cta_id
                             for o in self.warps)
                if not others:
                    w.waiting = False
                    w.bar_wait = None
                    changed = True
            elif kind == "wait":
                _, bar_id, phase = w.bar_wait
                if self.b_phase[bar_id] != phase:
                    self.b_wait[bar_id].discard(w.index)
                    w.waiting = False
                    w.bar_wait = None
                    changed = True
            elif kind == "bar":
                _, bar_id, cta, gen = w.bar_wait
                if (self.b_gen[bar_id] != gen or not self.b_valid[bar_id]
                        or self.b_cta[bar_id] != cta):
                    w.waiting = False
                    w.bar_wait = None
                    changed = True
        return changed

    def run(self, max_steps=5000000):
        grid_size = self.gx * self.gy * self.gz
        for cta_idx in range(grid_size):
            self.start_cta(cta_idx)
            steps = 0
            while True:
                if not any(w.active for w in self.warps):
                    break
                progressed = False
                for w in self.warps:
                    if not w.active or w.waiting:
                        continue
                    self.mcycle += 1
                    self.step(w)
                    progressed = True
                    steps += 1
                    if steps > max_steps:
                        raise RefModelError("reference model exceeded %d steps" % max_steps)
                if not progressed:
                    if not self.unblock():
                        raise RefModelError("deadlock: no warp can make progress")
            self.cta_done += 1
        return self.cta_done


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--image")
    ap.add_argument("--sparse-image")
    ap.add_argument("--entry", type=lambda x: int(x, 0), default=0x10000)
    ap.add_argument("--kargs", type=lambda x: int(x, 0), default=0x20000)
    ap.add_argument("--grid", default="1,1,1")
    ap.add_argument("--block", default="32,1,1")
    ap.add_argument("--lmem", type=int, default=0)
    ap.add_argument("--dump-addr", type=lambda x: int(x, 0), default=0x30000)
    ap.add_argument("--dump-bytes", type=int, default=256)
    ap.add_argument("--out", required=True)
    ap.add_argument("--config",
                    help="configuration name or path; sets NUM_WARPS, NUM_CORES, "
                         "NUM_BARRIERS, SHARED_MEMORY_SIZE, SHARED_MEMORY_BANKS "
                         "and LOCAL_MEM_BASE from configs/<name>.json")
    ap.add_argument("--cores", type=int,
                    help="override the number of cores reported by CSR_NUM_CORES")
    ap.add_argument("--num-warps", type=int,
                    help="override the number of warp slots per core")
    ap.add_argument("--entry-warps", type=int, default=0,
                    help="warps a CTA enters with; 0 (the default) means one "
                         "per 32 threads of the block, 1 is what a program "
                         "built without KMU_ENABLE needs")
    args = ap.parse_args()

    global NUM_WARPS, NUM_CORES, NUM_BARRIERS, SHARED_MEMORY_SIZE
    global LOCAL_MEM_BASE, SMEM_BANKS, LMEM_GRAN
    global DIVERGENCE_STACK_DEPTH

    if args.config:
        import json
        path = args.config
        if not os.path.exists(path):
            path = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "..", "configs", args.config + ".json")
        with open(path, "r", encoding="utf-8") as fh:
            cfg = json.load(fh)
        NUM_WARPS = int(cfg["NUM_WARPS"])
        NUM_CORES = int(cfg["NUM_CORES"])
        NUM_BARRIERS = int(cfg["NUM_BARRIERS"])
        SHARED_MEMORY_SIZE = int(cfg["SHARED_MEMORY_SIZE"])
        DIVERGENCE_STACK_DEPTH = int(cfg.get("DIVERGENCE_STACK_DEPTH", 8))
        # scripts/gen_config.py falls back to the physical lane count
        SMEM_BANKS = int(cfg.get("SHARED_MEMORY_BANKS",
                                  cfg["PHYSICAL_EXECUTION_LANES"]))
        LOCAL_MEM_BASE = int(cfg.get("LOCAL_MEM_BASE", 0x1FFFF0000))
        LMEM_GRAN = 4 * SMEM_BANKS

    if args.cores is not None:
        NUM_CORES = args.cores
    if args.num_warps is not None:
        NUM_WARPS = args.num_warps

    grid = tuple(int(v) for v in args.grid.split(","))
    block = tuple(int(v) for v in args.block.split(","))

    mem = Memory()
    if args.image:
        mem.load_image(args.image)
    if args.sparse_image:
        mem.load_sparse(args.sparse_image)
    if not args.image and not args.sparse_image:
        print("either --image or --sparse-image is required", file=sys.stderr)
        return 2
    model = Model(mem, args.entry, args.kargs, grid, block, args.lmem,
                  entry_warps=args.entry_warps)
    model.run()

    with open(args.out, "w", encoding="ascii") as f:
        for i in range(args.dump_bytes // 4):
            f.write("%08x\n" % mem.read(args.dump_addr + i * 4, 4, 0))
    print("reference: cta_done=%d minstret=%d max_div_depth=%d/%d -> %s"
          % (model.cta_done, model.minstret, MAX_DIV_DEPTH,
             DIVERGENCE_STACK_DEPTH, args.out))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RefModelError as exc:
        print("REFMODEL-ERROR: %s" % exc, file=sys.stderr)
        sys.exit(3)
