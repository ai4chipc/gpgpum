// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- device level CTA dispatcher.
//
// Owns the device control registers, walks the grid and hands every CTA to a
// core whose launcher is idle.  A CTA is never split across cores, because
// shared memory, barriers and the CTA identity are core local.
//
// The DCR block follows the KMU register names of spec/abi.md.  The numeric
// addresses are our own choice (the upstream numbers are an open question,
// OQ-ABI-2) and are the contract between this block and software/driver.
module gpu_cta_dispatch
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
  // one-cycle pulse when a launch is accepted; the caches use it to drop
  // everything they hold, because the host may have rewritten memory
  output logic                          launch_pulse,
  output logic                          busy,
  output logic [31:0]                   cta_done_count,

  // device level error: a CTA that needs more warps than the core has
  output logic                          err_valid,
  output logic [31:0]                   err_code,

  // per core CTA start
  output logic [NUM_CORES-1:0]            start_valid,
  input  logic [NUM_CORES-1:0]            start_ready,
  output logic [NUM_CORES*CTA_BITS-1:0]   start_cta,
  output logic [NUM_CORES*32-1:0]         start_cta_idx,
  output logic [NUM_CORES*32-1:0]         start_num_warps,
  output logic [NUM_CORES*32-1:0]         start_entry_warps,
  output logic [NUM_CORES*32-1:0]         start_block_size,
  output logic [NUM_CORES*XLEN-1:0]       start_pc,

  // per core CTA completion
  input  logic [NUM_CORES-1:0]            done_valid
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
  // Number of warps a CTA enters with.  0 (the reset value) keeps the KMU
  // behaviour of one warp per 32 threads of the block, all starting at the
  // entry PC.  A CuPBoP kernel built without KMU_ENABLE enters on warp 0 alone
  // and brings the other warps up itself with vx_wspawn -- vx_start.S does it
  // once for init_regs and main() does it again through vx_spawn_threads -- so
  // that software programs 1 here.  Pre-activating more than one warp would
  // make vx_start.S's own vx_wspawn land on an occupied slot.
  localparam logic [11:0] DCR_ENTRY_WARPS     = 12'h024;
  localparam logic [11:0] DCR_CLUSTER_DIM_Y   = 12'h022;
  localparam logic [11:0] DCR_CLUSTER_DIM_Z   = 12'h023;

  // a CTA that needs more warps than a core has cannot be executed correctly
  localparam logic [31:0] ERR_CTA_TOO_BIG = 32'd8;

  localparam logic [1:0] ST_IDLE = 2'd0;
  localparam logic [1:0] ST_RUN  = 2'd1;
  localparam logic [1:0] ST_ERR  = 2'd2;

  logic [31:0] dcr_q [0:31];
  logic [1:0]  state_q;
  logic [31:0] cta_idx_q;
  logic [31:0] grid_size_q;
  logic [31:0] num_warps_q;
  logic [31:0] entry_warps_q;
  logic [31:0] block_size_q;
  logic [31:0] cta_done_q;
  // Round-robin core pointer.  The width and the wrap value are named
  // localparams rather than written inline: a constant function call cannot be
  // used as a casting type in every synthesis front end, and the inline form
  // had to repeat the $clog2 expression anyway.
  localparam int RR_W = $clog2(NUM_CORES > 1 ? NUM_CORES : 2);
  localparam logic [RR_W-1:0] RR_LAST = RR_W'(NUM_CORES - 1);
  logic [RR_W-1:0] rr_q;

  assign dcr_ready      = (state_q == ST_IDLE);
  assign launch_ready   = (state_q == ST_IDLE);
  assign launch_pulse   = launch_valid && launch_ready;
  assign busy           = (state_q != ST_IDLE);
  assign cta_done_count = cta_done_q;
  assign err_valid      = (state_q == ST_ERR);
  // The code is only meaningful while the error is asserted.  Driving the
  // constant unconditionally made the device report a CTA-too-big error on
  // every successful launch.
  assign err_code       = (state_q == ST_ERR) ? ERR_CTA_TOO_BIG : 32'd0;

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

  cta_info_t cta_n;
  always_comb begin
    cta_n.block_id_x  = bid_x;
    cta_n.block_id_y  = bid_y;
    cta_n.block_id_z  = bid_z;
    cta_n.block_dim_x = bx;
    cta_n.block_dim_y = by;
    cta_n.block_dim_z = bz;
    cta_n.grid_dim_x  = gx;
    cta_n.grid_dim_y  = gy;
    cta_n.grid_dim_z  = gz;
    cta_n.lmem_base   = lmem_base;
    cta_n.kernel_entry= {dcr_q[DCR_KERNEL_ENTRY_HI - 12'h010], dcr_q[DCR_KERNEL_ENTRY_LO - 12'h010]};
    cta_n.kargs_ptr   = {dcr_q[DCR_STARTUP_ARG_HI - 12'h010], dcr_q[DCR_STARTUP_ARG_LO - 12'h010]};
  end

  logic [XLEN-1:0] startup_pc;
  assign startup_pc = {dcr_q[DCR_STARTUP_ADDR_HI - 12'h010],
                       dcr_q[DCR_STARTUP_ADDR_LO - 12'h010]};

  // threads per CTA and the matching warp count (rounded up); an empty CTA
  // still gets one warp so that the launch handshake stays well defined
  logic [31:0] block_size;
  assign block_size = (dcr_q[DCR_BLOCK_SIZE - 12'h010] != 0)
                    ? dcr_q[DCR_BLOCK_SIZE - 12'h010]
                    : (bx * by * bz);

  // warps the CTA enters with: the programmed value, or one per 32 threads
  logic [31:0] entry_warps;
  always_comb begin
    entry_warps = dcr_q[DCR_ENTRY_WARPS - 12'h010];
    // a programmed value is taken as is (it is >= 1 by construction); zero
    // selects the default of one warp per 32 threads of the block
    if (entry_warps == 32'd0)              entry_warps = (block_size + 32'd31) / 32'd32;
    else if (entry_warps > 32'(NUM_WARPS)) entry_warps = 32'(NUM_WARPS);
  end

  // ---- core selection ----------------------------------------------------
  logic [NUM_CORES-1:0] pick;
  logic                 any_free;
  always_comb begin
    pick     = '0;
    any_free = 1'b0;
    for (int i = 0; i < NUM_CORES; i++) begin
      int unsigned idx;
      idx = (int'(rr_q) + i) % NUM_CORES;
      if (!any_free && start_ready[idx]) begin
        any_free   = 1'b1;
        pick[idx]  = 1'b1;
      end
    end
  end

  logic have_cta;
  assign have_cta = (state_q == ST_RUN) && (cta_idx_q < grid_size_q);

  always_comb begin
    start_valid = '0;
    if (have_cta && any_free) start_valid = pick;
    for (int i = 0; i < NUM_CORES; i++) begin
      start_cta[i*CTA_BITS +: CTA_BITS] = cta_n;
      start_cta_idx[i*32 +: 32]         = cta_idx_q;
      start_num_warps[i*32 +: 32]       = num_warps_q;
      start_entry_warps[i*32 +: 32]     = entry_warps_q;
      start_block_size[i*32 +: 32]      = block_size_q;
      start_pc[i*XLEN +: XLEN]          = startup_pc;
    end
  end

  logic fire;
  assign fire = |(start_valid & start_ready);

  logic [31:0] done_now;
  always_comb begin
    done_now = 32'd0;
    for (int i = 0; i < NUM_CORES; i++) begin
      if (done_valid[i]) done_now = done_now + 32'd1;
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q      <= ST_IDLE;
      cta_idx_q    <= '0;
      grid_size_q  <= '0;
      num_warps_q  <= '0;
      entry_warps_q<= '0;
      block_size_q <= '0;
      cta_done_q   <= '0;
      rr_q         <= '0;
      for (int i = 0; i < 32; i++) dcr_q[i] <= '0;
    end else begin
      if (dcr_valid && dcr_ready && (dcr_addr >= 12'h010) && (dcr_addr <= 12'h024))
        dcr_q[dcr_addr - 12'h010] <= dcr_data;

      case (state_q)
        ST_IDLE: begin
          if (launch_valid) begin
            // an empty grid is a legal no-op launch
            if ((gx * gy * gz) == 32'd0) begin
              state_q <= ST_IDLE;
            end else if (((block_size + 32'd31) / 32'd32) > 32'(NUM_WARPS)) begin
              state_q <= ST_ERR;
            end else begin
              grid_size_q  <= gx * gy * gz;
              block_size_q <= block_size;
              num_warps_q  <= (block_size + 32'd31) / 32'd32;
              entry_warps_q<= entry_warps;
              cta_idx_q    <= '0;
              cta_done_q   <= '0;
              state_q      <= ST_RUN;
            end
          end
        end
        ST_RUN: begin
          if (fire) begin
            cta_idx_q <= cta_idx_q + 32'd1;
            rr_q      <= (rr_q == RR_LAST) ? '0 : (rr_q + 1'b1);
          end
          if (done_now != 32'd0) cta_done_q <= cta_done_q + done_now;
          if ((cta_done_q + done_now) >= grid_size_q) state_q <= ST_IDLE;
        end
        ST_ERR: begin
          // the error is sticky until reset: software has to reprogram the
          // device, and a smaller block size is the only way forward
          state_q <= ST_ERR;
        end
        default: state_q <= ST_IDLE;
      endcase
    end
  end

endmodule
