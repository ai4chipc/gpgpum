#!/usr/bin/env python3
"""Exact IEEE-754 reference model for rtl/execution/gpu_fpu.sv.

Every operation is evaluated with exact rational arithmetic and rounded once,
so the model shares no rounding logic with the RTL.  It is used to generate
randomised stimulus together with the expected results, and to compare the
testbench output against them.

Usage:
  fpu_ref.py gen   --outdir DIR [--seed N] [--per N]
  fpu_ref.py check --outdir DIR
"""
import argparse
import random
import sys
from fractions import Fraction

FL_NV = 0x10
FL_DZ = 0x08
FL_OF = 0x04
FL_UF = 0x02
FL_NX = 0x01

RNE, RTZ, RDN, RUP, RMM = 0, 1, 2, 3, 4

# P (significand bits), EMIN (smallest normal exponent), ESUB (subnormal ulp
# exponent), EB (exponent field bits), MB (mantissa field bits)
FMT = {
    0: (24, -126, -149, 8, 23),
    1: (53, -1022, -1074, 11, 52),
}

NAN = ("qnan", "snan")


class Op(object):
    __slots__ = ("kind", "sign", "value")

    def __init__(self, kind, sign, value):
        self.kind = kind        # "n", "inf", "qnan", "snan"
        self.sign = sign
        self.value = value      # exact non-negative Fraction


def pack_bits(sign, ef, mant, dbl):
    if dbl:
        return (sign << 63) | (ef << 52) | mant
    return 0xFFFFFFFF00000000 | (sign << 31) | (ef << 23) | mant


def qnan(dbl):
    return 0x7FF8000000000000 if dbl else 0xFFFFFFFF7FC00000


def inf(sign, dbl):
    return pack_bits(sign, (1 << FMT[dbl][3]) - 1, 0, dbl)


def zero(sign, dbl):
    return pack_bits(sign, 0, 0, dbl)


def maxnorm(sign, dbl):
    p, emin, esub, eb, mb = FMT[dbl]
    return pack_bits(sign, (1 << eb) - 2, (1 << mb) - 1, dbl)


def unpack(bits, dbl):
    if not dbl:
        if (bits >> 32) != 0xFFFFFFFF:
            # a badly NaN boxed word is a quiet NaN
            return Op("qnan", 0, Fraction(0))
        s = (bits >> 31) & 1
        e = (bits >> 23) & 0xFF
        m = bits & 0x7FFFFF
        if e == 0xFF:
            if m == 0:
                return Op("inf", s, Fraction(0))
            return Op("snan" if not ((m >> 22) & 1) else "qnan", s, Fraction(0))
        if e == 0:
            return Op("n", s, Fraction(m, 1 << 149))
        return Op("n", s, Fraction((1 << 23) | m) * (Fraction(2) ** (e - 150)))
    s = (bits >> 63) & 1
    e = (bits >> 52) & 0x7FF
    m = bits & ((1 << 52) - 1)
    if e == 0x7FF:
        if m == 0:
            return Op("inf", s, Fraction(0))
        return Op("snan" if not ((m >> 51) & 1) else "qnan", s, Fraction(0))
    if e == 0:
        return Op("n", s, Fraction(m, 1 << 1074))
    return Op("n", s, Fraction((1 << 52) | m) * (Fraction(2) ** (e - 1075)))


def ilog2(v):
    e = v.numerator.bit_length() - v.denominator.bit_length()
    while Fraction(2) ** e > v:
        e -= 1
    while Fraction(2) ** (e + 1) <= v:
        e += 1
    return e


def round_to(v, ulp, rm, sign):
    """Round the exact positive value v to a multiple of ulp."""
    q = v / ulp
    n = q.numerator // q.denominator
    frac = q - n
    half = Fraction(1, 2)
    if rm == RNE:
        if frac > half or (frac == half and (n & 1)):
            n += 1
    elif rm == RTZ:
        pass
    elif rm == RDN:
        if sign and frac > 0:
            n += 1
    elif rm == RUP:
        if (not sign) and frac > 0:
            n += 1
    elif rm == RMM:
        if frac >= half:
            n += 1
    return n, (frac != 0)


def round_pack(sign, v, dbl, rm):
    """Round the exact magnitude v into the format, returning (bits, flags)."""
    p, emin, esub, eb, mb = FMT[dbl]
    if v == 0:
        return zero(sign, dbl), 0
    e = ilog2(v)
    ulp = Fraction(2) ** (e - (p - 1))
    n, _ = round_to(v, ulp, rm, sign)
    if n == (1 << p):
        n >>= 1
        e += 1
    # tininess is detected after rounding with an unbounded exponent
    tiny = e < emin
    if tiny:
        n2, inex = round_to(v, Fraction(2) ** esub, rm, sign)
        if n2 < (1 << (p - 1)):
            fl = 0
            if inex:
                fl = FL_NX | FL_UF
            return pack_bits(sign, 0, n2, dbl), fl
        e = emin
        n = n2
    else:
        inex = (Fraction(n) * ulp != v)
    ef = e + (1 << (eb - 1)) - 1
    if ef >= (1 << eb) - 1:
        fl = FL_OF | FL_NX
        if rm == RTZ or (rm == RDN and sign == 0) or (rm == RUP and sign == 1):
            return maxnorm(sign, dbl), fl
        return inf(sign, dbl), fl
    fl = FL_NX if inex else 0
    if tiny and inex:
        fl |= FL_UF
    return pack_bits(sign, ef, n - (1 << (p - 1)), dbl), fl


def sqrt_round(v, dbl, rm):
    """Correctly rounded square root of the exact positive value v."""
    p, emin, esub, eb, mb = FMT[dbl]
    e = ilog2(v) // 2
    while Fraction(2) ** (2 * e) > v:
        e -= 1
    while Fraction(2) ** (2 * (e + 1)) <= v:
        e += 1

    def rnd(ulp):
        u2 = ulp * ulp
        lo, hi = 0, 1 << (p + 2)
        while lo < hi:
            mid = (lo + hi + 1) >> 1
            if Fraction(mid * mid) * u2 <= v:
                lo = mid
            else:
                hi = mid - 1
        n = lo
        half = v - Fraction((2 * n + 1) ** 2, 4) * u2
        if rm == RNE:
            if half > 0 or (half == 0 and (n & 1)):
                n += 1
        elif rm == RUP:
            if Fraction(n * n) * u2 != v:
                n += 1
        elif rm == RMM:
            if half >= 0:
                n += 1
        # RTZ and RDN both truncate for a non-negative root
        return n, (Fraction(n * n) * u2 != v)

    ulp = Fraction(2) ** (e - (p - 1))
    n, _ = rnd(ulp)
    if n == (1 << p):
        n >>= 1
        e += 1
    tiny = e < emin
    if tiny:
        n2, inex = rnd(Fraction(2) ** esub)
        if n2 < (1 << (p - 1)):
            fl = 0
            if inex:
                fl = FL_NX | FL_UF
            return pack_bits(0, 0, n2, dbl), fl
        e = emin
        n = n2
    else:
        inex = (Fraction(n * n) * ulp * ulp != v)
    ef = e + (1 << (eb - 1)) - 1
    if ef >= (1 << eb) - 1:
        fl = FL_OF | FL_NX
        if rm == RTZ or rm == RDN:
            return maxnorm(0, dbl), fl
        return inf(0, dbl), fl
    fl = FL_NX if inex else 0
    if tiny and inex:
        fl |= FL_UF
    return pack_bits(0, ef, n - (1 << (p - 1)), dbl), fl


def _is_nan(o):
    return o.kind in NAN


def _nan_result(ops, dbl):
    return qnan(dbl), (FL_NV if any(o.kind == "snan" for o in ops) else 0)


def _add(a, b, dbl, rm, negb):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    if negb:
        B = Op(B.kind, B.sign ^ 1, B.value)
    if _is_nan(A) or _is_nan(B):
        return _nan_result((A, B), dbl)
    if A.kind == "inf" and B.kind == "inf":
        if A.sign == B.sign:
            return inf(A.sign, dbl), 0
        return qnan(dbl), FL_NV
    if A.kind == "inf":
        return inf(A.sign, dbl), 0
    if B.kind == "inf":
        return inf(B.sign, dbl), 0
    va = -A.value if A.sign else A.value
    vb = -B.value if B.sign else B.value
    v = va + vb
    if v == 0:
        if A.value == 0 and B.value == 0 and A.sign == B.sign:
            return zero(A.sign, dbl), 0
        return zero(1 if rm == RDN else 0, dbl), 0
    return round_pack(1 if v < 0 else 0, abs(v), dbl, rm)


def _mul(a, b, dbl, rm):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    if _is_nan(A) or _is_nan(B):
        return _nan_result((A, B), dbl)
    s = A.sign ^ B.sign
    if (A.kind == "inf" and B.kind == "n" and B.value == 0) or \
       (B.kind == "inf" and A.kind == "n" and A.value == 0):
        return qnan(dbl), FL_NV
    if A.kind == "inf" or B.kind == "inf":
        return inf(s, dbl), 0
    if A.value == 0 or B.value == 0:
        return zero(s, dbl), 0
    return round_pack(s, A.value * B.value, dbl, rm)


def _div(a, b, dbl, rm):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    if _is_nan(A) or _is_nan(B):
        return _nan_result((A, B), dbl)
    s = A.sign ^ B.sign
    if A.kind == "inf" and B.kind == "inf":
        return qnan(dbl), FL_NV
    if B.kind == "n" and B.value == 0:
        if A.kind == "n" and A.value == 0:
            return qnan(dbl), FL_NV
        return inf(s, dbl), FL_DZ
    if A.kind == "inf":
        return inf(s, dbl), 0
    if B.kind == "inf":
        return zero(s, dbl), 0
    if A.value == 0:
        return zero(s, dbl), 0
    return round_pack(s, A.value / B.value, dbl, rm)


def _sqrt(a, dbl, rm):
    A = unpack(a, dbl)
    if _is_nan(A):
        return _nan_result((A,), dbl)
    if A.kind == "n" and A.value == 0:
        return zero(A.sign, dbl), 0
    if A.sign:
        return qnan(dbl), FL_NV
    if A.kind == "inf":
        return inf(0, dbl), 0
    return sqrt_round(A.value, dbl, rm)


def _fma(a, b, c, dbl, rm, pneg, cneg):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    C = unpack(c, dbl)
    if pneg:
        # negating the product means negating exactly one factor
        A = Op(A.kind, A.sign ^ 1, A.value)
    if cneg:
        C = Op(C.kind, C.sign ^ 1, C.value)
    if _is_nan(A) or _is_nan(B) or _is_nan(C):
        return _nan_result((A, B, C), dbl)
    ps = A.sign ^ B.sign
    if (A.kind == "inf" and B.kind == "n" and B.value == 0) or \
       (B.kind == "inf" and A.kind == "n" and A.value == 0):
        return qnan(dbl), FL_NV
    if A.kind == "inf" or B.kind == "inf":
        if C.kind == "inf" and C.sign != ps:
            return qnan(dbl), FL_NV
        return inf(ps, dbl), 0
    if C.kind == "inf":
        return inf(C.sign, dbl), 0
    pz = (A.value == 0) or (B.value == 0)
    if pz and C.value == 0:
        if ps == C.sign:
            return zero(C.sign, dbl), 0
        return zero(1 if rm == RDN else 0, dbl), 0
    if pz:
        bits = c ^ (1 << (63 if dbl else 31)) if cneg else c
        if not dbl:
            bits |= 0xFFFFFFFF00000000
        return bits, 0
    pv = A.value * B.value
    if ps:
        pv = -pv
    cv = -C.value if C.sign else C.value
    v = pv + cv
    if v == 0:
        return zero(1 if rm == RDN else 0, dbl), 0
    return round_pack(1 if v < 0 else 0, abs(v), dbl, rm)


def _sgnj(a, b, dbl, which):
    if dbl:
        sa = (a >> 63) & 1
        sb = (b >> 63) & 1
        body = a & ((1 << 63) - 1)
    else:
        sa = (a >> 31) & 1
        sb = (b >> 31) & 1
        body = a & 0x7FFFFFFF
    if which == 0:
        s = sb
    elif which == 1:
        s = sb ^ 1
    else:
        s = sa ^ sb
    if dbl:
        return (s << 63) | body, 0
    return 0xFFFFFFFF00000000 | (s << 31) | body, 0


def _order(o):
    """Total order key for a non-NaN operand, infinities included."""
    if o.kind == "inf":
        return float("-inf") if o.sign else float("inf")
    return -o.value if o.sign else o.value


def _minmax(a, b, dbl, is_max):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    if _is_nan(A) and _is_nan(B):
        return _nan_result((A, B), dbl)
    if _is_nan(A):
        bits = b | (0 if dbl else 0xFFFFFFFF00000000)
        return bits, (FL_NV if A.kind == "snan" else 0)
    if _is_nan(B):
        bits = a | (0 if dbl else 0xFFFFFFFF00000000)
        return bits, (FL_NV if B.kind == "snan" else 0)
    if A.kind == "n" and B.kind == "n" and A.value == 0 and B.value == 0:
        s = (A.sign & B.sign) if is_max else (A.sign | B.sign)
        return zero(s, dbl), 0
    ka, kb = _order(A), _order(B)
    pick_a = (ka < kb) == (not is_max) or ka == kb
    bits = a if pick_a else b
    if not dbl:
        bits |= 0xFFFFFFFF00000000
    return bits, 0


def _cmp(a, b, dbl, which):
    A = unpack(a, dbl)
    B = unpack(b, dbl)
    if _is_nan(A) or _is_nan(B):
        return 0, (0 if which == 0 else FL_NV)
    ka, kb = _order(A), _order(B)
    if which == 0:
        return (1 if ka == kb else 0), 0
    if which == 1:
        return (1 if ka < kb else 0), 0
    return (1 if ka <= kb else 0), 0


def _cvt_i2f(op, dbl, rm, a):
    if op == 17:
        v = a & 0xFFFFFFFF
        if v & 0x80000000:
            v -= 1 << 32
    elif op == 18:
        v = a & 0xFFFFFFFF
    elif op == 19:
        v = a - (1 << 64) if (a >> 63) else a
    else:
        v = a
    if v == 0:
        return zero(0, dbl), 0
    return round_pack(1 if v < 0 else 0, Fraction(abs(v)), dbl, rm)


def _sext32(v):
    v &= 0xFFFFFFFF
    return v | 0xFFFFFFFF00000000 if (v & 0x80000000) else v


def _cvt_f2i(op, dbl, rm, a):
    A = unpack(a, dbl)
    signed = op in (21, 23)
    wide = op in (23, 24)
    if _is_nan(A):
        # RISC-V converts NaN to the largest positive value of the target
        if signed:
            r = 0x7FFFFFFFFFFFFFFF if wide else 0x7FFFFFFF
        else:
            r = (1 << 64) - 1 if wide else (1 << 32) - 1
        return (_sext32(r) if not wide else r), FL_NV
    if A.kind == "inf":
        if A.sign:
            r = (0x8000000000000000 if wide else 0xFFFFFFFF80000000) if signed else 0
        else:
            r = (0x7FFFFFFFFFFFFFFF if wide else 0x7FFFFFFF) if signed else \
                (0xFFFFFFFFFFFFFFFF if wide else 0xFFFFFFFF)
        return (_sext32(r) if not wide else r), FL_NV
    if A.value == 0:
        return 0, 0
    n, inex = round_to(A.value, Fraction(1), rm, A.sign)
    mag = n
    if signed:
        if not A.sign:
            ovf = mag > ((1 << 63) - 1 if wide else (1 << 31) - 1)
        else:
            ovf = mag > ((1 << 63) if wide else (1 << 31))
        res = -mag if A.sign else mag
        res &= (1 << 64) - 1
    else:
        if not A.sign:
            ovf = mag > ((1 << 64) - 1 if wide else (1 << 32) - 1)
        else:
            ovf = mag != 0
        res = 0 if A.sign else mag
        res &= (1 << 64) - 1
    if ovf:
        # an out of range conversion raises NV only, matching SoftFloat
        if signed:
            r = (0x8000000000000000 if A.sign else 0x7FFFFFFFFFFFFFFF) if wide else \
                (0x80000000 if A.sign else 0x7FFFFFFF)
        else:
            r = 0 if A.sign else ((1 << 64) - 1 if wide else (1 << 32) - 1)
        return (_sext32(r) if not wide else r), FL_NV
    return (_sext32(res) if not wide else res), (FL_NX if inex else 0)


def _cvt_s2d(a, rm):
    A = unpack(a, 0)
    if _is_nan(A):
        return _nan_result((A,), 1)
    if A.kind == "inf":
        return inf(A.sign, 1), 0
    if A.value == 0:
        return zero(A.sign, 1), 0
    return round_pack(A.sign, A.value, 1, rm)


def _cvt_d2s(a, rm):
    A = unpack(a, 1)
    if _is_nan(A):
        return _nan_result((A,), 0)
    if A.kind == "inf":
        return inf(A.sign, 0), 0
    if A.value == 0:
        return zero(A.sign, 0), 0
    return round_pack(A.sign, A.value, 0, rm)


def _mv_x_f(a, dbl):
    if dbl:
        return a, 0
    return _sext32(a), 0


def _mv_f_x(a, dbl):
    if dbl:
        return a, 0
    return 0xFFFFFFFF00000000 | (a & 0xFFFFFFFF), 0


def _class(a, dbl):
    A = unpack(a, dbl)
    if A.kind == "snan":
        return 1 << 8, 0
    if A.kind == "qnan":
        return 1 << 9, 0
    if A.kind == "inf":
        return (1 << 0) if A.sign else (1 << 7), 0
    if A.value == 0:
        return (1 << 3) if A.sign else (1 << 4), 0
    p, emin, esub, eb, mb = FMT[dbl]
    if A.value < Fraction(2) ** emin:
        return (1 << 2) if A.sign else (1 << 5), 0
    return (1 << 1) if A.sign else (1 << 6), 0


def fpu_op(op, dbl, rm, a, b, c):
    """Evaluate one lane. Returns (result bits, flags)."""
    if op == 0:
        return _add(a, b, dbl, rm, False)
    if op == 1:
        return _add(a, b, dbl, rm, True)
    if op == 2:
        return _mul(a, b, dbl, rm)
    if op == 3:
        return _div(a, b, dbl, rm)
    if op == 4:
        return _sqrt(a, dbl, rm)
    if op == 5:
        return _fma(a, b, c, dbl, rm, False, False)
    if op == 6:
        return _fma(a, b, c, dbl, rm, False, True)
    if op == 7:
        return _fma(a, b, c, dbl, rm, True, False)
    if op == 8:
        return _fma(a, b, c, dbl, rm, True, True)
    if op in (9, 10, 11):
        return _sgnj(a, b, dbl, op - 9)
    if op == 12:
        return _minmax(a, b, dbl, False)
    if op == 13:
        return _minmax(a, b, dbl, True)
    if op in (14, 15, 16):
        return _cmp(a, b, dbl, op - 14)
    if op in (17, 18, 19, 20):
        return _cvt_i2f(op, dbl, rm, a)
    if op in (21, 22, 23, 24):
        return _cvt_f2i(op, dbl, rm, a)
    if op == 25:
        return _cvt_d2s(a, rm)
    if op == 26:
        return _cvt_s2d(a, rm)
    if op == 27:
        return _mv_x_f(a, dbl)
    if op == 28:
        return _mv_f_x(a, dbl)
    if op == 29:
        return _class(a, dbl)
    raise ValueError("unknown fpu op %d" % op)


# opcode, uses_rm, operand kinds (F = format dbl, I = raw integer,
# D = double source, S = single source)
OPS = [
    (0, True, "F", "F", None), (1, True, "F", "F", None),
    (2, True, "F", "F", None), (3, True, "F", "F", None),
    (4, True, "F", None, None),
    (5, True, "F", "F", "F"), (6, True, "F", "F", "F"),
    (7, True, "F", "F", "F"), (8, True, "F", "F", "F"),
    (9, False, "F", "F", None), (10, False, "F", "F", None),
    (11, False, "F", "F", None),
    (12, False, "F", "F", None), (13, False, "F", "F", None),
    (14, False, "F", "F", None), (15, False, "F", "F", None),
    (16, False, "F", "F", None),
    (17, True, "I", None, None), (18, True, "I", None, None),
    (19, True, "I", None, None), (20, True, "I", None, None),
    (21, True, "F", None, None), (22, True, "F", None, None),
    (23, True, "F", None, None), (24, True, "F", None, None),
    (25, True, "D", None, None), (26, True, "S", None, None),
    (27, False, "F", None, None), (28, False, "I", None, None),
    (29, False, "F", None, None),
]

_SPECIALS = {}


def specials(dbl):
    if dbl in _SPECIALS:
        return _SPECIALS[dbl]
    p, emin, esub, eb, mb = FMT[dbl]
    v = []
    for s in (0, 1):
        v.append(pack_bits(s, 0, 0, dbl))
        v.append(pack_bits(s, (1 << eb) - 1, 0, dbl))
        v.append(pack_bits(s, (1 << eb) - 1, 1 << (mb - 1), dbl))
        v.append(pack_bits(s, (1 << eb) - 1, 1, dbl))
        v.append(pack_bits(s, (1 << eb) - 2, (1 << mb) - 1, dbl))
        v.append(pack_bits(s, 1, 0, dbl))
        v.append(pack_bits(s, 0, 1, dbl))
        v.append(pack_bits(s, 0, (1 << mb) - 1, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) - 1, 0, dbl))
        v.append(pack_bits(s, 1 << (eb - 1), 0, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) - 2, 0, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) + 1, 0, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) - 1, 1, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) - 1, (1 << mb) - 1, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) + eb - 1, 0, dbl))
        v.append(pack_bits(s, (1 << (eb - 1)) - eb, 0, dbl))
    _SPECIALS[dbl] = v
    return v


def rand_float_bits(rng, dbl):
    p, emin, esub, eb, mb = FMT[dbl]
    r = rng.random()
    if r < 0.30:
        return rng.choice(specials(dbl))
    if r < 0.55:
        if dbl:
            return rng.getrandbits(64)
        v = rng.getrandbits(32)
        if rng.random() < 0.05:
            return v            # deliberately not NaN boxed
        return v | 0xFFFFFFFF00000000
    if r < 0.80:
        return pack_bits(rng.getrandbits(1), rng.randrange(0, 1 << eb),
                         rng.getrandbits(mb), dbl)
    e = (1 << (eb - 1)) - 1 + rng.randrange(-25, 26)
    e = max(0, min((1 << eb) - 1, e))
    return pack_bits(rng.getrandbits(1), e, rng.getrandbits(mb), dbl)


INT_POOL = [0, 1, 2, 3, 7, 255, 65535, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF,
            1 << 31, 1 << 32, 1 << 63, 0x7FFFFFFFFFFFFFFF,
            0x8000000000000000, 0xFFFFFFFFFFFFFFFF, 0xFFFFFFFFFFFFFFFE]


def gen_value(rng, kind, dbl):
    if kind == "I":
        r = rng.random()
        if r < 0.15:
            return 0
        if r < 0.40:
            return rng.choice(INT_POOL)
        if r < 0.65:
            return rng.getrandbits(32)
        return rng.getrandbits(64)
    fmt = 1 if kind == "D" else (0 if kind == "S" else dbl)
    return rand_float_bits(rng, fmt)


def perturb(rng, bits, dbl):
    if (not dbl) and (bits >> 32) != 0xFFFFFFFF:
        return bits
    n = rng.randrange(1, 7)
    return bits ^ ((1 << n) - 1)


def gen_packet(rng, op, ak, bk, ck, dbl, rm, mixed):
    lanes = []
    for _ in range(4):
        a = gen_value(rng, ak, dbl)
        b = gen_value(rng, bk, dbl) if bk else 0
        c = gen_value(rng, ck, dbl) if ck else 0
        if bk == "F" and ak == "F" and op in (0, 1, 2, 5, 6, 7, 8, 12, 13,
                                          14, 15, 16) and rng.random() < 0.25:
            b = perturb(rng, a, dbl)
        lanes.append((a, b, c))
    if not mixed:
        lanes = [lanes[0]] * 4
    res = []
    fl = 0
    for (a, b, c) in lanes:
        r, f = fpu_op(op, dbl, rm, a, b, c)
        res.append(r)
        fl |= f
    return lanes, res, fl


def cmd_gen(args):
    rng = random.Random(args.seed)
    stim = open(args.outdir + "/stim.txt", "w")
    exp = open(args.outdir + "/exp.txt", "w")
    n = 0
    for mixed in (False, True):
        for (op, uses_rm, ak, bk, ck) in OPS:
            for dbl in (0, 1):
                for rm in ((0, 1, 2, 3, 4) if uses_rm else (0,)):
                    for _ in range(args.per):
                        lanes, res, fl = gen_packet(rng, op, ak, bk, ck,
                                                    dbl, rm, mixed)
                        fields = [str(op), str(dbl), str(rm)]
                        for (a, b, c) in lanes:
                            fields += ["%016x" % a, "%016x" % b,
                                       "%016x" % c]
                        stim.write(" ".join(fields) + "\n")
                        exp.write(" ".join(["%016x" % r for r in res]) +
                                  " %02x\n" % fl)
                        n += 1
    stim.close()
    exp.close()
    print("generated %d packets" % n)


def cmd_check(args):
    stim = open(args.outdir + "/stim.txt").read().splitlines()
    exp = open(args.outdir + "/exp.txt").read().splitlines()
    out = open(args.outdir + "/out.txt").read().splitlines()
    if len(out) != len(exp):
        print("FAIL: %d results for %d vectors" % (len(out), len(exp)))
        return 1
    bad = 0
    per_op = {}
    shown = {}
    for i, (s, e, o) in enumerate(zip(stim, exp, out)):
        if e == o:
            continue
        bad += 1
        op = int(s.split()[0])
        per_op[op] = per_op.get(op, 0) + 1
        if shown.get(op, 0) < args.limit:
            shown[op] = shown.get(op, 0) + 1
            print("vector %d op=%d" % (i, op))
            print("  stim %s" % s)
            print("  exp  %s" % e)
            print("  got  %s" % o)
    print("checked %d vectors, %d mismatches" % (len(exp), bad))
    if per_op:
        print("mismatches by opcode: %s" % sorted(per_op.items()))
    return 1 if bad else 0


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("mode", choices=["gen", "check"])
    ap.add_argument("--outdir", default=".")
    ap.add_argument("--seed", type=int, default=20260401)
    ap.add_argument("--per", type=int, default=300)
    ap.add_argument("--limit", type=int, default=3)
    args = ap.parse_args()
    if args.mode == "gen":
        cmd_gen(args)
        return 0
    return cmd_check(args)


if __name__ == "__main__":
    sys.exit(main())
