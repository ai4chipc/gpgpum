// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- floating-point unit.
//
// Implements the RV64F / RV64D computational instructions that gpu_decode.sv
// routes to FU_FPU: add, sub, mul, div, sqrt, the four fused multiply-adds,
// sign injection, min/max, the three comparisons, every conversion and the
// bit moves plus fclass. Floating-point loads and stores are handled by the
// load/store unit.
//
// Structure
// ---------
// The unit owns **one** lane datapath and walks the NUM_LANES lanes of a slice
// one per step, so the arithmetic is shared instead of replicated. Division and
// square root are iterative (one quotient / root bit per cycle); every other
// operation is a single combinational step per lane.
//
// Representation
// --------------
// An operand is unpacked into `fop_t`: a sign, a signed exponent `e` and a
// SW = 53 bit integer significand `m` whose most significant bit is the
// implicit one for normals, such that the value is (-1)^s * m * 2^e. Single
// precision values are kept left-aligned in the same 53 bit field, which makes
// the add / multiply / round datapaths format independent; only the pack step
// and the special-case constants know the format.
//
// Rounding follows the RISC-V specification: RNE, RTZ, RDN, RUP and RMM, with
// subnormal results, signed zeros and the canonical quiet NaN. The accrued
// exception flags are NV, DZ, OF, UF and NX in bits 4..0, matching fflags.
//
// NaN boxing: a single-precision value in a 64-bit floating-point register must
// have its upper 32 bits set. A word that is not properly boxed is treated as a
// NaN, exactly as the specification requires.
module gpu_fpu
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  pkt_t in_pkt,
  input  logic in_valid,
  output logic in_ready,

  // rounding mode of the warp that issued the instruction
  input  logic [2:0] frm,

  output wb_t  out_wb,
  output logic out_valid,
  input  logic out_ready,

  // accrued flags of the instruction, valid with the beat that carries last
  output logic [4:0] out_flags,
  output logic       out_flags_valid,

  output logic err_unsupported
);

  // -------------------------------------------------------------------------
  // widths and constants
  // -------------------------------------------------------------------------
  localparam int SW    = 53;              // widest significand (double)
  localparam int WW    = 2*SW + 10;       // wide accumulator, 116 bits
  localparam int EXT_W = SW + 3;          // mantissa + guard + round + sticky head
  localparam int EXP_W = 16;              // signed exponent width
  localparam int QW    = SW + 3;          // quotient / root register
  localparam int RW    = SW + 7;          // remainder / radicand register
  // the lane counter walks the lanes of one slice, so it needs
  // $clog2(NUM_LANES) bits; SLICE_W is the width of the slice index and is
  // smaller than that when NUM_LANES is 8 or 16
  localparam int LANE_W = (NUM_LANES > 1) ? $clog2(NUM_LANES) : 1;

  localparam logic [2:0] RM_RNE = 3'd0;
  localparam logic [2:0] RM_RTZ = 3'd1;
  localparam logic [2:0] RM_RDN = 3'd2;
  localparam logic [2:0] RM_RUP = 3'd3;
  localparam logic [2:0] RM_RMM = 3'd4;

  localparam logic [4:0] FL_NV = 5'b10000;
  localparam logic [4:0] FL_DZ = 5'b01000;
  localparam logic [4:0] FL_OF = 5'b00100;
  localparam logic [4:0] FL_UF = 5'b00010;
  localparam logic [4:0] FL_NX = 5'b00001;

  typedef logic signed [EXP_W-1:0] exp_t;

  typedef struct packed {
    logic          s;
    exp_t          e;
    logic [SW-1:0] m;
    logic          zero;
    logic          inf;
    logic          nan;
    logic          snan;
  } fop_t;

  // -------------------------------------------------------------------------
  // unpack
  // -------------------------------------------------------------------------
  function automatic fop_t fu_unpack(input logic [63:0] b, input logic dbl);
    fop_t        o;
    exp_t        ev;
    o = '0;
    if (dbl) begin
      ev  = exp_t'({4'b0000, b[62:52]});
      o.s = b[63];
      o.m = {1'b1, b[51:0]};
      o.e = ev - exp_t'(1075);
      if (b[62:52] == 11'd0) begin
        o.m    = {1'b0, b[51:0]};
        o.e    = -exp_t'(1074);
        o.zero = (b[51:0] == 52'd0);
      end else if (b[62:52] == 11'h7FF) begin
        o.m    = '0;
        o.e    = '0;
        o.inf  = (b[51:0] == 52'd0);
        o.nan  = (b[51:0] != 52'd0);
        o.snan = (b[51:0] != 52'd0) && !b[51];
      end
    end else begin
      // a single-precision value must be NaN-boxed in a 64-bit register
      if (b[63:32] != 32'hFFFF_FFFF) begin
        o.s    = b[31];
        o.nan  = 1'b1;
        o.snan = 1'b0;
      end else begin
        ev  = exp_t'({8'h00, b[30:23]});
        o.s = b[31];
        o.m = {1'b1, b[22:0], 29'd0};
        o.e = ev - exp_t'(179);
        if (b[30:23] == 8'd0) begin
          o.m    = {1'b0, b[22:0], 29'd0};
          o.e    = -exp_t'(178);
          o.zero = (b[22:0] == 23'd0);
        end else if (b[30:23] == 8'hFF) begin
          o.m    = '0;
          o.e    = '0;
          o.inf  = (b[22:0] == 23'd0);
          o.nan  = (b[22:0] != 23'd0);
          o.snan = (b[22:0] != 23'd0) && !b[22];
        end
      end
    end
    return o;
  endfunction

  function automatic logic [63:0] fu_qnan(input logic dbl);
    return dbl ? 64'h7FF8_0000_0000_0000 : 64'hFFFF_FFFF_7FC0_0000;
  endfunction

  function automatic logic [63:0] fu_inf(input logic s, input logic dbl);
    if (dbl) return {s, 11'h7FF, 52'd0};
    return {32'hFFFF_FFFF, s, 8'hFF, 23'd0};
  endfunction

  function automatic logic [63:0] fu_zero(input logic s, input logic dbl);
    if (dbl) return {s, 63'd0};
    return {32'hFFFF_FFFF, s, 31'd0};
  endfunction

  function automatic logic [63:0] fu_maxnorm(input logic s, input logic dbl);
    if (dbl) return {s, 11'h7FE, {52{1'b1}}};
    return {32'hFFFF_FFFF, s, 8'hFE, {23{1'b1}}};
  endfunction

  // -------------------------------------------------------------------------
  // right shift that reports whether anything was shifted out
  // -------------------------------------------------------------------------
  function automatic logic [WW:0] fu_shr(input logic [WW-1:0] v, input logic [EXP_W-1:0] d);
    logic [WW:0]   r;
    logic [WW-1:0] mask;
    if (d >= EXP_W'(WW)) begin
      r = {(|v), {WW{1'b0}}};
    end else begin
      mask = ({{(WW-1){1'b0}}, 1'b1} << d) - {{(WW-1){1'b0}}, 1'b1};
      r    = {|(v & mask), v >> d};
    end
    return r;
  endfunction

  // -------------------------------------------------------------------------
  // normalise, round and pack
  //
  // The wide value is `w * 2^e`, magnitude only. The result format is selected
  // by `dbl`; the significand width of that format is 53 or 24. Returns
  // {flags[4:0], bits[63:0]}.
  // -------------------------------------------------------------------------
  function automatic logic [68:0] fu_round_pack(
      input logic          s,
      input logic [WW-1:0] w,
      input exp_t          e,
      input logic          stk_in,
      input logic          dbl,
      input logic [2:0]    rm);
    logic [4:0]      fl;
    logic [63:0]     bits;
    logic [EXP_W-1:0] p;
    logic [EXP_W-1:0] shl;
    logic [WW-1:0]   wn;
    exp_t            e2;
    exp_t            bx;
    exp_t            bxv;
    exp_t            bias;
    logic [EXT_W-1:0] ext;
    logic [EXT_W-1:0] ext2;
    logic [EXP_W-1:0] swt;
    logic [EXP_W-1:0] lsb_pos;
    logic [EXP_W-1:0] sub_sh;
    logic [EXP_W-1:0] ash;
    logic            stk;
    logic            stk2;
    logic            lsb, g, r, inexact, inc;
    logic [SW:0]     sig;
    logic [SW:0]     m;
    logic [EXT_W-1:0] extu;
    logic [SW:0]     sigu;
    logic            stku, incu, tiny;

    fl      = 5'd0;
    bits    = 64'd0;
    swt     = dbl ? EXP_W'(53) : EXP_W'(24);
    bias    = dbl ? exp_t'(1023) : exp_t'(127);
    p       = '0;
    shl     = '0;
    wn      = '0;
    e2      = '0;
    bx      = '0;
    bxv     = '0;
    ext     = '0;
    ext2    = '0;
    lsb_pos = '0;
    sub_sh  = '0;
    ash     = '0;
    stk     = 1'b0;
    stk2    = 1'b0;
    lsb     = 1'b0;
    g       = 1'b0;
    r       = 1'b0;
    inexact = 1'b0;
    inc     = 1'b0;
    sig     = '0;
    m       = '0;
    extu    = '0;
    sigu    = '0;
    stku    = 1'b0;
    incu    = 1'b0;
    tiny    = 1'b0;

    if (w == '0) begin
      if (!stk_in) return {5'd0, fu_zero(s, dbl)};
      // a tiny non-zero magnitude: it can only round to zero or to the
      // smallest subnormal
      inc = (rm == RM_RDN) ? s : ((rm == RM_RUP) ? ~s : 1'b0);
      return {FL_NX | FL_UF, fu_zero(s, dbl) | {63'd0, inc}};
    end

    // position of the most significant set bit, then normalise it to WW-1
    for (int i = 0; i < WW; i++) if (w[i]) p = EXP_W'(i);
    shl = EXP_W'(WW - 1) - p;
    wn  = w << shl;
    e2  = e - exp_t'(shl);

    // biased exponent of the normalised value
    bx = e2 + exp_t'(WW - 1) + bias;

    ext     = wn[WW-1 -: EXT_W];
    lsb_pos = EXP_W'(EXT_W) - swt - EXP_W'(2);
    stk     = stk_in | (|wn[WW-EXT_W-1:0]);

    // Tininess is detected after rounding with an unbounded exponent, which
    // can only differ from the plain exponent when bx is exactly zero.
    if (bx == exp_t'(0)) begin
      extu = ext;
      stku = stk;
      if (lsb_pos != '0) begin
        stku = stku | (|(extu & (({{(EXT_W-1){1'b0}}, 1'b1} << lsb_pos) - {{(EXT_W-1){1'b0}}, 1'b1})));
        extu = extu >> lsb_pos;
      end
      case (rm)
        RM_RNE:  incu = extu[1] & (extu[0] | stku | extu[2]);
        RM_RTZ:  incu = 1'b0;
        RM_RDN:  incu = s & (extu[1] | extu[0] | stku);
        RM_RUP:  incu = ~s & (extu[1] | extu[0] | stku);
        RM_RMM:  incu = extu[1];
        default: incu = 1'b0;
      endcase
      // the carry of the target significand lands on bit swt, not on bit SW
      sigu = {1'b0, extu[SW+1:2]} + {{SW{1'b0}}, incu};
      tiny = !sigu[6'(swt)];   // swt is 24 or 53, so a 6 bit index is enough
    end else begin
      tiny = (bx < exp_t'(0));
    end

    // subnormal results must lose precision before rounding
    if (bx <= exp_t'(0)) begin
      if (bx <= -exp_t'(EXT_W)) sub_sh = EXP_W'(EXT_W);
      else                       sub_sh = EXP_W'(exp_t'(1) - bx);
      if (sub_sh >= EXP_W'(EXT_W)) begin
        stk2 = stk | (|ext);
        ext2 = '0;
      end else begin
        stk2 = stk | (|(ext & (({{(EXT_W-1){1'b0}}, 1'b1} << sub_sh) - {{(EXT_W-1){1'b0}}, 1'b1})));
        ext2 = ext >> sub_sh;
      end
      bxv = exp_t'(0);
    end else begin
      ext2 = ext;
      stk2 = stk;
      bxv  = bx;
    end

    // drop the bits below the target significand into the sticky bit; the
    // significand then occupies ext2[swt+1:2], guard is bit 1 and round bit 0
    if (lsb_pos != '0) begin
      stk2 = stk2 | (|(ext2 & (({{(EXT_W-1){1'b0}}, 1'b1} << lsb_pos) - {{(EXT_W-1){1'b0}}, 1'b1})));
      ext2 = ext2 >> lsb_pos;
    end

    lsb     = ext2[2];
    g       = ext2[1];
    r       = ext2[0];
    inexact = g | r | stk2;

    case (rm)
      RM_RNE:  inc = g & (r | stk2 | lsb);
      RM_RTZ:  inc = 1'b0;
      RM_RDN:  inc = s & (g | r | stk2);
      RM_RUP:  inc = ~s & (g | r | stk2);
      RM_RMM:  inc = g;
      default: inc = 1'b0;
    endcase

    // ext2[SW+1:2] holds the significand right-aligned; left-align it so that
    // the packing step can use fixed slices
    sig = {1'b0, ext2[SW+1:2]} + {{SW{1'b0}}, inc};
    ash = EXP_W'(SW) - swt;
    m   = sig << ash;

    if (m[SW]) begin
      m   = m >> 1;
      bxv = bxv + exp_t'(1);
    end
    if ((bxv == exp_t'(0)) && m[SW-1]) bxv = exp_t'(1);

    if (inexact) fl = fl | FL_NX;
    if (tiny && inexact) fl = fl | FL_UF;

    if (bxv >= (dbl ? exp_t'(2047) : exp_t'(255))) begin
      fl = fl | FL_OF | FL_NX;
      if ((rm == RM_RTZ) || ((rm == RM_RDN) && !s) || ((rm == RM_RUP) && s))
        bits = fu_maxnorm(s, dbl);
      else
        bits = fu_inf(s, dbl);
      return {fl, bits};
    end

    if (dbl) bits = {s, bxv[10:0], m[51:0]};
    else     bits = {32'hFFFF_FFFF, s, bxv[7:0], m[51:29]};
    return {fl, bits};
  endfunction

  // -------------------------------------------------------------------------
  // magnitude comparison of two unpacked operands
  // returns 0 = a > b, 1 = a < b, 2 = a == b, 3 = unordered
  // -------------------------------------------------------------------------
  function automatic logic [1:0] fu_cmp(input fop_t a, input fop_t b);
    if (a.nan || b.nan) return 2'd3;
    if (a.zero && b.zero) return 2'd2;
    if (a.inf && b.inf) return (a.s == b.s) ? 2'd2 : (a.s ? 2'd1 : 2'd0);
    if (a.inf) return a.s ? 2'd1 : 2'd0;
    if (b.inf) return b.s ? 2'd0 : 2'd1;
    if (a.zero) return b.s ? 2'd0 : 2'd1;
    if (b.zero) return a.s ? 2'd1 : 2'd0;
    if (a.s != b.s) return a.s ? 2'd1 : 2'd0;
    if (a.e != b.e) return ((a.e < b.e) != a.s) ? 2'd1 : 2'd0;
    if (a.m != b.m) return ((a.m < b.m) != a.s) ? 2'd1 : 2'd0;
    return 2'd2;
  endfunction

  // -------------------------------------------------------------------------
  // registers
  // -------------------------------------------------------------------------
  logic              busy_q;
  logic              out_valid_q;
  pkt_t              pkt_q;
  logic [2:0]        rm_q;
  logic [LANE_W-1:0] lane_q;
  logic [NUM_LANES*XLEN-1:0] res_q;
  logic [4:0]        flags_q;

  // iterative divide / square root
  logic              it_active_q;
  logic              it_sqrt_q;
  logic [EXP_W-1:0]  it_cnt_q;
  logic [2*SW+1:0]   it_d_q;
  logic [SW-1:0]     it_b_q;
  logic [RW-1:0]     it_r_q;
  logic [RW-1:0]     it_t_q;
  logic [QW-1:0]     it_q_q;
  exp_t              it_e_q;
  logic              it_sign_q;
  logic              it_dbl_q;

  assign in_ready = !busy_q;

  // -------------------------------------------------------------------------
  // lane operands
  // -------------------------------------------------------------------------
  logic [63:0] a_bits, b_bits, c_bits;
  assign a_bits = pkt_q.src1[lane_q*XLEN +: 64];
  assign b_bits = pkt_q.src2[lane_q*XLEN +: 64];
  assign c_bits = pkt_q.src3[lane_q*XLEN +: 64];

  // -------------------------------------------------------------------------
  // lane datapath
  // -------------------------------------------------------------------------
  logic [63:0]     lane_res;
  logic [4:0]      lane_flags;
  logic            lane_iter_start;
  logic [2*SW+1:0] iter_d;
  logic [SW-1:0]   iter_b;
  exp_t            iter_e;
  logic            iter_sqrt;
  logic            iter_sign;

  always_comb begin
    fop_t            a, b, c;
    logic [68:0]     rp;
    logic [WW-1:0]   wa, wc, wr;
    logic [WW:0]     sa, sb, sc;
    exp_t            ea, eb, ec, em;
    logic [WW-1:0]   ma, mb, mc;
    logic            stk_r;
    logic            s_r;
    logic [2*SW-1:0] prod;
    logic [EXP_W-1:0] ip;
    exp_t            ie;
    logic [2*SW+1:0] nval;
    exp_t            t1, two_k;
    logic [EXP_W-1:0] nsh;
    logic [1:0]      cmp;
    logic            dbl;
    logic            pneg, cneg;
    logic            neg;
    logic            is_signed, wide;
    logic [63:0]     uv, mag, rmag;
    logic            inc, f2i_nx, f2i_big, ovf;
    logic [EXP_W-1:0] pa, pb;
    logic [SW-1:0]   am, bm;
    int              sa_i, sb_i;
    exp_t            ea2;
    logic [EXP_W-1:0] rs;
    logic [SW:0]     mm;
    logic            sa2, sb2, sg;
    logic            fg, fstk;

    lane_res        = 64'd0;
    lane_flags      = 5'd0;
    lane_iter_start = 1'b0;
    iter_d          = '0;
    iter_b          = '0;
    iter_e          = '0;
    iter_sqrt       = 1'b0;
    iter_sign       = 1'b0;
    a = '0; b = '0; c = '0;
    rp = '0;
    wa = '0; wc = '0; wr = '0;
    sa = '0; sb = '0; sc = '0;
    ea = '0; eb = '0; ec = '0; em = '0;
    ma = '0; mb = '0; mc = '0;
    stk_r = 1'b0;
    s_r   = 1'b0;
    prod  = '0;
    ip    = '0;
    ie    = '0;
    nval  = '0;
    t1    = '0;
    two_k = '0;
    nsh   = '0;
    cmp   = 2'd0;
    dbl   = pkt_q.fp_d;
    pneg  = 1'b0;
    cneg  = 1'b0;
    neg   = 1'b0;
    is_signed = 1'b0;
    wide      = 1'b0;
    uv   = 64'd0;
    mag  = 64'd0;
    rmag = 64'd0;
    inc  = 1'b0;
    f2i_nx = 1'b0;
    f2i_big = 1'b0;
    pa = '0; pb = '0; am = '0; bm = '0;
    sa_i = 0; sb_i = 0; ea2 = '0;
    ovf  = 1'b0;
    rs   = '0;
    mm   = '0;
    sa2  = 1'b0;
    sb2  = 1'b0;

    case (pkt_q.op)
      // ---------------------------------------------------------------- add
      FPU_ADD, FPU_SUB: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        if (pkt_q.op == FPU_SUB) b.s = ~b.s;
        if (a.nan || b.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = (a.snan || b.snan) ? FL_NV : 5'd0;
        end else if (a.inf && b.inf) begin
          if (a.s == b.s) lane_res = fu_inf(a.s, dbl);
          else begin
            lane_res   = fu_qnan(dbl);
            lane_flags = FL_NV;
          end
        end else if (a.inf) begin
          lane_res = fu_inf(a.s, dbl);
        end else if (b.inf) begin
          lane_res = fu_inf(b.s, dbl);
        end else if (a.zero && b.zero) begin
          // the sign of a zero sum follows the rounding mode
          if (a.s == b.s) lane_res = fu_zero(a.s, dbl);
          else            lane_res = fu_zero((rm_q == RM_RDN), dbl);
        end else if (a.zero) begin
          lane_res = b_bits;
          if (pkt_q.op == FPU_SUB)
            lane_res[dbl ? 63 : 31] = ~lane_res[dbl ? 63 : 31];
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else if (b.zero) begin
          lane_res = a_bits;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else begin
          // one bit of headroom is left so that the sum cannot carry out of
          // the wide accumulator
          ma = {1'b0, a.m, {(WW-SW-1){1'b0}}};
          mb = {1'b0, b.m, {(WW-SW-1){1'b0}}};
          ea = a.e - exp_t'(WW-SW-1);
          eb = b.e - exp_t'(WW-SW-1);
          em = (ea > eb) ? ea : eb;
          sa = fu_shr(ma, EXP_W'(em - ea));
          sb = fu_shr(mb, EXP_W'(em - eb));
          if (a.s == b.s) begin
            wr    = sa[WW-1:0] + sb[WW-1:0];
            stk_r = sa[WW] | sb[WW];
            s_r   = a.s;
          end else if (sa[WW-1:0] > sb[WW-1:0]) begin
            wr    = sa[WW-1:0] - sb[WW-1:0] - {{(WW-1){1'b0}}, (sb[WW] & ~sa[WW])};
            stk_r = sa[WW] | sb[WW];
            s_r   = a.s;
          end else if (sb[WW-1:0] > sa[WW-1:0]) begin
            wr    = sb[WW-1:0] - sa[WW-1:0] - {{(WW-1){1'b0}}, (sa[WW] & ~sb[WW])};
            stk_r = sa[WW] | sb[WW];
            s_r   = b.s;
          end else begin
            wr    = '0;
            stk_r = sa[WW] | sb[WW];
            if (sa[WW] ^ sb[WW]) s_r = sa[WW] ? a.s : b.s;
            else                 s_r = (rm_q == RM_RDN);
          end
          rp = fu_round_pack(s_r, wr, em, stk_r, dbl, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      // ---------------------------------------------------------------- mul
      FPU_MUL: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        if (a.nan || b.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = (a.snan || b.snan) ? FL_NV : 5'd0;
        end else if ((a.inf && b.zero) || (b.inf && a.zero)) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = FL_NV;
        end else if (a.inf || b.inf) begin
          lane_res = fu_inf(a.s ^ b.s, dbl);
        end else if (a.zero || b.zero) begin
          lane_res = fu_zero(a.s ^ b.s, dbl);
        end else begin
          prod  = a.m * b.m;
          // the product is placed at the top of the wide accumulator, which is
          // what the exponent below assumes
          wr    = {prod, {(WW-2*SW){1'b0}}};
          em    = a.e + b.e - exp_t'(WW - 2*SW);
          rp    = fu_round_pack(a.s ^ b.s, wr, em, 1'b0, dbl, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      // ------------------------------------------------------------- divide
      FPU_DIV: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        if (a.nan || b.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = (a.snan || b.snan) ? FL_NV : 5'd0;
        end else if (a.inf && b.inf) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = FL_NV;
        end else if (b.zero) begin
          if (a.zero) begin
            lane_res   = fu_qnan(dbl);
            lane_flags = FL_NV;
          end else begin
            lane_res   = fu_inf(a.s ^ b.s, dbl);
            lane_flags = FL_DZ;
          end
        end else if (a.inf) begin
          lane_res = fu_inf(a.s ^ b.s, dbl);
        end else if (b.inf) begin
          lane_res = fu_zero(a.s ^ b.s, dbl);
        end else if (a.zero) begin
          lane_res = fu_zero(a.s ^ b.s, dbl);
        end else begin
          // both significands are normalised first: with a subnormal operand
          // the raw ratio can be far outside the 56 bit quotient register
          for (int i = 0; i < SW; i++) if (a.m[i]) pa = EXP_W'(i);
          for (int i = 0; i < SW; i++) if (b.m[i]) pb = EXP_W'(i);
          sa_i = SW - 1 - int'(pa);
          sb_i = SW - 1 - int'(pb);
          am   = a.m << sa_i;
          bm   = b.m << sb_i;
          lane_iter_start = 1'b1;
          iter_sqrt       = 1'b0;
          iter_sign       = a.s ^ b.s;
          iter_d          = {am, {(SW+2){1'b0}}};
          iter_b          = bm;
          iter_e          = a.e - exp_t'(sa_i) - b.e + exp_t'(sb_i)
                            - exp_t'(SW + 2) - exp_t'(WW - QW);
        end
      end

      // ---------------------------------------------------------- square root
      FPU_SQRT: begin
        a = fu_unpack(a_bits, dbl);
        if (a.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = a.snan ? FL_NV : 5'd0;
        end else if (a.zero) begin
          lane_res = fu_zero(a.s, dbl);
        end else if (a.s) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = FL_NV;
        end else if (a.inf) begin
          lane_res = fu_inf(1'b0, dbl);
        end else begin
          for (int i = 0; i < SW; i++) if (a.m[i]) pa = EXP_W'(i);
          sa_i  = SW - 1 - int'(pa);
          am    = a.m << sa_i;
          ea2   = a.e - exp_t'(sa_i);
          t1    = ea2 - exp_t'(SW + 1);
          two_k = t1[0] ? (t1 - exp_t'(1)) : t1;
          nsh   = EXP_W'(ea2 - two_k);
          nval  = {{(SW+2){1'b0}}, am} << nsh;
          lane_iter_start = 1'b1;
          iter_sqrt       = 1'b1;
          iter_sign       = 1'b0;
          iter_d          = nval;
          iter_b          = '0;
          iter_e          = (two_k >>> 1) - exp_t'(WW - SW - 1);
        end
      end

      // ------------------------------------------------------- fused multiply
      FPU_FMA, FPU_FMS, FPU_FNMA, FPU_FNMS: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        c = fu_unpack(c_bits, dbl);
        pneg = (pkt_q.op == FPU_FNMA) || (pkt_q.op == FPU_FNMS);
        cneg = (pkt_q.op == FPU_FMS)  || (pkt_q.op == FPU_FNMS);
        // negating the product means negating exactly one factor
        if (pneg) a.s = ~a.s;
        if (cneg) c.s = ~c.s;
        if (a.nan || b.nan || c.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = (a.snan || b.snan || c.snan) ? FL_NV : 5'd0;
        end else if ((a.inf && b.zero) || (b.inf && a.zero)) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = FL_NV;
        end else if (a.inf || b.inf) begin
          if (c.inf && (c.s != (a.s ^ b.s))) begin
            lane_res   = fu_qnan(dbl);
            lane_flags = FL_NV;
          end else begin
            lane_res = fu_inf(a.s ^ b.s, dbl);
          end
        end else if (c.inf) begin
          lane_res = fu_inf(c.s, dbl);
        end else if ((a.zero || b.zero) && c.zero) begin
          if ((a.s ^ b.s) == c.s) lane_res = fu_zero(c.s, dbl);
          else                    lane_res = fu_zero((rm_q == RM_RDN), dbl);
        end else if (a.zero || b.zero) begin
          lane_res = c_bits;
          if (cneg) lane_res[dbl ? 63 : 31] = ~lane_res[dbl ? 63 : 31];
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else begin
          // the product is exact, so the whole sum is rounded once
          prod = a.m * b.m;
          wa   = {1'b0, prod, {(WW-2*SW-1){1'b0}}};
          ea   = a.e + b.e - exp_t'(WW - 2*SW - 1);
          wc   = {1'b0, c.m, {(WW-SW-1){1'b0}}};
          ec   = c.e - exp_t'(WW-SW-1);
          em   = (ea > ec) ? ea : ec;
          sa   = fu_shr(wa, EXP_W'(em - ea));
          sc   = fu_shr(wc, EXP_W'(em - ec));
          if ((a.s ^ b.s) == c.s) begin
            wr    = sa[WW-1:0] + sc[WW-1:0];
            stk_r = sa[WW] | sc[WW];
            s_r   = c.s;
          end else if (sa[WW-1:0] > sc[WW-1:0]) begin
            wr    = sa[WW-1:0] - sc[WW-1:0] - {{(WW-1){1'b0}}, (sc[WW] & ~sa[WW])};
            stk_r = sa[WW] | sc[WW];
            s_r   = a.s ^ b.s;
          end else if (sc[WW-1:0] > sa[WW-1:0]) begin
            wr    = sc[WW-1:0] - sa[WW-1:0] - {{(WW-1){1'b0}}, (sa[WW] & ~sc[WW])};
            stk_r = sa[WW] | sc[WW];
            s_r   = c.s;
          end else begin
            wr    = '0;
            stk_r = sa[WW] | sc[WW];
            if (sa[WW] ^ sc[WW]) s_r = sa[WW] ? (a.s ^ b.s) : c.s;
            else                 s_r = (rm_q == RM_RDN);
          end
          rp = fu_round_pack(s_r, wr, em, stk_r, dbl, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      // ------------------------------------------------------- sign injection
      FPU_SGNJ, FPU_SGNJN, FPU_SGNJX: begin
        sa2 = dbl ? a_bits[63] : a_bits[31];
        sb2 = dbl ? b_bits[63] : b_bits[31];
        if (pkt_q.op == FPU_SGNJ)       sg = sb2;
        else if (pkt_q.op == FPU_SGNJN) sg = ~sb2;
        else                            sg = sa2 ^ sb2;
        if (dbl) lane_res = {sg, a_bits[62:0]};
        else     lane_res = {32'hFFFF_FFFF, sg, a_bits[30:0]};
      end

      // ----------------------------------------------------------- min / max
      FPU_MIN, FPU_MAX: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        cmp = fu_cmp(a, b);
        if (a.nan && b.nan) begin
          lane_res   = fu_qnan(dbl);
          lane_flags = (a.snan || b.snan) ? FL_NV : 5'd0;
        end else if (a.nan) begin
          lane_res   = b_bits;
          lane_flags = a.snan ? FL_NV : 5'd0;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else if (b.nan) begin
          lane_res   = a_bits;
          lane_flags = b.snan ? FL_NV : 5'd0;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else if (a.zero && b.zero) begin
          // min(-0,+0) = -0 and max(-0,+0) = +0
          if (pkt_q.op == FPU_MIN) lane_res = fu_zero(a.s | b.s, dbl);
          else                     lane_res = fu_zero(a.s & b.s, dbl);
        end else if (cmp == 2'd2) begin
          lane_res = a_bits;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else if ((cmp == 2'd1) == (pkt_q.op == FPU_MIN)) begin
          lane_res = a_bits;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end else begin
          lane_res = b_bits;
          if (!dbl) lane_res[63:32] = 32'hFFFF_FFFF;
        end
      end

      // ---------------------------------------------------------- comparisons
      FPU_EQ, FPU_LT, FPU_LE: begin
        a = fu_unpack(a_bits, dbl);
        b = fu_unpack(b_bits, dbl);
        cmp = fu_cmp(a, b);
        if (cmp == 2'd3) begin
          // feq is a quiet comparison; flt and fle signal on any NaN
          lane_res   = 64'd0;
          lane_flags = (pkt_q.op == FPU_EQ) ? 5'd0 : FL_NV;
        end else begin
          case (pkt_q.op)
            FPU_EQ:  lane_res = {63'd0, (cmp == 2'd2)};
            FPU_LT:  lane_res = {63'd0, (cmp == 2'd1)};
            default: lane_res = {63'd0, (cmp == 2'd1) || (cmp == 2'd2)};
          endcase
        end
      end

      // ----------------------------------------------------- integer -> float
      FPU_CVT_W_S, FPU_CVT_WU_S, FPU_CVT_L_S, FPU_CVT_LU_S: begin
        case (pkt_q.op)
          FPU_CVT_W_S: begin
            neg = a_bits[31];
            uv  = {32'd0, neg ? (~a_bits[31:0] + 32'd1) : a_bits[31:0]};
          end
          FPU_CVT_WU_S: begin
            neg = 1'b0;
            uv  = {32'd0, a_bits[31:0]};
          end
          FPU_CVT_L_S: begin
            neg = a_bits[63];
            uv  = neg ? (~a_bits + 64'd1) : a_bits;
          end
          default: begin
            neg = 1'b0;
            uv  = a_bits;
          end
        endcase
        if (uv == 64'd0) begin
          lane_res = fu_zero(1'b0, dbl);
        end else begin
          for (int i = 0; i < 64; i++) if (uv[i]) ip = EXP_W'(i);
          wr = {{(WW-64){1'b0}}, uv} << (WW - 1 - int'(ip));
          ie = -exp_t'(WW - 1 - int'(ip));
          rp = fu_round_pack(neg, wr, ie, 1'b0, dbl, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      // ----------------------------------------------------- float -> integer
      FPU_CVT_S_W, FPU_CVT_S_WU, FPU_CVT_S_L, FPU_CVT_S_LU: begin
        a = fu_unpack(a_bits, dbl);
        is_signed = (pkt_q.op == FPU_CVT_S_W) || (pkt_q.op == FPU_CVT_S_L);
        wide      = (pkt_q.op == FPU_CVT_S_L) || (pkt_q.op == FPU_CVT_S_LU);
        if (a.nan) begin
          lane_res   = is_signed ? (wide ? 64'h7FFF_FFFF_FFFF_FFFF : 64'h0000_0000_7FFF_FFFF)
                                 : 64'hFFFF_FFFF_FFFF_FFFF;
          lane_flags = FL_NV;
        end else if (a.inf) begin
          if (a.s) lane_res = is_signed ? (wide ? 64'h8000_0000_0000_0000 : 64'hFFFF_FFFF_8000_0000)
                                         : 64'd0;
          else     lane_res = is_signed ? (wide ? 64'h7FFF_FFFF_FFFF_FFFF : 64'h0000_0000_7FFF_FFFF)
                                         : 64'hFFFF_FFFF_FFFF_FFFF;
          lane_flags = FL_NV;
        end else if (a.zero) begin
          lane_res = 64'd0;
        end else begin
          // round the magnitude to an integer
          if (a.e >= exp_t'(0)) begin
            if (a.e > exp_t'(11)) begin
              mag     = 64'hFFFF_FFFF_FFFF_FFFF;
              f2i_big = 1'b1;
            end else begin
              mag = {11'd0, a.m} << a.e[5:0];
            end
            rmag = mag;
          end else begin
            rs   = EXP_W'(-a.e);
            mm   = {1'b0, a.m};
            if (rs >= EXP_W'(SW+1)) begin
              // the whole significand is below the integer point
              fg   = 1'b0;
              fstk = 1'b1;
              mm   = '0;
            end else begin
              fg   = mm[rs - 1];
              fstk = |(mm & (({{SW{1'b0}}, 1'b1} << (rs - 1)) - {{SW{1'b0}}, 1'b1}));
              mm   = mm >> rs;
            end
            mag = {10'd0, mm[SW:0]};
            case (rm_q)
              RM_RNE:  inc = fg & (fstk | mm[0]);
              RM_RTZ:  inc = 1'b0;
              RM_RDN:  inc = a.s & (fg | fstk);
              RM_RUP:  inc = ~a.s & (fg | fstk);
              RM_RMM:  inc = fg;
              default: inc = 1'b0;
            endcase
            rmag = mag + {63'd0, inc};
            f2i_nx = fg | fstk;
          end
          // range check and saturation
          ovf = f2i_big;
          if (wide) begin
            if (is_signed) begin
              if (!a.s && (rmag > 64'h7FFF_FFFF_FFFF_FFFF)) ovf = 1'b1;
              if (a.s  && (rmag > 64'h8000_0000_0000_0000)) ovf = 1'b1;
              lane_res = a.s ? (~rmag + 64'd1) : rmag;
            end else begin
              if (a.s && (rmag != 64'd0)) ovf = 1'b1;
              lane_res = a.s ? 64'd0 : rmag;
            end
          end else begin
            if (is_signed) begin
              if (!a.s && (rmag > 64'h7FFF_FFFF)) ovf = 1'b1;
              if (a.s  && (rmag > 64'h8000_0000)) ovf = 1'b1;
              lane_res = a.s ? (~rmag + 64'd1) : rmag;
              lane_res = {{32{lane_res[31]}}, lane_res[31:0]};
            end else begin
              if (!a.s && (rmag > 64'hFFFF_FFFF)) ovf = 1'b1;
              if (a.s  && (rmag != 64'd0)) ovf = 1'b1;
              lane_res = a.s ? 64'd0 : {32'd0, rmag[31:0]};
              lane_res = {{32{lane_res[31]}}, lane_res[31:0]};
            end
          end
          if (ovf) begin
            // an out of range conversion raises NV only, as SoftFloat does
            lane_flags = FL_NV;
            if (wide) begin
              if (is_signed) lane_res = a.s ? 64'h8000_0000_0000_0000 : 64'h7FFF_FFFF_FFFF_FFFF;
              else          lane_res = a.s ? 64'd0 : 64'hFFFF_FFFF_FFFF_FFFF;
            end else begin
              if (is_signed) lane_res = a.s ? 64'hFFFF_FFFF_8000_0000 : 64'h0000_0000_7FFF_FFFF;
              else          lane_res = a.s ? 64'd0 : 64'hFFFF_FFFF_FFFF_FFFF;
            end
          end else if (f2i_nx) begin
            lane_flags = FL_NX;
          end
        end
      end

      // ------------------------------------------------------ double <-> single
      FPU_CVT_S_D: begin
        a = fu_unpack(a_bits, 1'b1);
        if (a.nan) begin
          lane_res   = fu_qnan(1'b0);
          lane_flags = a.snan ? FL_NV : 5'd0;
        end else if (a.inf) begin
          lane_res = fu_inf(a.s, 1'b0);
        end else if (a.zero) begin
          lane_res = fu_zero(a.s, 1'b0);
        end else begin
          wr = {a.m, {(WW-SW){1'b0}}};
          rp = fu_round_pack(a.s, wr, a.e - exp_t'(WW-SW), 1'b0, 1'b0, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      FPU_CVT_D_S: begin
        a = fu_unpack(a_bits, 1'b0);
        if (a.nan) begin
          lane_res   = fu_qnan(1'b1);
          lane_flags = a.snan ? FL_NV : 5'd0;
        end else if (a.inf) begin
          lane_res = fu_inf(a.s, 1'b1);
        end else if (a.zero) begin
          lane_res = fu_zero(a.s, 1'b1);
        end else begin
          // widening is exact
          wr = {a.m, {(WW-SW){1'b0}}};
          rp = fu_round_pack(a.s, wr, a.e - exp_t'(WW-SW), 1'b0, 1'b1, rm_q);
          lane_res   = rp[63:0];
          lane_flags = rp[68:64];
        end
      end

      // ------------------------------------------------------------ bit moves
      FPU_MV_X_F: begin
        if (dbl) lane_res = a_bits;
        else     lane_res = {{32{a_bits[31]}}, a_bits[31:0]};
      end

      FPU_MV_F_X: begin
        if (dbl) lane_res = a_bits;
        else     lane_res = {32'hFFFF_FFFF, a_bits[31:0]};
      end

      FPU_CLASS: begin
        a = fu_unpack(a_bits, dbl);
        if (a.nan)           lane_res = a.snan ? 64'h100 : 64'h200; // bits 8 / 9
        else if (a.inf)      lane_res = a.s ? 64'h01 : 64'h80;      // bits 0 / 7
        else if (a.zero)     lane_res = a.s ? 64'h08 : 64'h10;      // bits 3 / 4
        else if (!a.m[SW-1]) lane_res = a.s ? 64'h04 : 64'h20;      // bits 2 / 5
        else                 lane_res = a.s ? 64'h02 : 64'h40;      // bits 1 / 6
      end

      default: begin
        lane_res = 64'd0;
      end
    endcase
  end

  // -------------------------------------------------------------------------
  // iterative divide / square root
  // -------------------------------------------------------------------------
  logic [RW-1:0]   it_rnext;
  logic [RW-1:0]   it_tnext;
  logic [QW-1:0]   it_qnext;
  logic [RW-1:0]   it_rf;
  logic [RW-1:0]   it_tf;
  logic [QW-1:0]   it_qf;
  logic [RW:0]     cand;
  logic [WW-1:0]   it_w;
  logic            it_stk;
  logic [68:0]     it_rp;

  always_comb begin
    it_rnext = '0;
    it_tnext = '0;
    it_qnext = '0;
    cand     = '0;

    if (it_sqrt_q) begin
      // digit-by-digit square root, one bit pair per cycle
      // the radicand register never exceeds 2**57, so its top two bits are
      // always zero and may be dropped by the two bit shift
      it_tnext = {it_t_q[RW-3:0], it_d_q[2*SW+1], it_d_q[2*SW]};
      it_rnext = {it_r_q[RW-2:0], 1'b0};
      // the trial value is 4*Q+1, where Q is the root accumulated so far
      cand     = {3'b000, it_q_q, 2'b01};
      it_qnext = {it_q_q[QW-2:0], 1'b0};
      if ({1'b0, it_tnext} >= cand) begin
        it_tnext = it_tnext - cand[RW-1:0];
        it_qnext = {it_q_q[QW-2:0], 1'b1};
      end
    end else begin
      // restoring division, most significant dividend bit first
      it_rnext = {it_r_q[RW-2:0], it_d_q[2*SW+1]};
      it_qnext = {it_q_q[QW-2:0], 1'b0};
      if (it_rnext >= {{(RW-SW){1'b0}}, it_b_q}) begin
        it_rnext = it_rnext - {{(RW-SW){1'b0}}, it_b_q};
        it_qnext = {it_q_q[QW-2:0], 1'b1};
      end
    end

    // the final iteration has not been committed to the registers yet, so the
    // rounding step looks at the next-state values on the last cycle
    it_rf = (it_cnt_q == EXP_W'(1)) ? it_rnext : it_r_q;
    it_tf = (it_cnt_q == EXP_W'(1)) ? it_tnext : it_t_q;
    it_qf = (it_cnt_q == EXP_W'(1)) ? it_qnext : it_q_q;

    // the quotient / root is placed at the top of the wide accumulator
    if (it_sqrt_q) it_w = {it_qf[SW:0], {(WW-SW-1){1'b0}}};
    else           it_w = {it_qf[QW-1:0], {(WW-QW){1'b0}}};
    it_stk = it_sqrt_q ? (it_tf != '0) : (it_rf != '0);
    it_rp  = fu_round_pack(it_sign_q, it_w, it_e_q, it_stk, it_dbl_q, rm_q);
  end

  // -------------------------------------------------------------------------
  // sequencing
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_q          <= 1'b0;
      out_valid_q     <= 1'b0;
      pkt_q           <= '0;
      rm_q            <= RM_RNE;
      lane_q          <= '0;
      res_q           <= '0;
      flags_q         <= 5'd0;
      it_active_q     <= 1'b0;
      it_sqrt_q       <= 1'b0;
      it_cnt_q        <= '0;
      it_d_q          <= '0;
      it_b_q          <= '0;
      it_r_q          <= '0;
      it_t_q          <= '0;
      it_q_q          <= '0;
      it_e_q          <= '0;
      it_sign_q       <= 1'b0;
      it_dbl_q        <= 1'b0;
      out_wb          <= '0;
    end else begin
      if (!busy_q) begin
        if (in_valid) begin
          busy_q        <= 1'b1;
          pkt_q         <= in_pkt;
          rm_q          <= frm;
          lane_q        <= '0;
          res_q         <= '0;
          flags_q       <= in_pkt.first ? 5'd0 : flags_q;
          out_wb        <= '0;
          out_wb.warp    <= in_pkt.warp;
          out_wb.slice   <= in_pkt.slice;
          out_wb.lmask   <= in_pkt.lmask;
          out_wb.rd      <= in_pkt.rd;
          out_wb.rd_type <= in_pkt.rd_type;
          out_wb.last    <= in_pkt.last;
          out_wb.tag     <= in_pkt.tag;
        end
      end else if (!out_valid_q) begin
        if (it_active_q) begin
          // one quotient / root bit per cycle
          // the square root consumes two radicand bits per cycle
          it_d_q <= it_sqrt_q ? {it_d_q[2*SW-1:0], 2'b00}
                              : {it_d_q[2*SW:0], 1'b0};
          it_r_q <= it_rnext;
          it_t_q <= it_tnext;
          it_q_q <= it_qnext;
          if (it_cnt_q == EXP_W'(1)) begin
            it_active_q <= 1'b0;
            res_q[lane_q*XLEN +: 64] <= it_rp[63:0];
            // only an active lane contributes exception flags to fflags
            if (pkt_q.lmask[lane_q]) flags_q <= flags_q | it_rp[68:64];
            if (lane_q == LANE_W'(NUM_LANES-1)) begin
              out_valid_q <= 1'b1;
              out_wb.data <= res_q;
              out_wb.data[lane_q*XLEN +: 64] <= it_rp[63:0];
            end else begin
              lane_q <= lane_q + 1'b1;
            end
          end else begin
            it_cnt_q <= it_cnt_q - 1'b1;
          end
        end else if (lane_iter_start) begin
          it_active_q <= 1'b1;
          it_sqrt_q   <= iter_sqrt;
          it_d_q      <= iter_d;
          it_b_q      <= iter_b;
          it_e_q      <= iter_e;
          it_sign_q   <= iter_sign;
          it_dbl_q    <= pkt_q.fp_d;
          it_r_q      <= '0;
          it_t_q      <= '0;
          it_q_q      <= '0;
          it_cnt_q    <= iter_sqrt ? EXP_W'(SW + 1) : EXP_W'(2*SW + 2);
        end else begin
          res_q[lane_q*XLEN +: 64] <= lane_res;
          // only an active lane contributes exception flags to fflags
          if (pkt_q.lmask[lane_q]) flags_q <= flags_q | lane_flags;
          if (lane_q == LANE_W'(NUM_LANES-1)) begin
            out_valid_q <= 1'b1;
            out_wb.data <= res_q;
            out_wb.data[lane_q*XLEN +: 64] <= lane_res;
          end else begin
            lane_q <= lane_q + 1'b1;
          end
        end
      end else if (out_ready) begin
        out_valid_q <= 1'b0;
        busy_q      <= 1'b0;
      end
    end
  end

  assign out_valid       = out_valid_q;
  assign out_flags       = flags_q;
  assign out_flags_valid = out_valid_q && out_wb.last;

  // The FPU never raises an unsupported-operation error: an FP opcode that the
  // unit does not implement is rejected by gpu_decode at issue time, before a
  // packet can reach this module.  The port is kept so that the core level
  // error aggregation does not change, and it is driven explicitly instead of
  // being left to a register that only the reset branch would ever write.
  assign err_unsupported = 1'b0;

endmodule
