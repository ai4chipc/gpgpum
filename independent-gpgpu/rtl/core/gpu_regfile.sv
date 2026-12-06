// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- core register file: NUM_LANES lanes of integer registers plus
// NUM_LANES lanes of floating-point registers.
//
// The read ports are broadcast to every lane; each lane returns the value of
// its own thread slot for the requested (warp, slice, register), so one read
// request produces NUM_LANES operand values.
module gpu_regfile
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  // four read ports (broadcast to all lanes)
  input  logic [3:0]                  rd_en,
  input  logic [4*WARP_W-1:0]         rd_warp,
  input  logic [4*SLICE_W-1:0]        rd_slice,
  input  logic [4*5-1:0]              rd_reg,
  input  logic [3:0]                  rd_fp,       // 1 = floating-point file
  output logic [4*NUM_LANES*XLEN-1:0] rd_data,
  output logic [3:0]                  rd_valid,

  // write port
  input  logic                        w_en,
  input  logic [WARP_W-1:0]           w_warp,
  input  logic [SLICE_W-1:0]          w_slice,
  input  logic [4:0]                  w_reg,
  input  logic                        w_fp,
  input  logic [NUM_LANES-1:0]        w_lmask,
  input  logic [NUM_LANES*XLEN-1:0]   w_data
);

  genvar gl, gp;
  generate
    for (gl = 0; gl < NUM_LANES; gl++) begin : g_lane
      logic [4*XLEN-1:0] l_int, l_fp;
      logic [3:0]      l_int_v, l_fp_v;

      gpu_regfile_lane #(
        .XLEN(XLEN), .NUM_WARPS(NUM_WARPS), .SLICES(SLICES), .IS_FP(1'b0)
      ) u_int (
        .clk(clk), .rst_n(rst_n),
        .rd_en(rd_en & ~rd_fp),
        .rd_warp(rd_warp), .rd_slice(rd_slice), .rd_reg(rd_reg),
        .rd_data(l_int), .rd_valid(l_int_v),
        .w_en(w_en && !w_fp && w_lmask[gl]), .w_warp(w_warp), .w_slice(w_slice),
        .w_reg(w_reg), .w_data(w_data[gl*XLEN +: XLEN])
      );

      gpu_regfile_lane #(
        .XLEN(XLEN), .NUM_WARPS(NUM_WARPS), .SLICES(SLICES), .IS_FP(1'b1)
      ) u_fp (
        .clk(clk), .rst_n(rst_n),
        .rd_en(rd_en & rd_fp),
        .rd_warp(rd_warp), .rd_slice(rd_slice), .rd_reg(rd_reg),
        .rd_data(l_fp), .rd_valid(l_fp_v),
        .w_en(w_en && w_fp && w_lmask[gl]), .w_warp(w_warp), .w_slice(w_slice),
        .w_reg(w_reg), .w_data(w_data[gl*XLEN +: XLEN])
      );

      for (gp = 0; gp < 4; gp++) begin : g_out
        assign rd_data[(gp*NUM_LANES + gl)*XLEN +: XLEN] =
          rd_fp[gp] ? l_fp[gp*XLEN +: XLEN] : l_int[gp*XLEN +: XLEN];
      end
    end
  endgenerate

  assign rd_valid = rd_en;

endmodule
