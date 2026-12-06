// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- SIMT core: fetch, issue, register file, execution units,
// writeback, warp state, barriers and the control queue that serialises every
// architectural state change.
//
// Control flow: an instruction that can change architectural warp state
// (branch, jump, warp control) marks its warp as `ctrl_pending` at issue and
// produces a control record. Records from the functional units, the command
// processor, wspawn and the barrier unit enter one queue and are applied one
// per cycle, which keeps the thread-state update port single and ordered.
module gpu_core
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [CORE_W-1:0]             core_id,
  input  cta_info_t                     cta,

  // command processor
  input  logic                          activate_valid,
  output logic                          activate_ready,
  input  logic [WARP_W-1:0]             activate_warp,
  input  logic [XLEN-1:0]               activate_pc,
  input  logic [THREADS_PER_WARP-1:0]   activate_mask,
  input  logic [WCTA_BITS-1:0]          activate_cta,

  output logic [NUM_WARPS-1:0]          warp_active,
  output logic                          core_idle,

  // instruction fetch port
  output mem_req_t                      ifetch_req,
  input  logic                          ifetch_req_ready,
  input  mem_rsp_t                      ifetch_rsp,
  output logic                          ifetch_rsp_ready,

  // data port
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
  output logic [63:0]                   minstret
);

  localparam logic [31:0] ERR_NONE        = 32'd0;
  localparam logic [31:0] ERR_ILLEGAL     = 32'd1;
  localparam logic [31:0] ERR_UNSUPPORTED = 32'd2;
  localparam logic [31:0] ERR_DIVERGENT   = 32'd3;
  localparam logic [31:0] ERR_DIVSTACK    = 32'd4;
  localparam logic [31:0] ERR_WSPAWN      = 32'd5;
  localparam logic [31:0] ERR_TRAP        = 32'd6;
  localparam logic [31:0] ERR_MISALIGNED  = 32'd7;

  // -------------------------------------------------------------------------
  // warp state
  // -------------------------------------------------------------------------
  logic [NUM_WARPS-1:0]         ts_active, ts_waiting;
  logic [NUM_WARPS*WCTA_BITS-1:0] ts_cta;
  logic [WARP_W-1:0]            ts_rsel0, ts_rsel1;
  logic [THREADS_PER_WARP-1:0]  ts_mask0, ts_mask1;
  logic [THREADS_PER_WARP-1:0]  ts_pred0;
  logic [DIV_W-1:0]             ts_sp0;
  logic [WCTA_BITS-1:0]         ts_cta1;
  logic [WARP_W-1:0]            ts_rsel2;
  logic [THREADS_PER_WARP-1:0]  ts_mask2;
  logic [WCTA_BITS-1:0]         ts_cta2;

  logic                         ts_upd_valid;
  logic [WARP_W-1:0]            ts_upd_warp;
  logic [3:0]                   ts_upd_op;
  logic [THREADS_PER_WARP-1:0]  ts_upd_mask, ts_upd_pred;
  logic [WCTA_BITS-1:0]         ts_upd_cta;
  logic [DIV_W-1:0]             ts_upd_sp;
  logic [XLEN-1:0]              ts_upd_pc;
  logic [XLEN-1:0]              ts_upd_result;
  logic                         ts_upd_switch, ts_upd_error;

  logic [NUM_WARPS-1:0]         run_active;
  assign run_active  = ts_active & ~{NUM_WARPS{halted}};
  assign warp_active = ts_active;

  gpu_thread_state u_ts (
    .clk(clk), .rst_n(rst_n),
    .warp_active(ts_active), .warp_waiting(ts_waiting), .warp_cta(ts_cta),
    .rsel(ts_rsel0), .rmask(ts_mask0), .rpred(ts_pred0), .rsp(ts_sp0),
    .rsel1(ts_rsel1), .rmask1(ts_mask1), .rcta1(ts_cta1),
    .rsel2(ts_rsel2), .rmask2(ts_mask2), .rcta2(ts_cta2),
    .upd_valid(ts_upd_valid), .upd_warp(ts_upd_warp), .upd_op(ts_upd_op),
    .upd_mask(ts_upd_mask), .upd_pred(ts_upd_pred), .upd_cta(ts_upd_cta),
    .upd_sp(ts_upd_sp), .upd_pc(ts_upd_pc),
    .upd_result(ts_upd_result), .upd_switch(ts_upd_switch), .upd_error(ts_upd_error)
  );

  // -------------------------------------------------------------------------
  // fetch / issue
  // -------------------------------------------------------------------------
  logic [NUM_WARPS-1:0]   ibuf_valid, ibuf_pop;
  logic [NUM_WARPS*32-1:0] ibuf_instr;
  logic [NUM_WARPS*XLEN-1:0] ibuf_pc;
  logic [NUM_WARPS-1:0]   ctrl_pending_q;
  logic                   pc_set_valid;
  logic [WARP_W-1:0]      pc_set_warp;
  logic [XLEN-1:0]        pc_set_pc;

  gpu_fetch u_fetch (
    .clk(clk), .rst_n(rst_n),
    .warp_active(run_active),
    .warp_fetch_en(run_active & ~ctrl_pending_q),
    .pc_set_valid(pc_set_valid), .pc_set_warp(pc_set_warp), .pc_set_pc(pc_set_pc),
    .ibuf_valid(ibuf_valid), .ibuf_instr(ibuf_instr), .ibuf_pc(ibuf_pc), .ibuf_pop(ibuf_pop),
    .mem_req(ifetch_req), .mem_req_ready(ifetch_req_ready),
    .mem_rsp(ifetch_rsp), .mem_rsp_ready(ifetch_rsp_ready)
  );

  logic [3:0]                  rf_ren, rf_fp, rf_rd_req;
  logic                        rf_rd_ready;
  logic [4*WARP_W-1:0]         rf_warp;
  logic [4*SLICE_W-1:0]        rf_slice;
  logic [4*5-1:0]              rf_reg;
  logic [4*NUM_LANES*XLEN-1:0] rf_rdata;
  logic [3:0]                  rf_rvalid_unused;
  logic [NFU-1:0]              pkt_valid, pkt_ready;
  logic [NFU*PKT_W-1:0]        pkt_data;
  logic                        sb_clr_valid;
  logic [WARP_W-1:0]           sb_clr_warp;
  logic [RT_W-1:0]             sb_clr_type;
  logic [4:0]                  sb_clr_rd;
  logic                        issue_fire, issue_needs_ctrl;
  logic [WARP_W-1:0]           issue_warp;
  logic                        iss_err_illegal, iss_err_unsupported;
  logic [XLEN-1:0]             iss_err_pc;
  logic [31:0]                 iss_err_instr;

  gpu_issue u_issue (
    .clk(clk), .rst_n(rst_n),
    .warp_active(run_active),
    .warp_waiting(ts_waiting),
    .warp_ctrl_pending(ctrl_pending_q),
    .ibuf_valid(ibuf_valid), .ibuf_instr(ibuf_instr), .ibuf_pc(ibuf_pc), .ibuf_pop(ibuf_pop),
    .ts_rsel(ts_rsel0), .ts_mask(ts_mask0),
    .rf_ren(rf_ren), .rf_warp(rf_warp), .rf_slice(rf_slice), .rf_reg(rf_reg), .rf_fp(rf_fp),
    .rf_data(rf_rdata),
    .rf_rd_req(rf_rd_req), .rf_rd_ready(rf_rd_ready),
    .pkt_valid(pkt_valid), .pkt_ready(pkt_ready), .pkt_data(pkt_data),
    .sb_clr_valid(sb_clr_valid), .sb_clr_warp(sb_clr_warp),
    .sb_clr_type(sb_clr_type), .sb_clr_rd(sb_clr_rd),
    .issue_fire(issue_fire), .issue_warp(issue_warp), .issue_needs_ctrl(issue_needs_ctrl),
    .err_illegal(iss_err_illegal), .err_unsupported(iss_err_unsupported),
    .err_pc(iss_err_pc), .err_instr(iss_err_instr),
    .instr_retired(minstret)
  );

  // -------------------------------------------------------------------------
  // register file
  // -------------------------------------------------------------------------
  logic                      rf_wen, rf_wfp;
  logic [WARP_W-1:0]         rf_wwarp;
  logic [SLICE_W-1:0]        rf_wslice;
  logic [4:0]                rf_wreg;
  logic [NUM_LANES*XLEN-1:0] rf_wdata;
  logic [NUM_LANES-1:0]      rf_wlmask;

  gpu_regfile u_rf (
    .clk(clk), .rst_n(rst_n),
    .rd_en(rf_ren), .rd_warp(rf_warp), .rd_slice(rf_slice), .rd_reg(rf_reg), .rd_fp(rf_fp),
    .rd_data(rf_rdata), .rd_valid(rf_rvalid_unused),
    .w_en(rf_wen), .w_warp(rf_wwarp), .w_slice(rf_wslice), .w_reg(rf_wreg), .w_fp(rf_wfp),
    .w_lmask(rf_wlmask), .w_data(rf_wdata),
    .rd_req(rf_rd_req), .rd_ready(rf_rd_ready)
  );

  // -------------------------------------------------------------------------
  // execution units
  // -------------------------------------------------------------------------
  pkt_t  fu_pkt [0:NFU-1];
  always_comb begin
    for (int i = 0; i < NFU; i++) fu_pkt[i] = pkt_t'(pkt_data[i*PKT_W +: PKT_W]);
  end
  // the CSR unit serves the warp of its own packet
  assign ts_rsel2 = fu_pkt[7].warp;

  // ALU
  wb_t    alu_wb, mul_wb, div_wb, sfu_wb, csr_wb, lsu_wb;
  logic   alu_wb_valid, mul_wb_valid, div_wb_valid, sfu_wb_valid, csr_wb_valid, lsu_wb_valid;
  logic   alu_wb_ready, mul_wb_ready, div_wb_ready, sfu_wb_ready, csr_wb_ready, lsu_wb_ready;
  ctrl_t  alu_ctrl, warp_ctrl_out;
  logic   alu_ctrl_valid, warp_ctrl_valid;
  logic   alu_ctrl_ready, warp_ctrl_ready;
  logic   alu_divergent;

  gpu_alu u_alu (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[0]), .in_valid(pkt_valid[0]), .in_ready(pkt_ready[0]),
    .out_wb(alu_wb), .out_valid(alu_wb_valid), .out_ready(alu_wb_ready),
    .out_ctrl(alu_ctrl), .out_ctrl_valid(alu_ctrl_valid), .out_ctrl_ready(alu_ctrl_ready),
    .divergent_branch(alu_divergent)
  );

  gpu_mul u_mul (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[1]), .in_valid(pkt_valid[1]), .in_ready(pkt_ready[1]),
    .out_wb(mul_wb), .out_valid(mul_wb_valid), .out_ready(mul_wb_ready)
  );

  gpu_div u_div (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[2]), .in_valid(pkt_valid[2]), .in_ready(pkt_ready[2]),
    .out_wb(div_wb), .out_valid(div_wb_valid), .out_ready(div_wb_ready)
  );

  // dispatch slot 3 is the floating-point unit, instantiated next to the
  // control and status register unit that supplies its rounding mode

  logic lsu_err_misaligned, lsu_err_local;
  logic lsu_idle;
  logic                        smem_req_valid, smem_req_ready, smem_req_write;
  logic [MEM_ADDR_WIDTH-1:0]   smem_req_addr;
  logic [MEM_BEAT_BYTES-1:0]   smem_req_be;
  logic [MEM_DATA_WIDTH-1:0]   smem_req_wdata, smem_rsp_rdata;
  logic                        smem_rsp_valid;
  logic                        smem_req_amo;
  logic [4:0]                  smem_req_amo_op;
  logic [3:0]                  smem_req_size;
  logic [XLEN-1:0]             smem_req_data2;
  logic [$clog2(MEM_BEAT_BYTES)-1:0] smem_req_off;

  gpu_lsu u_lsu (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[4]), .in_valid(pkt_valid[4]), .in_ready(pkt_ready[4]),
    .cta(cta),
    .mem_req(dmem_req), .mem_req_ready(dmem_req_ready),
    .mem_rsp(dmem_rsp), .mem_rsp_ready(dmem_rsp_ready),
    .smem_req_valid(smem_req_valid), .smem_req_ready(smem_req_ready),
    .smem_req_addr(smem_req_addr), .smem_req_write(smem_req_write),
    .smem_req_be(smem_req_be), .smem_req_wdata(smem_req_wdata),
    .smem_req_amo(smem_req_amo), .smem_req_amo_op(smem_req_amo_op),
    .smem_req_size(smem_req_size), .smem_req_data2(smem_req_data2),
    .smem_req_off(smem_req_off),
    .smem_rsp_rdata(smem_rsp_rdata), .smem_rsp_valid(smem_rsp_valid),
    .out_wb(lsu_wb), .out_valid(lsu_wb_valid), .out_ready(lsu_wb_ready),
    .err_misaligned(lsu_err_misaligned), .err_local_range(lsu_err_local),
    .idle(lsu_idle)
  );

  gpu_smem u_smem (
    .clk(clk), .rst_n(rst_n),
    .req_valid(smem_req_valid), .req_ready(smem_req_ready),
    .req_addr(smem_req_addr), .req_write(smem_req_write),
    .req_be(smem_req_be), .req_wdata(smem_req_wdata),
    .req_amo(smem_req_amo), .req_amo_op(smem_req_amo_op),
    .req_size(smem_req_size), .req_data2(smem_req_data2), .req_off(smem_req_off),
    .rsp_rdata(smem_rsp_rdata), .rsp_valid(smem_rsp_valid)
  );

  gpu_sfu u_sfu (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[5]), .in_valid(pkt_valid[5]), .in_ready(pkt_ready[5]),
    .out_wb(sfu_wb), .out_valid(sfu_wb_valid), .out_ready(sfu_wb_ready)
  );

  gpu_warp_ctrl u_warp_ctrl (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[6]), .in_valid(pkt_valid[6]), .in_ready(pkt_ready[6]),
    .out_ctrl(warp_ctrl_out), .out_ctrl_valid(warp_ctrl_valid), .out_ctrl_ready(warp_ctrl_ready)
  );

  logic csr_unsupported;
  logic csr_init_valid;
  logic [WARP_W-1:0] csr_init_warp;
  logic              csr_init_from_warp;
  logic [WARP_W-1:0] csr_init_src_warp;
  logic [XLEN-1:0]   csr_init_mscratch;
  logic [WARP_W-1:0] csr_frm_rsel;
  logic [2:0]        csr_frm_rdata;
  logic              fpu_flags_valid;
  logic [WARP_W-1:0] fpu_flags_warp;
  logic [4:0]        fpu_flags;
  wb_t               fpu_wb;
  logic              fpu_wb_valid, fpu_wb_ready;
  logic [4:0]        fpu_out_flags;
  logic              fpu_out_flags_valid;
  logic              fpu_err_unsupported;
  logic [2:0]        fpu_frm;

  logic              fpu_in_ready;

  gpu_fpu u_fpu (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[3]), .in_valid(pkt_valid[3]), .in_ready(fpu_in_ready),
    .frm(fpu_frm),
    .out_wb(fpu_wb), .out_valid(fpu_wb_valid), .out_ready(fpu_wb_ready),
    .out_flags(fpu_out_flags), .out_flags_valid(fpu_out_flags_valid),
    .err_unsupported(fpu_err_unsupported)
  );

  // The rounding mode of an FP instruction is either static, encoded in the
  // instruction, or dynamic, taken from frm of the issuing warp. The FPU
  // latches the value when it accepts the packet, so this can be combinational.
  assign fpu_frm = (fu_pkt[3].imm[2:0] == 3'b111) ? csr_frm_rdata : fu_pkt[3].imm[2:0];

  // fcsr, frm and fflags are shared between the FPU and the CSR unit, and the
  // scoreboard does not order them because a CSR access has no register
  // dependency on the FP instruction. Two interlocks keep them ordered:
  //   * the FPU never accepts a packet while a CSR instruction has not been
  //     written back, so it can never latch a stale frm;
  //   * a CSR access to fflags/frm/fcsr waits until the FPU is idle, so a read
  //     that follows an FP instruction always sees its accrued flags.
  // The operand collector serialises instructions, so the two waits can never
  // deadlock: at most one of the two units has a packet on offer at a time.
  assign pkt_ready[3] = fpu_in_ready && !csr_wb_valid;

  logic csr_is_fp_state;
  assign csr_is_fp_state = (fu_pkt[7].imm[11:0] == 12'h001) ||
                          (fu_pkt[7].imm[11:0] == 12'h002) ||
                          (fu_pkt[7].imm[11:0] == 12'h003);

  // The accrued flags belong to the warp of the completed instruction. The
  // signal is level until the beat is taken, and the CSR unit only ORs them
  // into fflags, so holding it is harmless.
  assign fpu_flags_valid = fpu_out_flags_valid;
  assign fpu_flags_warp  = fpu_wb.warp;
  assign fpu_flags       = fpu_out_flags;

  logic csr_in_ready;
  assign pkt_ready[7] = csr_in_ready && !(csr_is_fp_state && !fpu_in_ready);

  gpu_csr u_csr (
    .clk(clk), .rst_n(rst_n),
    .in_pkt(fu_pkt[7]), .in_valid(pkt_valid[7]), .in_ready(csr_in_ready),
    .cta(cta),
    .wcta(ts_cta2),
    .warp_id(fu_pkt[7].warp),
    .core_id(core_id),
    .active_threads(ts_mask2),
    .active_warps(ts_active),
    .mcycle(mcycle),
    .minstret(minstret),
    .init_valid(csr_init_valid), .init_warp(csr_init_warp),
    .init_from_warp(csr_init_from_warp), .init_src_warp(csr_init_src_warp),
    .init_mscratch(csr_init_mscratch),
    .frm_rsel(csr_frm_rsel), .frm_rdata(csr_frm_rdata),
    .fp_flags_valid(fpu_flags_valid), .fp_flags_warp(fpu_flags_warp), .fp_flags(fpu_flags),
    .out_wb(csr_wb), .out_valid(csr_wb_valid), .out_ready(csr_wb_ready),
    .csr_unsupported(csr_unsupported)
  );

  // -------------------------------------------------------------------------
  // writeback
  // -------------------------------------------------------------------------
  logic [NFU-1:0]      wb_src_valid, wb_src_ready;
  logic [NFU*WB_W-1:0] wb_src_data;
  // The synthetic writeback carries a warp-uniform value (the split token or
  // the barrier phase), so it is sequenced over every slice instead of being
  // emitted for slice 0 only.
  logic                syn_valid_q;
  wb_t                 syn_wb_q;
  wb_t                 syn_wb;
  logic [SLICE_W-1:0]  syn_slice_q;
  logic [THREADS_PER_WARP-1:0] syn_mask_q;
  logic [XLEN-1:0]     syn_data_q;

  always_comb begin
    syn_wb       = syn_wb_q;
    syn_wb.slice = syn_slice_q;
    syn_wb.lmask = syn_mask_q[int'(syn_slice_q)*NUM_LANES +: NUM_LANES];
    syn_wb.last  = (syn_slice_q == SLICE_W'(SLICES-1));
    syn_wb.data  = {NUM_LANES{syn_data_q}};
  end

  always_comb begin
    wb_src_valid      = '0;
    wb_src_data       = '0;
    wb_src_valid[0]   = alu_wb_valid;  wb_src_data[0*WB_W +: WB_W] = alu_wb;
    wb_src_valid[1]   = mul_wb_valid;  wb_src_data[1*WB_W +: WB_W] = mul_wb;
    wb_src_valid[2]   = div_wb_valid;  wb_src_data[2*WB_W +: WB_W] = div_wb;
    wb_src_valid[3]   = fpu_wb_valid;  wb_src_data[3*WB_W +: WB_W] = fpu_wb;
    wb_src_valid[4]   = lsu_wb_valid;  wb_src_data[4*WB_W +: WB_W] = lsu_wb;
    wb_src_valid[5]   = sfu_wb_valid;  wb_src_data[5*WB_W +: WB_W] = sfu_wb;
    wb_src_valid[6]   = syn_valid_q;   wb_src_data[6*WB_W +: WB_W] = syn_wb;
    wb_src_valid[7]   = csr_wb_valid;  wb_src_data[7*WB_W +: WB_W] = csr_wb;
  end

  assign alu_wb_ready = wb_src_ready[0];
  assign mul_wb_ready = wb_src_ready[1];
  assign div_wb_ready = wb_src_ready[2];
  assign fpu_wb_ready = wb_src_ready[3];
  assign lsu_wb_ready = wb_src_ready[4];
  assign sfu_wb_ready = wb_src_ready[5];
  assign csr_wb_ready = wb_src_ready[7];

  gpu_writeback u_wb (
    .clk(clk), .rst_n(rst_n),
    .src_valid(wb_src_valid), .src_ready(wb_src_ready), .src_data(wb_src_data),
    .rf_wen(rf_wen), .rf_warp(rf_wwarp), .rf_slice(rf_wslice), .rf_reg(rf_wreg),
    .rf_fp(rf_wfp), .rf_data(rf_wdata), .rf_lmask(rf_wlmask),
    .sb_clr_valid(sb_clr_valid), .sb_clr_warp(sb_clr_warp),
    .sb_clr_type(sb_clr_type), .sb_clr_rd(sb_clr_rd)
  );

  // -------------------------------------------------------------------------
  // barrier unit
  // -------------------------------------------------------------------------
  logic            bar_req_valid, bar_req_ready, bar_req_stall;
  logic [1:0]      bar_req_kind;
  logic [31:0]     bar_req_id;
  logic [CTA_W-1:0] bar_req_cta;
  logic [XLEN-1:0] bar_req_count, bar_req_phase;
  logic            bar_rel_valid, bar_rel_ready;
  logic [WARP_W-1:0] bar_rel_warp;

  gpu_barrier u_bar (
    .clk(clk), .rst_n(rst_n),
    .warp_active(ts_active), .warp_cta(ts_cta),
    .req_valid(bar_req_valid), .req_ready(bar_req_ready), .req_kind(bar_req_kind),
    .req_warp(ts_upd_warp), .req_id(bar_req_id), .req_cta(bar_req_cta),
    .req_count(bar_req_count), .req_stall(bar_req_stall), .req_phase(bar_req_phase),
    .rel_valid(bar_rel_valid), .rel_warp(bar_rel_warp), .rel_ready(bar_rel_ready)
  );

  // -------------------------------------------------------------------------
  // wspawn sequencer and wsync bookkeeping
  // -------------------------------------------------------------------------
  logic            ws_active_q;
  logic [WARP_W-1:0] ws_warp_q;
  logic [XLEN-1:0] ws_count_q, ws_idx_q;
  logic [XLEN-1:0] ws_addr_q;
  logic [CTA_W-1:0] ws_cta_id_q, ws_cta_size_q;
  logic [NUM_WARPS-1:0] wsync_wait_q;
  // one release record per waiting warp: without this the level-sensitive
  // wsync_done would push a duplicate CTRL_RESUME into the control queue on
  // every cycle it stays asserted
  logic [NUM_WARPS-1:0] wsync_rel_req_q;
  // vx_wspawn N,pc activates warps warp+1 .. warp+N-1: the issuing warp keeps
  // running at pc+4 and is not one of the spawned warps.
  logic [WARP_W-1:0] ws_next_warp;
  assign ws_next_warp = ws_warp_q + WARP_W'(ws_idx_q) + WARP_W'(1);

  // A warp's wsync / wspawn-join is satisfied when no other warp of its CTA is
  // still active. Only the CTA identity is compared: warp_cta_t is packed
  // {cta_id, cta_rank, cta_size}, and the per-warp rank differs between the
  // warps of one CTA, so comparing the whole record would never be satisfied.
  logic [NUM_WARPS-1:0] wsync_done;
  always_comb begin
    wsync_done = '0;
    for (int w = 0; w < NUM_WARPS; w++) begin
      logic [CTA_W-1:0] mine;
      logic             others;
      mine   = ts_cta[w*WCTA_BITS + 2*CTA_W +: CTA_W];
      others = 1'b0;
      for (int w2 = 0; w2 < NUM_WARPS; w2++) begin
        if ((w2 != w) && ts_active[w2] &&
            (ts_cta[w2*WCTA_BITS + 2*CTA_W +: CTA_W] == mine))
          others = 1'b1;
      end
      if (wsync_wait_q[w] && !others) wsync_done[w] = 1'b1;
    end
  end

  // -------------------------------------------------------------------------
  // control queue
  // -------------------------------------------------------------------------
  localparam int NSRC = 6;
  ctrl_t src_rec [0:NSRC-1];
  logic [NSRC-1:0] src_valid, src_ready;
  ctrl_t          cq_in, cq_out;
  logic           cq_in_valid, cq_in_ready, cq_out_valid, cq_out_ready;
  logic [2:0]     cq_count_unused;

  always_comb begin
    src_rec[0] = '0;
    src_rec[0].warp = activate_warp;
    src_rec[0].kind = CTRL_ACTIVATE;
    src_rec[0].pc   = activate_pc;
    src_rec[0].mask = activate_mask;
    src_rec[0].cta  = activate_cta;

    src_rec[1] = '0;
    src_rec[1].warp = ws_next_warp;
    src_rec[1].kind = CTRL_ACTIVATE;
    src_rec[1].pc   = ws_addr_q;
    src_rec[1].mask = {THREADS_PER_WARP{1'b1}};
    src_rec[1].cta  = {ws_cta_id_q, CTA_W'(ws_next_warp), ws_cta_size_q};
    src_rec[1].from_wspawn = 1'b1;
    src_rec[1].src_warp    = ws_warp_q;

    src_rec[2] = '0;
    src_rec[2].warp = bar_rel_warp;
    src_rec[2].kind = CTRL_RESUME;

    src_rec[3] = alu_ctrl;

    src_rec[4] = warp_ctrl_out;

    src_rec[5] = '0;
    src_rec[5].kind = CTRL_RESUME;
    for (int w = 0; w < NUM_WARPS; w++) begin
      if (wsync_done[w]) src_rec[5].warp = WARP_W'(w);
    end
  end

  assign src_valid[0] = activate_valid;
  assign src_valid[1] = ws_active_q;
  assign src_valid[2] = bar_rel_valid;
  assign src_valid[3] = alu_ctrl_valid;
  assign src_valid[4] = warp_ctrl_valid;
  assign src_valid[5] = ((wsync_done & wsync_rel_req_q) != '0);

  always_comb begin
    cq_in_valid = 1'b0;
    cq_in       = '0;
    src_ready   = '0;
    for (int i = 0; i < NSRC; i++) begin
      if (!cq_in_valid && src_valid[i]) begin
        cq_in_valid   = 1'b1;
        cq_in         = src_rec[i];
        src_ready[i]  = cq_in_ready;
      end
    end
  end

  assign activate_ready  = src_ready[0];
  assign bar_rel_ready   = src_ready[2];
  assign alu_ctrl_ready  = src_ready[3];
  assign warp_ctrl_ready = src_ready[4];

  gpu_fifo #(.DATA_W(CTRL_BITS), .DEPTH(4)) u_cq (
    .clk(clk), .rst_n(rst_n),
    .in_valid(cq_in_valid), .in_ready(cq_in_ready), .in_data(cq_in),
    .out_valid(cq_out_valid), .out_ready(cq_out_ready), .out_data(cq_out),
    .count(cq_count_unused)
  );

  // -------------------------------------------------------------------------
  // apply one control record
  // -------------------------------------------------------------------------
  // A warp must not retire while the load/store unit still owes it memory
  // traffic: the stores of its last instruction would be lost when the core
  // reports itself idle. The retire record therefore waits for the unit to
  // drain. Nothing else can be blocked by this, because the unit always
  // completes its outstanding requests.
  logic cq_retire_stall;
  // Two reasons to hold the head of the control queue. A vx_tmc(0) retires a
  // warp, so it waits for the LSU to drain first. A split or a barrier arrival
  // hands its destination register to the single synthetic-writeback register
  // below; applying a second one while the first is still walking its slices
  // would overwrite syn_wb_q and restart syn_slice_q, and the first record
  // would then never clear its scoreboard bit. That warp would block forever
  // on any read of that register -- vx_join <token> in the common case, where
  // the four warps of a group all split right after the same barrier release.
  assign cq_retire_stall = ((cq_out.kind == CTRL_TMC) && (cq_out.mask == '0) && !lsu_idle)
                        || (syn_valid_q && ((cq_out.kind == CTRL_SPLIT) ||
                                            (cq_out.kind == CTRL_BAR_ARRIVE)));

  assign cq_out_ready = !halted && !cq_retire_stall;
  assign ts_upd_valid = cq_out_valid && !halted && !cq_retire_stall;
  assign ts_upd_warp  = cq_out.warp;
  assign ts_upd_mask  = cq_out.mask;
  assign ts_upd_pred  = cq_out.pred;
  assign ts_upd_cta   = cq_out.cta;
  assign ts_upd_pc    = cq_out.pc;
  assign ts_rsel1     = cq_out.warp;

  always_comb begin
    ts_upd_op = 4'd0;
    ts_upd_sp = '0;
    bar_req_valid = 1'b0;
    bar_req_kind  = 2'd0;
    // A barrier arrival is a one-cycle event: the control queue keeps the last
    // record on its bus after the record has been consumed, so deriving the
    // request from cq_out.kind alone re-submits the same arrival on every cycle
    // the warp stays parked.  That re-arms a slot the barrier unit has just
    // cleared, the partner of the warp then completes a round nobody is waiting
    // on, and the two warps of a group drift apart until one leaves the kernel
    // loop while the other is still parked.  ts_upd_valid is exactly the
    // "this record is being consumed now" condition.
    // vx_bar/vx_barrier take the barrier id in rs1 as a whole: the pinned
    // software passes get_local_group_id() there, because __syncthreads() is
    // vx_barrier(get_local_group_id(), get_num_sub_groups()).  The slot index is
    // therefore the low bits of the whole id, and the slot is tagged with the
    // hardware CTA the requesting warp belongs to (warp_cta_t is packed
    // {cta_id, cta_rank, cta_size}, so cta_id is the top field).
    bar_req_id    = cq_out.val[31:0];
    bar_req_cta   = ts_cta[ts_upd_warp*WCTA_BITS + 2*CTA_W +: CTA_W];
    bar_req_count = cq_out.val2;
    csr_init_valid = 1'b0;

    case (cq_out.kind)
      CTRL_ACTIVATE: begin
        ts_upd_op     = 4'd1;   // UOP_ACTIVATE
        // gated by cq_out_valid: the queue output keeps the last record on its
        // bus after the record has been consumed, and re-initialising MSCRATCH
        // from a stale record would corrupt a warp that is already running
        csr_init_valid = cq_out_valid && !halted;
      end
      CTRL_TMC: begin
        ts_upd_op = (cq_out.mask == '0) ? 4'd2 : 4'd3;   // retire or set mask
      end
      CTRL_PRED:  ts_upd_op = 4'd4;
      CTRL_SPLIT: ts_upd_op = 4'd5;
      CTRL_JOIN: begin
        ts_upd_op = 4'd6;
        ts_upd_sp = cq_out.val[DIV_W-1:0];
      end
      CTRL_BARRIER: begin
        ts_upd_op      = 4'd7;   // wait
        bar_req_valid  = ts_upd_valid;
        bar_req_kind   = 2'd0;
      end
      CTRL_BAR_ARRIVE: begin
        // vx_barrier_expect_tx marks itself with bit 31 of the rs2 *value*
        // (the expected transaction count). It is not implemented, so it must
        // raise an error instead of being executed as a plain arrival.
        if (!cq_out.val2[31]) begin
          bar_req_valid = ts_upd_valid;
          bar_req_kind  = 2'd1;
        end
      end
      CTRL_BAR_WAIT: begin
        ts_upd_op     = 4'd7;
        bar_req_valid = ts_upd_valid;
        bar_req_kind  = 2'd2;
      end
      // vx_wspawn(1,0) is the join: it parks the issuing warp exactly like
      // vx_wsync does. vx_wspawn N,pc with N <= 1 and pc != 0 activates nothing
      // and must not wait, because the pinned software issues it right before
      // running the worker on the issuing warp itself.
      CTRL_WSPAWN: ts_upd_op = ((cq_out.val <= XLEN'(1)) && (cq_out.val2 == '0)) ? 4'd7 : 4'd0;
      CTRL_WSYNC:  ts_upd_op = 4'd7;
      CTRL_RESUME: ts_upd_op = 4'd8;
      default:     ts_upd_op = 4'd0;
    endcase
  end

  // A warp activated by the command processor starts with MSCRATCH pointing at
  // the kernel-argument block. A warp activated by vx_wspawn inherits the
  // MSCRATCH of the warp that spawned it: the pinned CuPBoP/Vortex software
  // writes MSCRATCH and then spawns warps that read it straight back.
  assign csr_init_warp      = cq_out.warp;
  assign csr_init_from_warp = cq_out.from_wspawn;
  assign csr_init_src_warp  = cq_out.src_warp;
  assign csr_init_mscratch  = cta.kargs_ptr;
  assign csr_frm_rsel       = fu_pkt[3].warp;

  // PC after the record. Only records that can actually change the control
  // flow redirect the fetch PC: activation, branch resolution and a join that
  // switches to a parked path. Every other record must leave the PC alone --
  // in particular CTRL_RESUME carries no PC at all, and applying it as a
  // redirect would send the warp to address zero.
  logic pc_set_kind;
  always_comb begin
    pc_set_kind = (cq_out.kind == CTRL_ACTIVATE) ||
                  (cq_out.kind == CTRL_BRANCH)   ||
                  (cq_out.kind == CTRL_JOIN);
  end

  assign pc_set_valid = ts_upd_valid && pc_set_kind;
  assign pc_set_warp  = cq_out.warp;
  assign pc_set_pc    = (cq_out.kind == CTRL_JOIN && ts_upd_switch)
                      ? ts_upd_result
                      : cq_out.pc;

  // -------------------------------------------------------------------------
  // sequencing
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ctrl_pending_q <= '0;
      syn_valid_q    <= 1'b0;
      syn_wb_q       <= '0;
      syn_slice_q    <= '0;
      syn_mask_q     <= '0;
      syn_data_q     <= '0;
      ws_active_q    <= 1'b0;
      ws_warp_q      <= '0;
      ws_count_q     <= '0;
      ws_idx_q       <= '0;
      ws_addr_q      <= '0;
      ws_cta_id_q    <= '0;
      ws_cta_size_q  <= '0;
      wsync_wait_q   <= '0;
      wsync_rel_req_q <= '0;
      halted         <= 1'b0;
      err_code       <= ERR_NONE;
      err_pc         <= '0;
      err_instr      <= '0;
      mcycle         <= '0;
    end else begin
      mcycle <= mcycle + 64'd1;

      // ---- issue marks control instructions ----------------------------
      if (issue_fire && issue_needs_ctrl) ctrl_pending_q[issue_warp] <= 1'b1;

      // ---- synthetic writeback (split token, barrier phase) -------------
      if (syn_valid_q && wb_src_ready[6]) begin
        if (syn_slice_q == SLICE_W'(SLICES-1)) syn_valid_q <= 1'b0;
        else                                  syn_slice_q <= syn_slice_q + 1'b1;
      end

      // ---- a wsync release record has been handed to the control queue ----
      if (src_valid[5] && src_ready[5]) wsync_rel_req_q[src_rec[5].warp] <= 1'b0;

      // ---- apply --------------------------------------------------------
      if (ts_upd_valid) begin
        // Only a record that an issued instruction can produce clears the
        // warp's control-pending bit. CTRL_ACTIVATE and CTRL_RESUME are not
        // produced by the warp itself, so they must leave it alone -- otherwise
        // a warp could issue instructions past a vx_tmc that has not been
        // applied yet.
        if ((cq_out.kind != CTRL_ACTIVATE) && (cq_out.kind != CTRL_RESUME))
          ctrl_pending_q[cq_out.warp] <= 1'b0;

        if (ts_upd_error) begin
          halted   <= 1'b1;
          err_code <= ERR_DIVSTACK;
          err_pc   <= cq_out.pc;
        end

        case (cq_out.kind)
          CTRL_SPLIT: begin
            // the token goes to every thread that was active at the split, not
            // only to path A: the parked path B must be able to join with it
            syn_valid_q        <= 1'b1;
            syn_slice_q        <= '0;
            syn_mask_q         <= ts_mask1;
            syn_data_q         <= ts_upd_result;
            syn_wb_q           <= '0;
            syn_wb_q.warp      <= cq_out.warp;
            syn_wb_q.rd        <= cq_out.rd;
            syn_wb_q.rd_type   <= cq_out.rd_type;
            syn_wb_q.tag       <= cq_out.tag;
          end
          CTRL_BAR_ARRIVE: begin
            if (cq_out.val2[31]) begin
              halted   <= 1'b1;
              err_code <= ERR_UNSUPPORTED;   // vx_barrier_expect_tx
              err_pc   <= cq_out.pc;
            end else begin
              syn_valid_q      <= 1'b1;
              syn_slice_q      <= '0;
              syn_mask_q       <= ts_mask1;
              syn_data_q       <= bar_req_phase;
              syn_wb_q         <= '0;
              syn_wb_q.warp    <= cq_out.warp;
              syn_wb_q.rd      <= cq_out.rd;
              syn_wb_q.rd_type <= cq_out.rd_type;
              syn_wb_q.tag     <= cq_out.tag;
            end
          end
          CTRL_BRANCH: begin
            if (cq_out.val2[0]) begin
              halted   <= 1'b1;
              err_code <= ERR_DIVERGENT;
              err_pc   <= cq_out.pc;
            end
          end
          CTRL_WSPAWN: begin
            // vx_wspawn N,pc counts the issuing warp, so N-1 warps are spawned.
            // N <= 1 with pc == 0 is the join: the issuing warp waits until every
            // other warp of its CTA has retired. N <= 1 with pc != 0 does nothing.
            if ((cq_out.val <= XLEN'(1)) && (cq_out.val2 == '0)) begin
              wsync_wait_q[cq_out.warp]    <= 1'b1;
              wsync_rel_req_q[cq_out.warp] <= 1'b1;
            end else if (cq_out.val >= XLEN'(2)) begin
              ws_active_q   <= 1'b1;
              ws_warp_q     <= cq_out.warp;
              ws_count_q    <= cq_out.val;
              ws_idx_q      <= '0;
              ws_addr_q     <= cq_out.val2;
              // warp_cta_t is packed {cta_id, cta_rank, cta_size}: cta_id is the
              // most significant field and cta_size the least significant one.
              ws_cta_id_q   <= ts_cta1[WCTA_BITS-1:2*CTA_W];
              ws_cta_size_q <= ts_cta1[CTA_W-1:0];
            end
          end
          CTRL_WSYNC: begin
            wsync_wait_q[cq_out.warp]    <= 1'b1;
            wsync_rel_req_q[cq_out.warp] <= 1'b1;
          end
          CTRL_RESUME: wsync_wait_q[cq_out.warp] <= 1'b0;
          CTRL_TRAP: begin
            halted   <= 1'b1;
            err_code <= ERR_TRAP;
            err_pc   <= cq_out.pc;
          end
          default: ;
        endcase
      end

      // ---- wspawn sequencer --------------------------------------------
      // vx_wspawn N,pc activates warps warp+1 .. warp+N-1, so N-1 records are
      // emitted. A target slot that is still occupied, or a request that does
      // not fit in the remaining warp slots, is a fatal usage error.
      if (ws_active_q && src_ready[1]) begin
        if (ts_active[ws_next_warp]) begin
          halted   <= 1'b1;
          err_code <= ERR_WSPAWN;
        end
        if (ws_idx_q + XLEN'(2) >= ws_count_q) begin
          ws_active_q <= 1'b0;
        end else if ((int'(ws_warp_q) + int'(ws_idx_q) + 2) >= NUM_WARPS) begin
          halted      <= 1'b1;
          err_code    <= ERR_WSPAWN;
          ws_active_q <= 1'b0;
        end else begin
          ws_idx_q <= ws_idx_q + XLEN'(1);
        end
      end

      // ---- error sources ------------------------------------------------
      if (iss_err_illegal && !halted) begin
        halted   <= 1'b1;
        err_code <= iss_err_unsupported ? ERR_UNSUPPORTED : ERR_ILLEGAL;
        err_pc   <= iss_err_pc;
        err_instr<= iss_err_instr;
      end
      if (lsu_err_misaligned && !halted) begin
        halted   <= 1'b1;
        err_code <= ERR_MISALIGNED;
      end
      if (fpu_err_unsupported && !halted) begin
        halted   <= 1'b1;
        err_code <= ERR_UNSUPPORTED;
        err_pc   <= fu_pkt[3].pc;
      end
      // A CSR this revision does not implement must report an error instead of
      // quietly reading as zero.
      if (csr_unsupported && !halted) begin
        halted   <= 1'b1;
        err_code <= ERR_UNSUPPORTED;
        err_pc   <= fu_pkt[7].pc;
      end
    end
  end

  assign core_idle = (ts_active == '0) && !cq_out_valid && !ws_active_q && !syn_valid_q && lsu_idle;

endmodule
