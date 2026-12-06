// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- issue stage: warp scheduling, decode, hazard check and
// operand collection.
//
// One instruction is issued per cycle. Warps are visited round-robin; the
// pointer advances both on a successful issue and on a scoreboard stall, so a
// warp waiting for a register never blocks the others. Decoding happens at
// issue time, which is why there is no separate decode stage.
module gpu_issue
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [NUM_WARPS-1:0]          warp_active,
  input  logic [NUM_WARPS-1:0]          warp_waiting,
  input  logic [NUM_WARPS-1:0]          warp_ctrl_pending,

  input  logic [NUM_WARPS-1:0]          ibuf_valid,
  input  logic [NUM_WARPS*32-1:0]       ibuf_instr,
  input  logic [NUM_WARPS*XLEN-1:0]     ibuf_pc,
  output logic [NUM_WARPS-1:0]          ibuf_pop,

  output logic [WARP_W-1:0]             ts_rsel,
  input  logic [THREADS_PER_WARP-1:0]   ts_mask,

  output logic [3:0]                    rf_ren,
  output logic [4*WARP_W-1:0]           rf_warp,
  output logic [4*SLICE_W-1:0]          rf_slice,
  output logic [4*5-1:0]                rf_reg,
  output logic [3:0]                    rf_fp,
  input  logic [4*NUM_LANES*XLEN-1:0]   rf_data,
  output logic [3:0]                    rf_rd_req,
  input  logic                          rf_rd_ready,

  output logic [NFU-1:0]                pkt_valid,
  input  logic [NFU-1:0]                pkt_ready,
  output logic [NFU*PKT_W-1:0]          pkt_data,

  input  logic                          sb_clr_valid,
  input  logic [WARP_W-1:0]             sb_clr_warp,
  input  logic [RT_W-1:0]               sb_clr_type,
  input  logic [4:0]                    sb_clr_rd,

  output logic                          issue_fire,
  output logic [WARP_W-1:0]             issue_warp,
  output logic                          issue_needs_ctrl,

  output logic                          err_illegal,
  output logic                          err_unsupported,
  output logic [XLEN-1:0]               err_pc,
  output logic [31:0]                   err_instr,
  output logic [63:0]                   instr_retired
);

  logic [WARP_W-1:0] rr_q;
  logic [WARP_W-1:0] cand;
  logic              cand_valid;
  logic [31:0]       cand_instr;
  logic [XLEN-1:0]   cand_pc;
  dec_t              dec;
  logic              hazard;
  logic              oc_ready;
  logic [7:0]        tag_q;

  // ---- warp selection --------------------------------------------------
  always_comb begin
    cand_valid = 1'b0;
    cand       = rr_q;
    for (int i = 0; i < NUM_WARPS; i++) begin
      logic [WARP_W-1:0] w;
      w = WARP_W'((int'(rr_q) + i) % NUM_WARPS);
      if (!cand_valid && ibuf_valid[w] && warp_active[w] && !warp_waiting[w] && !warp_ctrl_pending[w]) begin
        cand_valid = 1'b1;
        cand       = w;
      end
    end
  end

  assign cand_instr = ibuf_instr[int'(cand)*32 +: 32];
  assign cand_pc    = ibuf_pc[int'(cand)*XLEN +: XLEN];
  assign ts_rsel    = cand;

  gpu_decode u_dec (
    .instr(cand_instr),
    .dec(dec)
  );

  // ---- scoreboard ------------------------------------------------------
  logic sb_set_valid;
  gpu_scoreboard u_sb (
    .clk(clk), .rst_n(rst_n),
    .warp_active(warp_active),
    .set_valid(sb_set_valid),
    .set_warp(cand),
    .set_type(dec.rd_type),
    .set_rd(dec.rd),
    .clr_valid(sb_clr_valid),
    .clr_warp(sb_clr_warp),
    .clr_type(sb_clr_type),
    .clr_rd(sb_clr_rd),
    .chk_warp(cand),
    .chk_type_a(dec.rs1_type), .chk_reg_a(dec.rs1), .chk_used_a(dec.rs1_used),
    .chk_type_b(dec.rs2_type), .chk_reg_b(dec.rs2), .chk_used_b(dec.rs2_used),
    .chk_type_c(dec.rs3_type), .chk_reg_c(dec.rs3), .chk_used_c(dec.rs3_used),
    .chk_type_d(dec.rd_type),  .chk_reg_d(dec.rd),  .chk_used_d(dec.rd_used),
    .hazard(hazard)
  );

  // ---- operand collector ----------------------------------------------
  logic oc_iss_valid;
  logic instr_refused;
  // An instruction is refused only when the decoder calls it illegal. The
  // floating-point unit is implemented, so FP instructions are issued.
  assign instr_refused = dec.illegal;
  assign oc_iss_valid  = cand_valid && !hazard && !instr_refused && !err_illegal && oc_ready;

  gpu_operand_collector u_oc (
    .clk(clk), .rst_n(rst_n),
    .iss_valid(oc_iss_valid),
    .iss_ready(oc_ready),
    .iss_warp(cand),
    .iss_dec(dec),
    .iss_pc(cand_pc),
    .iss_tmask(ts_mask),
    .iss_tag(tag_q),
    .rf_ren(rf_ren), .rf_warp(rf_warp), .rf_slice(rf_slice),
    .rf_reg(rf_reg), .rf_fp(rf_fp), .rf_data(rf_data),
    .rf_rd_req(rf_rd_req), .rf_rd_ready(rf_rd_ready),
    .pkt_valid(pkt_valid), .pkt_ready(pkt_ready), .pkt_data(pkt_data)
  );

  assign issue_fire       = oc_iss_valid;
  assign issue_warp       = cand;
  assign issue_needs_ctrl = dec.is_branch || dec.is_jump || dec.is_warp;
  assign sb_set_valid     = oc_iss_valid && dec.rd_used;

  always_comb begin
    ibuf_pop = '0;
    if (oc_iss_valid) ibuf_pop[cand] = 1'b1;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rr_q          <= '0;
      tag_q         <= '0;
      err_illegal   <= 1'b0;
      err_unsupported <= 1'b0;
      err_pc        <= '0;
      err_instr     <= '0;
      instr_retired <= '0;
    end else begin
      if (cand_valid && !err_illegal) begin
        if (instr_refused) begin
          err_illegal     <= 1'b1;
          err_unsupported <= dec.unsupported;
          err_pc          <= cand_pc;
          err_instr       <= cand_instr;
        end else if (oc_iss_valid) begin
          rr_q          <= (cand == WARP_W'(NUM_WARPS-1)) ? '0 : (cand + 1'b1);
          tag_q         <= tag_q + 8'd1;
          instr_retired <= instr_retired + 64'd1;
        end else if (hazard) begin
          rr_q <= (cand == WARP_W'(NUM_WARPS-1)) ? '0 : (cand + 1'b1);
        end
      end
    end
  end

endmodule
