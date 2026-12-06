// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- device top level: NUM_CORES SIMT cores, one CTA dispatcher,
// one CTA launcher per core, a private L1 instruction cache and a private L1
// data cache per core, and one shared L2 cache.
//
// A CTA is never split across cores: shared memory, barriers and the CTA
// identity are core local, so the dispatcher hands a whole CTA to one core and
// the core hosts exactly one CTA at a time.
//
// Memory path
//   core -> L1I / L1D -> arbiter -> L2 -> device memory ports
// The L2 is the coherence point: it answers every store by invalidating the
// line in all L1 caches and in itself, and it forwards stores, atomics and
// non-cacheable accesses to memory unchanged.  Memory therefore always holds
// the newest value, so the host and the testbench can read results without a
// flush.
//
// The memory ports use the unified beat protocol of gpu_pkg, so a testbench
// memory model, an FPGA DDR wrapper or a memory controller can be attached
// without changing the core or the caches.
module gpu_top
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  // reserved: the device id.  The single-core revision used it to tag the one
  // core it contained; the multi-core top derives every core id from the
  // instance index, so this port carries no information today.
  input  logic [CORE_W-1:0]             core_id,

  // device control registers and commands
  input  logic                          dcr_valid,
  output logic                          dcr_ready,
  input  logic [11:0]                   dcr_addr,
  input  logic [31:0]                   dcr_data,
  input  logic                          launch_valid,
  output logic                          launch_ready,
  output logic                          busy,
  output logic [31:0]                   cta_done_count,

  // instruction fetch port (driven by the L2)
  output mem_req_t                      ifetch_req,
  input  logic                          ifetch_req_ready,
  input  mem_rsp_t                      ifetch_rsp,
  output logic                          ifetch_rsp_ready,

  // data port (driven by the L2)
  output mem_req_t                      dmem_req,
  input  logic                          dmem_req_ready,
  input  mem_rsp_t                      dmem_rsp,
  output logic                          dmem_rsp_ready,

  // status
  output logic                          halted,
  output logic [31:0]                   err_code,
  output logic [XLEN-1:0]               err_pc,
  output logic [31:0]                   err_instr,
  output logic [63:0]                   mcycle,
  output logic [63:0]                   minstret,

  // performance monitoring unit: indexed read of the device event counters
  input  logic [3:0]                    pmu_sel,
  input  logic                          pmu_clear,
  output logic [31:0]                   pmu_data
);

  // The instruction cache is two-way; scripts/gen_config.py derives
  // ICACHE_SETS from that assumption.
  localparam int L1I_WAYS = 2;
  localparam int N_L1     = 2 * NUM_CORES;
  localparam bit HAS_L1I  = (ICACHE_SETS > 0);
  localparam bit HAS_L1D  = (L1_SETS > 0);

  // performance event indices, read through pmu_sel
  localparam int PMU_EVENTS    = 16;
  localparam int PMU_CYCLES    = 0;
  localparam int PMU_IDLE      = 1;
  localparam int PMU_WARP_OCC  = 2;
  localparam int PMU_L1I_HIT   = 3;
  localparam int PMU_L1I_MISS  = 4;
  localparam int PMU_L1D_HIT   = 5;
  localparam int PMU_L1D_MISS  = 6;
  localparam int PMU_L1_INV    = 7;
  localparam int PMU_L1_FILL   = 8;
  localparam int PMU_L2_HIT    = 9;
  localparam int PMU_L2_MISS   = 10;
  localparam int PMU_L2_FILL   = 11;
  localparam int PMU_L2_STORE  = 12;
  localparam int PMU_MEM_READ  = 13;
  localparam int PMU_MEM_WRITE = 14;
  localparam int PMU_BYPASS    = 15;

  generate
    if (L1_LINE_BYTES != L2_LINE_BYTES) begin : g_line_mismatch
      $error("gpu_top: the L1 line size must equal the L2 line size");
    end
  endgenerate

  // -------------------------------------------------------------------------
  // device level CTA dispatch
  // -------------------------------------------------------------------------
  logic [NUM_CORES-1:0]            start_valid, start_ready, done_valid;
  logic [NUM_CORES*CTA_BITS-1:0]   start_cta;
  logic [NUM_CORES*32-1:0]         start_cta_idx, start_num_warps, start_block_size;
  logic [NUM_CORES*32-1:0]         start_entry_warps;
  logic [NUM_CORES*XLEN-1:0]       start_pc;
  logic                            disp_err_valid;
  logic [31:0]                     disp_err_code;
  logic                            flush;

  gpu_cta_dispatch u_dispatch (
    .clk(clk), .rst_n(rst_n),
    .dcr_valid(dcr_valid), .dcr_ready(dcr_ready), .dcr_addr(dcr_addr), .dcr_data(dcr_data),
    .launch_valid(launch_valid), .launch_ready(launch_ready),
    .launch_pulse(flush),
    .busy(busy), .cta_done_count(cta_done_count),
    .err_valid(disp_err_valid), .err_code(disp_err_code),
    .start_valid(start_valid), .start_ready(start_ready),
    .start_cta(start_cta), .start_cta_idx(start_cta_idx),
    .start_num_warps(start_num_warps), .start_block_size(start_block_size),
    .start_entry_warps(start_entry_warps),
    .start_pc(start_pc),
    .done_valid(done_valid)
  );

  // -------------------------------------------------------------------------
  // cores and their private L1 caches
  // -------------------------------------------------------------------------
  logic [NUM_CORES-1:0]            core_halted;
  logic [NUM_CORES*32-1:0]         core_err_code;
  logic [NUM_CORES*XLEN-1:0]       core_err_pc;
  logic [NUM_CORES*32-1:0]         core_err_instr;
  logic [NUM_CORES*64-1:0]         core_mcycle, core_minstret;

  logic [N_L1-1:0]                 l1_req_valid, l1_req_ready, l1_rsp_ready;
  logic [N_L1*MEMREQ_W-1:0]        l1_req_data;
  logic [N_L1*MEMRSP_W-1:0]        l1_rsp_data;

  logic                            inv_valid;
  logic [MEM_ADDR_WIDTH-1:0]       inv_addr;
  logic [N_L1-1:0]                 inv_ack;

  logic [NUM_CORES*NUM_WARPS-1:0]  core_warp_active;
  logic [NUM_CORES-1:0]            core_idle_v;
  logic [NUM_CORES-1:0]            l1i_hit, l1i_miss, l1i_inv, l1i_fill, l1i_byp;
  logic [NUM_CORES-1:0]            l1d_hit, l1d_miss, l1d_inv, l1d_fill, l1d_byp;
  logic                            l2_hit, l2_miss, l2_fill, l2_store, l2_byp;

  genvar gc;
  generate
    for (gc = 0; gc < NUM_CORES; gc++) begin : g_core
      cta_info_t                   cta;
      logic                        activate_valid, activate_ready;
      logic [WARP_W-1:0]           activate_warp;
      logic [XLEN-1:0]             activate_pc;
      logic [THREADS_PER_WARP-1:0] activate_mask;
      logic [WCTA_BITS-1:0]        activate_cta;
      logic [NUM_WARPS-1:0]        warp_active;
      logic                        core_idle;

      // core side of the L1 caches
      mem_req_t                    c_if_req, c_dm_req;
      mem_rsp_t                    c_if_rsp, c_dm_rsp;
      logic                        c_if_req_ready, c_if_rsp_ready;
      logic                        c_dm_req_ready, c_dm_rsp_ready;

      // arbiter side of the L1 caches
      mem_req_t                    l1i_m_req, l1d_m_req;
      mem_rsp_t                    l1i_m_rsp, l1d_m_rsp;
      logic                        l1i_m_req_ready, l1i_m_rsp_ready;
      logic                        l1d_m_req_ready, l1d_m_rsp_ready;

      gpu_cta_launch u_launch (
        .clk(clk), .rst_n(rst_n),
        .start_valid(start_valid[gc]), .start_ready(start_ready[gc]),
        .start_cta(cta_info_t'(start_cta[gc*CTA_BITS +: CTA_BITS])),
        .start_cta_idx(start_cta_idx[gc*32 +: 32]),
        .start_num_warps(start_num_warps[gc*32 +: 32]),
        .start_entry_warps(start_entry_warps[gc*32 +: 32]),
        .start_block_size(start_block_size[gc*32 +: 32]),
        .start_pc(start_pc[gc*XLEN +: XLEN]),
        .cta(cta),
        .activate_valid(activate_valid), .activate_ready(activate_ready),
        .activate_warp(activate_warp), .activate_pc(activate_pc),
        .activate_mask(activate_mask), .activate_cta(activate_cta),
        .warp_active(warp_active), .core_idle(core_idle),
        .done_valid(done_valid[gc])
      );

      gpu_core u_core (
        .clk(clk), .rst_n(rst_n),
        .core_id(CORE_W'(gc)), .cta(cta),
        .activate_valid(activate_valid), .activate_ready(activate_ready),
        .activate_warp(activate_warp), .activate_pc(activate_pc),
        .activate_mask(activate_mask), .activate_cta(activate_cta),
        .warp_active(warp_active), .core_idle(core_idle),
        .ifetch_req(c_if_req), .ifetch_req_ready(c_if_req_ready),
        .ifetch_rsp(c_if_rsp), .ifetch_rsp_ready(c_if_rsp_ready),
        .dmem_req(c_dm_req), .dmem_req_ready(c_dm_req_ready),
        .dmem_rsp(c_dm_rsp), .dmem_rsp_ready(c_dm_rsp_ready),
        .halted(core_halted[gc]),
        .err_code(core_err_code[gc*32 +: 32]),
        .err_pc(core_err_pc[gc*XLEN +: XLEN]),
        .err_instr(core_err_instr[gc*32 +: 32]),
        .mcycle(core_mcycle[gc*64 +: 64]),
        .minstret(core_minstret[gc*64 +: 64])
      );

      // ---- L1 instruction cache ------------------------------------------
      if (HAS_L1I) begin : g_l1i
        gpu_cache_l1 #(
          .SETS       (ICACHE_SETS),
          .WAYS       (L1I_WAYS),
          .LINE_BYTES (L1_LINE_BYTES),
          .READ_ONLY  (1'b1)
        ) u_l1i (
          .clk(clk), .rst_n(rst_n), .flush(flush),
          .s_req(c_if_req), .s_req_ready(c_if_req_ready),
          .s_rsp(c_if_rsp), .s_rsp_ready(c_if_rsp_ready),
          .m_req(l1i_m_req), .m_req_ready(l1i_m_req_ready),
          .m_rsp(l1i_m_rsp), .m_rsp_ready(l1i_m_rsp_ready),
          .inv_valid(inv_valid), .inv_addr(inv_addr), .inv_ack(inv_ack[2*gc]),
          .ev_hit(l1i_hit[gc]), .ev_miss(l1i_miss[gc]), .ev_inv(l1i_inv[gc]),
          .ev_fill(l1i_fill[gc]), .ev_bypass(l1i_byp[gc])
        );
      end else begin : g_no_l1i
        assign c_if_req_ready  = l1i_m_req_ready;
        assign l1i_m_req       = c_if_req;
        assign c_if_rsp        = l1i_m_rsp;
        assign l1i_m_rsp_ready = c_if_rsp_ready;
        assign inv_ack[2*gc]   = 1'b1;
        assign l1i_hit[gc]     = 1'b0;
        assign l1i_miss[gc]    = 1'b0;
        assign l1i_inv[gc]     = 1'b0;
        assign l1i_fill[gc]    = 1'b0;
        assign l1i_byp[gc]     = 1'b0;
      end

      // ---- L1 data cache -------------------------------------------------
      if (HAS_L1D) begin : g_l1d
        gpu_cache_l1 #(
          .SETS       (L1_SETS),
          .WAYS       (L1_WAYS),
          .LINE_BYTES (L1_LINE_BYTES),
          .READ_ONLY  (1'b0)
        ) u_l1d (
          .clk(clk), .rst_n(rst_n), .flush(flush),
          .s_req(c_dm_req), .s_req_ready(c_dm_req_ready),
          .s_rsp(c_dm_rsp), .s_rsp_ready(c_dm_rsp_ready),
          .m_req(l1d_m_req), .m_req_ready(l1d_m_req_ready),
          .m_rsp(l1d_m_rsp), .m_rsp_ready(l1d_m_rsp_ready),
          .inv_valid(inv_valid), .inv_addr(inv_addr), .inv_ack(inv_ack[2*gc+1]),
          .ev_hit(l1d_hit[gc]), .ev_miss(l1d_miss[gc]), .ev_inv(l1d_inv[gc]),
          .ev_fill(l1d_fill[gc]), .ev_bypass(l1d_byp[gc])
        );
      end else begin : g_no_l1d
        assign c_dm_req_ready  = l1d_m_req_ready;
        assign l1d_m_req       = c_dm_req;
        assign c_dm_rsp        = l1d_m_rsp;
        assign l1d_m_rsp_ready = c_dm_rsp_ready;
        assign inv_ack[2*gc+1] = 1'b1;
        assign l1d_hit[gc]     = 1'b0;
        assign l1d_miss[gc]    = 1'b0;
        assign l1d_inv[gc]     = 1'b0;
        assign l1d_fill[gc]    = 1'b0;
        assign l1d_byp[gc]     = 1'b0;
      end

      assign core_warp_active[gc*NUM_WARPS +: NUM_WARPS] = warp_active;
      assign core_idle_v[gc] = core_idle;

      // ---- arbiter ports -------------------------------------------------
      assign l1_req_valid[2*gc]                      = l1i_m_req.valid;
      assign l1_req_data[2*gc*MEMREQ_W +: MEMREQ_W]  = l1i_m_req;
      assign l1i_m_req_ready                         = l1_req_ready[2*gc];
      assign l1i_m_rsp = mem_rsp_t'(l1_rsp_data[2*gc*MEMRSP_W +: MEMRSP_W]);
      assign l1_rsp_ready[2*gc]                      = l1i_m_rsp_ready;

      assign l1_req_valid[2*gc+1]                      = l1d_m_req.valid;
      assign l1_req_data[(2*gc+1)*MEMREQ_W +: MEMREQ_W] = l1d_m_req;
      assign l1d_m_req_ready                           = l1_req_ready[2*gc+1];
      assign l1d_m_rsp = mem_rsp_t'(l1_rsp_data[(2*gc+1)*MEMRSP_W +: MEMRSP_W]);
      assign l1_rsp_ready[2*gc+1]                      = l1d_m_rsp_ready;
    end
  endgenerate

  // -------------------------------------------------------------------------
  // L1 arbitration and the shared L2
  // -------------------------------------------------------------------------
  mem_req_t l2_s_req;
  logic     l2_s_req_ready;
  mem_rsp_t l2_s_rsp;
  logic     l2_s_rsp_ready;

  gpu_mem_arbiter #(.N(N_L1)) u_l1_arb (
    .clk(clk), .rst_n(rst_n),
    .s_req_valid(l1_req_valid), .s_req_ready(l1_req_ready), .s_req_data(l1_req_data),
    .s_rsp_valid(), .s_rsp_ready(l1_rsp_ready), .s_rsp_data(l1_rsp_data),
    .m_req(l2_s_req), .m_req_ready(l2_s_req_ready),
    .m_rsp(l2_s_rsp), .m_rsp_ready(l2_s_rsp_ready)
  );

  gpu_cache_l2 #(
    .SETS       (L2_SETS),
    .WAYS       (L2_WAYS),
    .LINE_BYTES (L2_LINE_BYTES),
    .N_PORTS    (N_L1)
  ) u_l2 (
    .clk(clk), .rst_n(rst_n), .flush(flush),
    .s_req(l2_s_req), .s_req_ready(l2_s_req_ready),
    .s_rsp(l2_s_rsp), .s_rsp_ready(l2_s_rsp_ready),
    .if_req(ifetch_req), .if_req_ready(ifetch_req_ready),
    .if_rsp(ifetch_rsp), .if_rsp_ready(ifetch_rsp_ready),
    .dm_req(dmem_req), .dm_req_ready(dmem_req_ready),
    .dm_rsp(dmem_rsp), .dm_rsp_ready(dmem_rsp_ready),
    .inv_valid(inv_valid), .inv_addr(inv_addr), .inv_ack(inv_ack),
    .ev_hit(l2_hit), .ev_miss(l2_miss), .ev_fill(l2_fill),
    .ev_store(l2_store), .ev_bypass(l2_byp)
  );

  // -------------------------------------------------------------------------
  // performance monitoring unit
  // -------------------------------------------------------------------------
  function automatic logic [7:0] pop_cores(input logic [NUM_CORES-1:0] v);
    logic [7:0] n;
    n = 8'd0;
    for (int i = 0; i < NUM_CORES; i++) begin
      if (v[i]) n = n + 8'd1;
    end
    return n;
  endfunction

  function automatic logic [7:0] pop_warps(input logic [NUM_CORES*NUM_WARPS-1:0] v);
    logic [7:0] n;
    n = 8'd0;
    for (int i = 0; i < NUM_CORES*NUM_WARPS; i++) begin
      if (v[i]) n = n + 8'd1;
    end
    return n;
  endfunction

  logic [PMU_EVENTS*8-1:0] pmu_inc;
  logic [7:0]              mem_reads, mem_writes;

  always_comb begin
    mem_reads  = 8'd0;
    mem_writes = 8'd0;
    if (ifetch_req.valid && ifetch_req_ready) begin
      if (ifetch_req.write) mem_writes = mem_writes + 8'd1;
      else                 mem_reads  = mem_reads + 8'd1;
    end
    if (dmem_req.valid && dmem_req_ready) begin
      if (dmem_req.write) mem_writes = mem_writes + 8'd1;
      else                mem_reads  = mem_reads + 8'd1;
    end

    pmu_inc = '0;
    pmu_inc[PMU_CYCLES*8    +: 8] = 8'd1;
    pmu_inc[PMU_IDLE*8      +: 8] = (&core_idle_v) ? 8'd1 : 8'd0;
    pmu_inc[PMU_WARP_OCC*8  +: 8] = pop_warps(core_warp_active);
    pmu_inc[PMU_L1I_HIT*8   +: 8] = pop_cores(l1i_hit);
    pmu_inc[PMU_L1I_MISS*8  +: 8] = pop_cores(l1i_miss);
    pmu_inc[PMU_L1D_HIT*8   +: 8] = pop_cores(l1d_hit);
    pmu_inc[PMU_L1D_MISS*8  +: 8] = pop_cores(l1d_miss);
    pmu_inc[PMU_L1_INV*8    +: 8] = pop_cores(l1i_inv) + pop_cores(l1d_inv);
    pmu_inc[PMU_L1_FILL*8   +: 8] = pop_cores(l1i_fill) + pop_cores(l1d_fill);
    pmu_inc[PMU_L2_HIT*8    +: 8] = {7'd0, l2_hit};
    pmu_inc[PMU_L2_MISS*8   +: 8] = {7'd0, l2_miss};
    pmu_inc[PMU_L2_FILL*8   +: 8] = {7'd0, l2_fill};
    pmu_inc[PMU_L2_STORE*8  +: 8] = {7'd0, l2_store};
    pmu_inc[PMU_MEM_READ*8  +: 8] = mem_reads;
    pmu_inc[PMU_MEM_WRITE*8 +: 8] = mem_writes;
    pmu_inc[PMU_BYPASS*8    +: 8] = pop_cores(l1i_byp) + pop_cores(l1d_byp) +
                                   {7'd0, l2_byp};
  end

  if (PMU_ENABLE != 0) begin : g_pmu
    gpu_pmu #(
      .N_EVENTS (PMU_EVENTS),
      .SEL_W    (4)
    ) u_pmu (
      .clk(clk), .rst_n(rst_n), .clear(pmu_clear),
      .ev_inc(pmu_inc), .sel(pmu_sel), .data(pmu_data)
    );
  end else begin : g_no_pmu
    assign pmu_data = 32'd0;
  end

  // -------------------------------------------------------------------------
  // device status
  // -------------------------------------------------------------------------
  // The device cycle counter is the counter of core 0: every core runs on the
  // same clock from the same reset, so they are all equal.
  assign mcycle = core_mcycle[63:0];

  always_comb begin
    minstret = 64'd0;
    for (int i = 0; i < NUM_CORES; i++) minstret = minstret + core_minstret[i*64 +: 64];
  end

  always_comb begin
    halted     = disp_err_valid;
    err_code   = disp_err_code;
    err_pc     = '0;
    err_instr  = '0;
    for (int i = 0; i < NUM_CORES; i++) begin
      if (core_halted[i] && !halted) begin
        halted    = 1'b1;
        err_code  = core_err_code[i*32 +: 32];
        err_pc    = core_err_pc[i*XLEN +: XLEN];
        err_instr = core_err_instr[i*32 +: 32];
      end
    end
  end

endmodule
