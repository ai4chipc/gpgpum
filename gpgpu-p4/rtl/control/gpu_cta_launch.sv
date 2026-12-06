// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- per-core CTA launcher.
//
// The device level dispatcher hands one CTA to one core.  This module activates
// the warps of that CTA on the core, waits until the core has retired all of
// them, and then reports completion.  A core hosts exactly one CTA at a time,
// which is what keeps shared memory, barriers and the CTA identity core local.
module gpu_cta_launch
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  // from the device level dispatcher
  input  logic                          start_valid,
  output logic                          start_ready,
  input  cta_info_t                     start_cta,
  input  logic [31:0]                   start_cta_idx,
  input  logic [31:0]                   start_num_warps,
  input  logic [31:0]                   start_entry_warps,
  input  logic [31:0]                   start_block_size,
  input  logic [XLEN-1:0]               start_pc,

  // to the core
  output cta_info_t                     cta,
  output logic                          activate_valid,
  input  logic                          activate_ready,
  output logic [WARP_W-1:0]             activate_warp,
  output logic [XLEN-1:0]               activate_pc,
  output logic [THREADS_PER_WARP-1:0]   activate_mask,
  output logic [WCTA_BITS-1:0]          activate_cta,
  input  logic [NUM_WARPS-1:0]          warp_active,
  input  logic                          core_idle,

  // completion pulse, one cycle
  output logic                          done_valid
);

  localparam logic [1:0] ST_IDLE   = 2'd0;
  localparam logic [1:0] ST_LAUNCH = 2'd1;
  localparam logic [1:0] ST_RUN    = 2'd2;

  logic [1:0]  state_q;
  logic [31:0] warp_idx_q;
  logic [31:0] num_warps_q;
  // warps activated at the entry PC.  This is deliberately separate from
  // num_warps_q: the CTA record still describes the whole CTA, but a
  // software-spawn kernel enters on warp 0 alone and brings the rest up with
  // vx_wspawn, so pre-activating them would make that vx_wspawn illegal.
  logic [31:0] entry_warps_q;
  logic [31:0] block_size_q;
  logic [31:0] cta_idx_q;
  logic [XLEN-1:0] pc_q;
  cta_info_t   cta_q;

  assign cta         = cta_q;
  assign start_ready = (state_q == ST_IDLE);
  assign done_valid  = (state_q == ST_RUN) && core_idle && (warp_active == '0);

  // threads that the warp being launched still has to cover
  logic [31:0] warp_threads;
  assign warp_threads = block_size_q - (warp_idx_q * 32);

  always_comb begin
    activate_valid = (state_q == ST_LAUNCH);
    activate_warp  = WARP_W'(warp_idx_q);
    activate_pc    = pc_q;
    activate_cta   = {CTA_W'(cta_idx_q), CTA_W'(warp_idx_q), CTA_W'(num_warps_q)};
    if (warp_threads >= 32)    activate_mask = {THREADS_PER_WARP{1'b1}};
    else if (warp_threads > 0) activate_mask = (THREADS_PER_WARP'(1) << warp_threads) - 1'b1;
    else                       activate_mask = '0;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q      <= ST_IDLE;
      warp_idx_q   <= '0;
      num_warps_q  <= '0;
      entry_warps_q<= '0;
      block_size_q <= '0;
      cta_idx_q    <= '0;
      pc_q         <= '0;
      cta_q        <= '0;
    end else begin
      case (state_q)
        ST_IDLE: begin
          if (start_valid && start_ready) begin
            cta_q        <= start_cta;
            cta_idx_q    <= start_cta_idx;
            num_warps_q  <= start_num_warps;
            entry_warps_q<= start_entry_warps;
            block_size_q <= start_block_size;
            pc_q         <= start_pc;
            warp_idx_q   <= '0;
            state_q      <= (start_entry_warps == 32'd0) ? ST_RUN : ST_LAUNCH;
          end
        end
        ST_LAUNCH: begin
          if (activate_valid && activate_ready) begin
            if (warp_idx_q + 32'd1 >= entry_warps_q) begin
              warp_idx_q <= '0;
              state_q    <= ST_RUN;
            end else begin
              warp_idx_q <= warp_idx_q + 32'd1;
            end
          end
        end
        ST_RUN: begin
          if (core_idle && (warp_active == '0)) state_q <= ST_IDLE;
        end
        default: state_q <= ST_IDLE;
      endcase
    end
  end

endmodule
