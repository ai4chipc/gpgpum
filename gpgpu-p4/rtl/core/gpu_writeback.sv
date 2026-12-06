// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- writeback arbiter.
//
// One writeback beat per cycle is committed to the register file. Sources are
// granted round-robin so that no functional unit can starve another, and the
// scoreboard entry of an instruction is released on its last beat.
module gpu_writeback
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [NFU-1:0]                src_valid,
  output logic [NFU-1:0]                src_ready,
  input  logic [NFU*WB_W-1:0]           src_data,

  output logic                          rf_wen,
  output logic [WARP_W-1:0]             rf_warp,
  output logic [SLICE_W-1:0]            rf_slice,
  output logic [4:0]                    rf_reg,
  output logic                          rf_fp,
  output logic [NUM_LANES*XLEN-1:0]     rf_data,
  output logic [NUM_LANES-1:0]          rf_lmask,

  output logic                          sb_clr_valid,
  output logic [WARP_W-1:0]             sb_clr_warp,
  output logic [RT_W-1:0]               sb_clr_type,
  output logic [4:0]                    sb_clr_rd
);

  logic [2:0]       rr_q;
  logic [2:0]       gnt;
  logic             gnt_valid;
  wb_t              gnt_wb;

  always_comb begin
    gnt_valid = 1'b0;
    gnt       = rr_q;
    for (int i = 0; i < NFU; i++) begin
      logic [2:0] s;
      s = 3'((int'(rr_q) + i) % NFU);
      if (!gnt_valid && src_valid[s]) begin
        gnt_valid = 1'b1;
        gnt       = s;
      end
    end
  end

  always_comb begin
    src_ready = '0;
    gnt_wb    = '0;
    if (gnt_valid) begin
      src_ready[gnt] = 1'b1;
      gnt_wb = wb_t'(src_data[gnt*WB_W +: WB_W]);
    end
  end

  assign rf_wen   = gnt_valid && (gnt_wb.lmask != '0);
  assign rf_warp  = gnt_wb.warp;
  assign rf_slice = gnt_wb.slice;
  assign rf_reg   = gnt_wb.rd;
  assign rf_fp    = (gnt_wb.rd_type == RT_FP);
  assign rf_data  = gnt_wb.data;
  assign rf_lmask = gnt_wb.lmask;

  assign sb_clr_valid = gnt_valid && gnt_wb.last;
  assign sb_clr_warp  = gnt_wb.warp;
  assign sb_clr_type  = gnt_wb.rd_type;
  assign sb_clr_rd    = gnt_wb.rd;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rr_q <= '0;
    else if (gnt_valid) rr_q <= (gnt == 3'(NFU-1)) ? '0 : (gnt + 3'd1);
  end

endmodule
