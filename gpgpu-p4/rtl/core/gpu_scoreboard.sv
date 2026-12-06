// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- per-warp register scoreboard.
//
// Two 32-bit pending masks per warp (integer and floating point) are enough
// because a destination register may only have one outstanding writer: issue
// stalls on a write-after-write as well as on a read-after-write. That keeps
// the structure to 64 flops per warp and makes the hazard check a few gates.
module gpu_scoreboard
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  logic [NUM_WARPS-1:0] warp_active,

  // set at issue
  input  logic              set_valid,
  input  logic [WARP_W-1:0] set_warp,
  input  logic [RT_W-1:0]   set_type,
  input  logic [4:0]        set_rd,

  // clear when the last writeback beat of the instruction arrives
  input  logic              clr_valid,
  input  logic [WARP_W-1:0] clr_warp,
  input  logic [RT_W-1:0]   clr_type,
  input  logic [4:0]        clr_rd,

  // hazard check
  input  logic [WARP_W-1:0] chk_warp,
  input  logic [RT_W-1:0]   chk_type_a,
  input  logic [4:0]        chk_reg_a,
  input  logic              chk_used_a,
  input  logic [RT_W-1:0]   chk_type_b,
  input  logic [4:0]        chk_reg_b,
  input  logic              chk_used_b,
  input  logic [RT_W-1:0]   chk_type_c,
  input  logic [4:0]        chk_reg_c,
  input  logic              chk_used_c,
  input  logic [RT_W-1:0]   chk_type_d,
  input  logic [4:0]        chk_reg_d,
  input  logic              chk_used_d,
  output logic              hazard
);

  logic [31:0] pend_int_q [0:NUM_WARPS-1];
  logic [31:0] pend_fp_q  [0:NUM_WARPS-1];

  function automatic logic hit(
    input logic [31:0]     mask,
    input logic [RT_W-1:0] t,
    input logic [4:0]      r,
    input logic            used
  );
    if (!used) return 1'b0;
    if (r == 5'd0) return 1'b0;             // x0 is never pending
    if (t == RT_INT) return mask[r];
    if (t == RT_FP)  return mask[r];
    return 1'b0;
  endfunction

  always_comb begin
    hazard = 1'b0;
    if (chk_used_a && (chk_type_a == RT_INT) && (chk_reg_a != 5'd0)) hazard |= pend_int_q[chk_warp][chk_reg_a];
    if (chk_used_b && (chk_type_b == RT_INT) && (chk_reg_b != 5'd0)) hazard |= pend_int_q[chk_warp][chk_reg_b];
    if (chk_used_c && (chk_type_c == RT_INT) && (chk_reg_c != 5'd0)) hazard |= pend_int_q[chk_warp][chk_reg_c];
    if (chk_used_d && (chk_type_d == RT_INT) && (chk_reg_d != 5'd0)) hazard |= pend_int_q[chk_warp][chk_reg_d];
    if (chk_used_a && (chk_type_a == RT_FP)) hazard |= pend_fp_q[chk_warp][chk_reg_a];
    if (chk_used_b && (chk_type_b == RT_FP)) hazard |= pend_fp_q[chk_warp][chk_reg_b];
    if (chk_used_c && (chk_type_c == RT_FP)) hazard |= pend_fp_q[chk_warp][chk_reg_c];
    if (chk_used_d && (chk_type_d == RT_FP)) hazard |= pend_fp_q[chk_warp][chk_reg_d];
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int w = 0; w < NUM_WARPS; w++) begin
        pend_int_q[w] <= '0;
        pend_fp_q[w]  <= '0;
      end
    end else begin
      // clear has priority over set for the same register in the same cycle,
      // which cannot happen for the same warp because of the WAW check
      if (clr_valid) begin
        if (clr_type == RT_INT) pend_int_q[clr_warp][clr_rd] <= 1'b0;
        if (clr_type == RT_FP)  pend_fp_q[clr_warp][clr_rd]  <= 1'b0;
      end
      if (set_valid) begin
        if ((set_type == RT_INT) && (set_rd != 5'd0)) pend_int_q[set_warp][set_rd] <= 1'b1;
        if (set_type == RT_FP) pend_fp_q[set_warp][set_rd] <= 1'b1;
      end
      // a warp that is no longer active cannot hold pending writes
      for (int w = 0; w < NUM_WARPS; w++) begin
        if (!warp_active[w]) begin
          pend_int_q[w] <= '0;
          pend_fp_q[w]  <= '0;
        end
      end
    end
  end

endmodule
