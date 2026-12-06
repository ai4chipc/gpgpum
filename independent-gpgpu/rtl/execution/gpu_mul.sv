// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- integer multiplier (M extension).
//
// One 64x64 unsigned multiplier is shared by all signedness variants: the
// operands are converted to magnitudes first and the sign is applied
// afterwards, which keeps the datapath to a single multiplier per lane.
module gpu_mul
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  pkt_t in_pkt,
  input  logic in_valid,
  output logic in_ready,

  output wb_t  out_wb,
  output logic out_valid,
  input  logic out_ready
);

  // stage 1: magnitudes
  logic [NUM_LANES*XLEN-1:0] a_abs_q, b_abs_q;
  logic [NUM_LANES-1:0]      neg_q;
  logic [5:0]                op_q;
  logic                      op32_q;
  logic                      vld1_q;
  logic [WARP_W-1:0]         warp1_q;
  logic [SLICE_W-1:0]        slice1_q;
  logic [NUM_LANES-1:0]      lmask1_q;
  logic [4:0]                rd1_q;
  logic [RT_W-1:0]           rdt1_q;
  logic                      last1_q;
  logic [7:0]                tag1_q;

  logic [NUM_LANES*XLEN-1:0] a_abs_n, b_abs_n;
  logic [NUM_LANES-1:0]      neg_n;

  always_comb begin
    a_abs_n = '0;
    b_abs_n = '0;
    neg_n   = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] a, b;
      logic            a_neg, b_neg;
      a = in_pkt.src1[l*XLEN +: XLEN];
      b = in_pkt.src2[l*XLEN +: XLEN];
      case (in_pkt.op)
        ALU_MULH:   begin a_neg = a[XLEN-1]; b_neg = b[XLEN-1]; end
        ALU_MULHSU: begin a_neg = a[XLEN-1]; b_neg = 1'b0;      end
        default:    begin a_neg = 1'b0;      b_neg = 1'b0;      end
      endcase
      a_abs_n[l*XLEN +: XLEN] = a_neg ? (~a + 1'b1) : a;
      b_abs_n[l*XLEN +: XLEN] = b_neg ? (~b + 1'b1) : b;
      neg_n[l]                = a_neg ^ b_neg;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      vld1_q   <= 1'b0;
      a_abs_q  <= '0;
      b_abs_q  <= '0;
      neg_q    <= '0;
      op_q     <= '0;
      op32_q   <= 1'b0;
      warp1_q  <= '0;
      slice1_q <= '0;
      lmask1_q <= '0;
      rd1_q    <= '0;
      rdt1_q   <= '0;
      last1_q  <= 1'b0;
      tag1_q   <= '0;
    end else begin
      if (vld1_q && (!out_valid || out_ready)) vld1_q <= 1'b0;
      if (in_valid && in_ready) begin
        vld1_q   <= 1'b1;
        a_abs_q  <= a_abs_n;
        b_abs_q  <= b_abs_n;
        neg_q    <= neg_n;
        op_q     <= in_pkt.op;
        op32_q   <= in_pkt.op32;
        warp1_q  <= in_pkt.warp;
        slice1_q <= in_pkt.slice;
        lmask1_q <= in_pkt.lmask;
        rd1_q    <= in_pkt.rd;
        rdt1_q   <= in_pkt.rd_type;
        last1_q  <= in_pkt.last;
        tag1_q   <= in_pkt.tag;
      end
    end
  end

  assign in_ready = !vld1_q || (!out_valid || out_ready);

  // stage 2: multiply and sign fix
  logic [NUM_LANES*XLEN-1:0] res_n;
  always_comb begin
    res_n = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0]   a, b;
      logic [2*XLEN-1:0] p, pn;
      logic [XLEN-1:0]   r;
      a  = a_abs_q[l*XLEN +: XLEN];
      b  = b_abs_q[l*XLEN +: XLEN];
      p  = a * b;                 // 64x64 -> 128 unsigned
      pn = neg_q[l] ? (~p + 1'b1) : p;
      case (op_q)
        ALU_MUL, ALU_MULW: r = pn[XLEN-1:0];
        default:           r = pn[2*XLEN-1:XLEN];   // MULH / MULHSU / MULHU
      endcase
      if (op32_q) r = sext32(r[31:0]);
      res_n[l*XLEN +: XLEN] = r;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_wb    <= '0;
    end else begin
      if (out_valid && out_ready) out_valid <= 1'b0;
      if (vld1_q && (!out_valid || out_ready)) begin
        out_valid       <= 1'b1;
        out_wb.warp     <= warp1_q;
        out_wb.slice    <= slice1_q;
        out_wb.lmask    <= lmask1_q;
        out_wb.rd       <= rd1_q;
        out_wb.rd_type  <= rdt1_q;
        out_wb.data     <= res_n;
        out_wb.last     <= last1_q;
        out_wb.tag      <= tag1_q;
      end
    end
  end

endmodule
