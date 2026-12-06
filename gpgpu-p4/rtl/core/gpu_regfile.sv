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
  input  logic [NUM_LANES*XLEN-1:0]   w_data,

  // The read ports the caller intends to use this cycle, before it decides
  // whether it can actually issue them.  A bank is a single 1RW array, so a
  // read whose bank is being written in the same cycle cannot be served;
  // rd_ready is low in that case and the caller delays the read by a cycle.
  // The write is never held off, so it can never be lost.
  input  logic [3:0]                  rd_req,
  output logic                        rd_ready
);

  // The array read data arrives one cycle after the request, so the file
  // select has to be delayed by the same cycle. Using the request-cycle value
  // would return the wrong file whenever an integer read follows a
  // floating-point read (or the other way round) on the same port.
  // The select is only updated when the port actually issues a request: while
  // a functional unit stalls the packet handshake the array keeps holding the
  // read data of the pending slice, and the select has to keep pointing at the
  // file that data came from.
  logic [3:0] rd_fp_q, rd_en_q;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd_fp_q <= '0;
      rd_en_q <= '0;
    end else begin
      rd_en_q <= rd_en;
      for (int p = 0; p < 4; p++) begin
        if (rd_en[p]) rd_fp_q[p] <= rd_fp[p];
      end
    end
  end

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
          rd_fp_q[gp] ? l_fp[gp*XLEN +: XLEN] : l_int[gp*XLEN +: XLEN];
      end
    end
  endgenerate

  assign rd_valid = rd_en_q;

  // ---------------------------------------------------------------------------
  // read / write bank arbitration
  //
  // A bank of a lane is a single 1RW array (see gpu_regfile_lane), so a read
  // whose register index equals the write index of the same file cannot be
  // served in the cycle of the write.  The operand collector delays such a
  // read by one cycle; the write itself is never held off, which is what keeps
  // the scoreboard timing intact and makes a lost write impossible.
  //
  // The check deliberately uses rd_req rather than rd_en: rd_en is already
  // gated by rd_ready, so using it would make the signal depend on itself.
  // rd_req is derived from the instruction register of the operand collector
  // and from the write port of the writeback arbiter, neither of which depends
  // on the read side, so no combinational loop is created.
  //
  // x0 of the integer file is excluded: reads of it are forced to zero and
  // writes to it are masked, so it never touches the array.  Register 0 of the
  // floating point file is a real register and does take part.
  // ---------------------------------------------------------------------------
  logic rf_conflict;
  always_comb begin
    rf_conflict = 1'b0;
    for (int p = 0; p < 4; p++) begin
      if (rd_req[p] && (rd_fp[p] == w_fp) && (rd_reg[p*5 +: 5] == w_reg) &&
          w_en && (w_fp || (w_reg != 5'd0)))
        rf_conflict = 1'b1;
    end
  end
  assign rd_ready = !rf_conflict;

endmodule
