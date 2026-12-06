// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- integer divider (M extension).
//
// Radix-2 restoring division, one divider per lane, all lanes stepped by one
// shared state machine. 64-bit division takes 64 iterations, 32-bit division
// 32. RISC-V corner cases (divide by zero, signed overflow) are handled
// explicitly.
module gpu_div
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

  localparam logic [1:0] ST_IDLE = 2'd0;
  localparam logic [1:0] ST_RUN  = 2'd1;
  localparam logic [1:0] ST_DONE = 2'd2;

  logic [1:0]            state_q;
  logic [6:0]            cnt_q;
  logic [6:0]            iters_q;
  logic [5:0]            op_q;
  logic                  op32_q;
  logic [WARP_W-1:0]     warp_q;
  logic [SLICE_W-1:0]    slice_q;
  logic [NUM_LANES-1:0]  lmask_q;
  logic [4:0]            rd_q;
  logic [RT_W-1:0]       rdt_q;
  logic                  last_q;
  logic [7:0]            tag_q;

  logic [NUM_LANES*XLEN-1:0] dvd_q, dvs_q, quo_q, rem_q;
  // The dividend is shifted out during the iterations and dvd_q holds the
  // sign-normalised operand, so the divide-by-zero remainder needs the
  // original operand: RISC-V returns the dividend itself, and for the 32-bit
  // variants that is sext32(dividend[31:0]), not sext32((-dividend)[31:0]).
  logic [NUM_LANES*XLEN-1:0] dvd0_q;
  logic [NUM_LANES-1:0]      negq_q, negr_q;
  logic [NUM_LANES-1:0]      div0_q;

  // operand preparation
  logic [NUM_LANES*XLEN-1:0] dvd_n, dvs_n;
  logic [NUM_LANES-1:0]      negq_n, negr_n, div0_n;
  logic [6:0]                iters_n;

  always_comb begin
    dvd_n  = '0;
    dvs_n  = '0;
    negq_n = '0;
    negr_n = '0;
    div0_n = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] a, b;
      logic [31:0]     a32, b32, a_mag, b_mag;
      logic            a_neg, b_neg, signed_op;
      a = in_pkt.src1[l*XLEN +: XLEN];
      b = in_pkt.src2[l*XLEN +: XLEN];
      // assigned on every path: declaring these inside the op32 branch would
      // leave a latch in the combinational block
      a32   = a[31:0];
      b32   = b[31:0];
      a_mag = '0;
      b_mag = '0;
      signed_op = (in_pkt.op == ALU_DIV)  || (in_pkt.op == ALU_REM) ||
                  (in_pkt.op == ALU_DIVW) || (in_pkt.op == ALU_REMW);
      if (in_pkt.op32) begin
        // 32-bit division. The restoring divider shifts the dividend in from
        // the top, so with 32 iterations the 32-bit magnitude has to sit in
        // the upper half of dvd_n; the divisor stays a plain 32-bit value.
        a_neg = signed_op && a32[31];
        b_neg = signed_op && b32[31];
        a_mag = a_neg ? (~a32 + 32'd1) : a32;
        b_mag = b_neg ? (~b32 + 32'd1) : b32;
        dvd_n[l*XLEN +: XLEN] = {a_mag, 32'b0};
        dvs_n[l*XLEN +: XLEN] = {32'b0, b_mag};
        div0_n[l] = (b32 == 32'd0);
      end else begin
        a_neg = signed_op && a[XLEN-1];
        b_neg = signed_op && b[XLEN-1];
        dvd_n[l*XLEN +: XLEN] = a_neg ? (~a + 1'b1) : a;
        dvs_n[l*XLEN +: XLEN] = b_neg ? (~b + 1'b1) : b;
        div0_n[l] = (b == '0);
      end
      negq_n[l] = a_neg ^ b_neg;
      negr_n[l] = a_neg;
    end
    iters_n = in_pkt.op32 ? 7'd32 : 7'd64;
  end

  // one iteration per lane
  logic [NUM_LANES*XLEN-1:0] quo_n, rem_n, dvd_sh_n;
  always_comb begin
    quo_n    = quo_q;
    rem_n    = rem_q;
    dvd_sh_n = dvd_q;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] r, d, q, dv;
      r  = rem_q[l*XLEN +: XLEN];
      d  = dvs_q[l*XLEN +: XLEN];
      q  = quo_q[l*XLEN +: XLEN];
      dv = dvd_q[l*XLEN +: XLEN];
      r  = {r[XLEN-2:0], dv[XLEN-1]};
      dv = {dv[XLEN-2:0], 1'b0};
      if (r >= d) begin
        r = r - d;
        q = {q[XLEN-2:0], 1'b1};
      end else begin
        q = {q[XLEN-2:0], 1'b0};
      end
      rem_n[l*XLEN +: XLEN]    = r;
      quo_n[l*XLEN +: XLEN]    = q;
      dvd_sh_n[l*XLEN +: XLEN] = dv;
    end
  end

  // result formatting
  logic [NUM_LANES*XLEN-1:0] res_n;
  always_comb begin
    res_n = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] q, r, res;
      q   = quo_q[l*XLEN +: XLEN];
      r   = rem_q[l*XLEN +: XLEN];
      res = '0;
      case (op_q)
        ALU_DIV, ALU_DIVU, ALU_DIVW, ALU_DIVUW: begin
          res = negq_q[l] ? (~q + 1'b1) : q;
          if (div0_q[l]) res = (op_q == ALU_DIV || op_q == ALU_DIVW) ? '1 : '1;
        end
        default: begin
          res = negr_q[l] ? (~r + 1'b1) : r;
          // RISC-V: the remainder of a division by zero is the dividend
          if (div0_q[l]) res = dvd0_q[l*XLEN +: XLEN];
        end
      endcase
      if (op32_q) res = sext32(res[31:0]);
      res_n[l*XLEN +: XLEN] = res;
    end
  end

  assign in_ready = (state_q == ST_IDLE);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q  <= ST_IDLE;
      cnt_q    <= '0;
      iters_q  <= '0;
      op_q     <= '0;
      op32_q   <= 1'b0;
      warp_q   <= '0;
      slice_q  <= '0;
      lmask_q  <= '0;
      rd_q     <= '0;
      rdt_q    <= '0;
      last_q   <= 1'b0;
      tag_q    <= '0;
      dvd_q    <= '0;
      dvd0_q   <= '0;
      dvs_q    <= '0;
      quo_q    <= '0;
      rem_q    <= '0;
      negq_q   <= '0;
      negr_q   <= '0;
      div0_q   <= '0;
      out_valid <= 1'b0;
      out_wb    <= '0;
    end else begin
      if (out_valid && out_ready) out_valid <= 1'b0;
      case (state_q)
        ST_IDLE: begin
          if (in_valid && in_ready) begin
            state_q <= ST_RUN;
            cnt_q   <= '0;
            iters_q <= iters_n;
            op_q    <= in_pkt.op;
            op32_q  <= in_pkt.op32;
            warp_q  <= in_pkt.warp;
            slice_q <= in_pkt.slice;
            lmask_q <= in_pkt.lmask;
            rd_q    <= in_pkt.rd;
            rdt_q   <= in_pkt.rd_type;
            last_q  <= in_pkt.last;
            tag_q   <= in_pkt.tag;
            dvd_q   <= dvd_n;
            dvd0_q  <= in_pkt.src1;
            dvs_q   <= dvs_n;
            quo_q   <= '0;
            rem_q   <= '0;
            negq_q  <= negq_n;
            negr_q  <= negr_n;
            div0_q  <= div0_n;
          end
        end
        ST_RUN: begin
          dvd_q <= dvd_sh_n;
          quo_q <= quo_n;
          rem_q <= rem_n;
          if (cnt_q == iters_q - 1'b1) state_q <= ST_DONE;
          else cnt_q <= cnt_q + 1'b1;
        end
        ST_DONE: begin
          if (!out_valid || out_ready) begin
            out_valid      <= 1'b1;
            out_wb.warp    <= warp_q;
            out_wb.slice   <= slice_q;
            out_wb.lmask   <= lmask_q;
            out_wb.rd      <= rd_q;
            out_wb.rd_type <= rdt_q;
            out_wb.data    <= res_n;
            out_wb.last    <= last_q;
            out_wb.tag     <= tag_q;
            state_q        <= ST_IDLE;
          end
        end
        default: state_q <= ST_IDLE;
      endcase
    end
  end

endmodule
