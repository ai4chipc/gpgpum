// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- command processor: device control registers and CTA launch.
//
// The DCR block follows the KMU register names of spec/abi.md. The numeric
// addresses are our own choice (the upstream numbers are an open question,
// OQ-ABI-2) and are the contract between this block and software/driver.
//
// A launch walks the grid: every CTA gets its own block id, its own slice of
// the shared-memory aperture and its own set of warps, and the next CTA starts
// when the core has retired every warp of the previous one.
module gpu_cmdproc
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  // device control registers
  input  logic                          dcr_valid,
  output logic                          dcr_ready,
  input  logic [11:0]                   dcr_addr,
  input  logic [31:0]                   dcr_data,

  // commands
  input  logic                          launch_valid,
  output logic                          launch_ready,
  output logic                          busy,
  output logic [31:0]                   cta_done_count,

  // core interface
  output cta_info_t                     cta,
  output logic                          activate_valid,
  input  logic                          activate_ready,
  output logic [WARP_W-1:0]             activate_warp,
  output logic [31:0]                   activate_pc,
  output logic [THREADS_PER_WARP-1:0]   activate_mask,
  output logic [WCTA_BITS-1:0]          activate_cta,
  input  logic [NUM_WARPS-1:0]          warp_active,
  input  logic                          core_idle
);

  // ---- DCR address map (our choice, see docs/microarchitecture.md) -------
  localparam logic [11:0] DCR_STARTUP_ADDR_LO = 12'h010;
  localparam logic [11:0] DCR_STARTUP_ADDR_HI = 12'h011;
  localparam logic [11:0] DCR_KERNEL_ENTRY_LO = 12'h012;
  localparam logic [11:0] DCR_KERNEL_ENTRY_HI = 12'h013;
  localparam logic [11:0] DCR_STARTUP_ARG_LO  = 12'h014;
  localparam logic [11:0] DCR_STARTUP_ARG_HI  = 12'h015;
  localparam logic [11:0] DCR_BLOCK_DIM_X     = 12'h016;
  localparam logic [11:0] DCR_BLOCK_DIM_Y     = 12'h017;
  localparam logic [11:0] DCR_BLOCK_DIM_Z     = 12'h018;
  localparam logic [11:0] DCR_GRID_DIM_X      = 12'h019;
  localparam logic [11:0] DCR_GRID_DIM_Y      = 12'h01A;
  localparam logic [11:0] DCR_GRID_DIM_Z      = 12'h01B;
  localparam logic [11:0] DCR_LMEM_SIZE       = 12'h01C;
  localparam logic [11:0] DCR_BLOCK_SIZE      = 12'h01D;
  localparam logic [11:0] DCR_WARP_STEP_X     = 12'h01E;
  localparam logic [11:0] DCR_WARP_STEP_Y     = 12'h01F;
  localparam logic [11:0] DCR_WARP_STEP_Z     = 12'h020;
  localparam logic [11:0] DCR_CLUSTER_DIM_X   = 12'h021;
  localparam logic [11:0] DCR_CLUSTER_DIM_Y   = 12'h022;
  localparam logic [11:0] DCR_CLUSTER_DIM_Z   = 12'h023;

  localparam logic [1:0] ST_IDLE   = 2'd0;
  localparam logic [1:0] ST_LAUNCH = 2'd1;
  localparam logic [1:0] ST_RUN    = 2'd2;

  logic [31:0] dcr_q [0:31];
  logic [1:0]  state_q;
  logic [31:0] cta_idx_q;
  logic [31:0] warp_idx_q;
  logic [31:0] grid_size_q;
  logic [31:0] num_warps_q;
  logic [31:0] block_size_q;
  logic [31:0] cta_done_q;

  assign dcr_ready  = (state_q == ST_IDLE);
  assign launch_ready = (state_q == ST_IDLE);
  assign busy       = (state_q != ST_IDLE);
  assign cta_done_count = cta_done_q;

  // ---- per-CTA parameters ------------------------------------------------
  logic [31:0] bx, by, bz, gx, gy, gz;
  assign bx = dcr_q[DCR_BLOCK_DIM_X - 12'h010];
  assign by = dcr_q[DCR_BLOCK_DIM_Y - 12'h010];
  assign bz = dcr_q[DCR_BLOCK_DIM_Z - 12'h010];
  assign gx = dcr_q[DCR_GRID_DIM_X - 12'h010];
  assign gy = dcr_q[DCR_GRID_DIM_Y - 12'h010];
  assign gz = dcr_q[DCR_GRID_DIM_Z - 12'h010];

  logic [31:0] bid_x, bid_y, bid_z;
  always_comb begin
    bid_x = (gx != 0) ? (cta_idx_q % gx) : 32'd0;
    bid_y = ((gx != 0) && (gy != 0)) ? ((cta_idx_q / gx) % gy) : 32'd0;
    bid_z = ((gx != 0) && (gy != 0)) ? (cta_idx_q / (gx * gy)) : 32'd0;
  end

  // local memory slice of this CTA, rounded to the bank interleave
  localparam int LMEM_GRAN = 4 * SMEM_BANKS;
  logic [XLEN-1:0] lmem_base;
  logic [31:0]    lmem_size;
  assign lmem_size = (dcr_q[DCR_LMEM_SIZE - 12'h010] + 32'(LMEM_GRAN-1)) & ~(32'(LMEM_GRAN-1));
  assign lmem_base = XLEN'(LOCAL_MEM_BASE) + XLEN'(cta_idx_q) * XLEN'(lmem_size);

  always_comb begin
    cta.block_id_x  = bid_x;
    cta.block_id_y  = bid_y;
    cta.block_id_z  = bid_z;
    cta.block_dim_x = bx;
    cta.block_dim_y = by;
    cta.block_dim_z = bz;
    cta.grid_dim_x  = gx;
    cta.grid_dim_y  = gy;
    cta.grid_dim_z  = gz;
    cta.lmem_base   = lmem_base;
    cta.kernel_entry= {dcr_q[DCR_KERNEL_ENTRY_HI - 12'h010], dcr_q[DCR_KERNEL_ENTRY_LO - 12'h010]};
    cta.kargs_ptr   = {dcr_q[DCR_STARTUP_ARG_HI - 12'h010], dcr_q[DCR_STARTUP_ARG_LO - 12'h010]};
  end

  // threads per CTA and the matching warp count (rounded up); an empty CTA
  // still gets one warp so that the launch handshake stays well defined
  logic [31:0] block_size;
  assign block_size = (dcr_q[DCR_BLOCK_SIZE - 12'h010] != 0)
                    ? dcr_q[DCR_BLOCK_SIZE - 12'h010]
                    : (bx * by * bz);

  // activation of the warp currently being launched
  logic [31:0] warp_threads;
  assign warp_threads = block_size_q - (warp_idx_q * 32);

  always_comb begin
    activate_valid = (state_q == ST_LAUNCH);
    activate_warp  = WARP_W'(warp_idx_q);
    activate_pc    = dcr_q[DCR_STARTUP_ADDR_LO - 12'h010];
    activate_cta   = {CTA_W'(cta_idx_q), CTA_W'(warp_idx_q), CTA_W'(num_warps_q)};
    if (warp_threads >= 32)      activate_mask = {THREADS_PER_WARP{1'b1}};
    else if (warp_threads > 0)   activate_mask = (THREADS_PER_WARP'(1) << warp_threads) - 1'b1;
    else                         activate_mask = '0;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q     <= ST_IDLE;
      cta_idx_q   <= '0;
      warp_idx_q  <= '0;
      grid_size_q <= '0;
      num_warps_q <= '0;
      block_size_q<= '0;
      cta_done_q  <= '0;
      for (int i = 0; i < 32; i++) dcr_q[i] <= '0;
    end else begin
      if (dcr_valid && dcr_ready && (dcr_addr >= 12'h010) && (dcr_addr <= 12'h023))
        dcr_q[dcr_addr - 12'h010] <= dcr_data;

      case (state_q)
        ST_IDLE: begin
          if (launch_valid) begin
            grid_size_q  <= gx * gy * gz;
            block_size_q <= block_size;
            num_warps_q  <= (block_size + 32'd31) / 32'd32;
            cta_idx_q    <= '0;
            warp_idx_q   <= '0;
            state_q      <= ST_LAUNCH;
          end
        end
        ST_LAUNCH: begin
          if (activate_valid && activate_ready) begin
            if (warp_idx_q + 32'd1 >= num_warps_q) begin
              warp_idx_q <= '0;
              state_q    <= ST_RUN;
            end else begin
              warp_idx_q <= warp_idx_q + 32'd1;
            end
          end
        end
        ST_RUN: begin
          if (core_idle && (warp_active == '0)) begin
            cta_done_q <= cta_done_q + 32'd1;
            if (cta_idx_q + 32'd1 >= grid_size_q) begin
              state_q <= ST_IDLE;
            end else begin
              cta_idx_q <= cta_idx_q + 32'd1;
              state_q   <= ST_LAUNCH;
            end
          end
        end
        default: state_q <= ST_IDLE;
      endcase
    end
  end

endmodule
