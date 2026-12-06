// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- load/store unit with a memory coalescer.
//
// An instruction is collected slice by slice into a warp-wide address/data
// buffer. The coalescer then walks the active threads: it picks the lowest
// thread that is still pending, groups every pending thread that falls in the
// same memory beat (and in the same address space) and issues one beat-wide
// request for the group. Atomics, LR and SC are never coalesced: each of them
// is one request, because each is its own atomic operation.
//
// Addresses inside the CTA local-memory aperture are routed to the on-chip
// shared memory instead of the memory system (spec/memory_model.md 1.3/2.1).
// Requests are issued one at a time, so responses are naturally in order and
// no memory disambiguation is needed.
module gpu_lsu
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  input  pkt_t                          in_pkt,
  input  logic                          in_valid,
  output logic                          in_ready,

  input  cta_info_t                     cta,

  // memory system
  output mem_req_t                      mem_req,
  input  logic                          mem_req_ready,
  input  mem_rsp_t                      mem_rsp,
  output logic                          mem_rsp_ready,

  // shared memory
  output logic                          smem_req_valid,
  input  logic                          smem_req_ready,
  output logic [MEM_ADDR_WIDTH-1:0]     smem_req_addr,
  output logic                          smem_req_write,
  output logic [MEM_BEAT_BYTES-1:0]     smem_req_be,
  output logic [MEM_DATA_WIDTH-1:0]     smem_req_wdata,
  output logic                          smem_req_amo,
  output logic [4:0]                    smem_req_amo_op,
  output logic [3:0]                    smem_req_size,
  output logic [XLEN-1:0]               smem_req_data2,
  output logic [$clog2(MEM_BEAT_BYTES)-1:0] smem_req_off,
  input  logic [MEM_DATA_WIDTH-1:0]     smem_rsp_rdata,
  input  logic                          smem_rsp_valid,

  output wb_t                           out_wb,
  output logic                          out_valid,
  input  logic                          out_ready,

  output logic                          err_misaligned,
  output logic                          err_local_range,

  // no instruction in flight and no writeback beat outstanding; a warp may only
  // retire once this is true, otherwise its stores can still be in the memory
  // system when the core reports itself idle
  output logic                          idle
);

  localparam logic [2:0] ST_IDLE    = 3'd0;
  localparam logic [2:0] ST_COLLECT = 3'd1;
  localparam logic [2:0] ST_REQ     = 3'd2;
  localparam logic [2:0] ST_WAIT    = 3'd3;
  localparam logic [2:0] ST_WB      = 3'd4;

  localparam int BEAT_OFF_W = $clog2(MEM_BEAT_BYTES);

  logic [2:0]      state_q;
  logic [5:0]      op_q;
  logic [3:0]      size_q;
  logic            signed_q;
  logic            is_amo_q;
  logic            is_write_q;
  logic            need_wb_q;
  logic [4:0]      amo_op_q;
  logic [7:0]      tag_q;
  logic [4:0]      rd_q;
  logic [RT_W-1:0] rdt_q;
  logic            nanbox_q;   // FLW: NaN-box the 32-bit word into 64 bits
  logic [WARP_W-1:0] warp_q;
  logic [THREADS_PER_WARP-1:0] tmask_q;
  logic [SLICE_W-1:0] wb_slice_q;

  logic [XLEN-1:0] t_addr_q  [0:THREADS_PER_WARP-1];
  logic [XLEN-1:0] t_wdata_q [0:THREADS_PER_WARP-1];
  logic [XLEN-1:0] t_rdata_q [0:THREADS_PER_WARP-1];
  logic [THREADS_PER_WARP-1:0] valid_q;
  logic [THREADS_PER_WARP-1:0] done_q;

  // LR/SC reservation, one slot per lane.  A single core-wide slot cannot
  // make progress when several warps interleave LR/SC pairs on one address: the
  // next warp's LR overwrites the reservation before the first warp's SC
  // arrives, so every SC fails and the retry loop never terminates.  Per-lane
  // slots also give a warp-wide SC the compare-and-swap semantics it needs: the
  // first lane to succeed writes and drops every reservation, so the remaining
  // lanes of the same instruction fail and retry.
  logic [THREADS_PER_WARP-1:0] resv_valid_q;
  logic [XLEN-1:0]             resv_addr_q [0:THREADS_PER_WARP-1];
  // per-lane SC verdict, captured when that lane's transaction completes
  logic [THREADS_PER_WARP-1:0] sc_fail_q;

  // -------------------------------------------------------------------------
  // per-instruction attributes
  // -------------------------------------------------------------------------
  function automatic logic [3:0] op_size(input logic [5:0] op, input logic op32);
    case (op)
      LSU_LB, LSU_LBU, LSU_SB:                return 4'd1;
      LSU_LH, LSU_LHU, LSU_SH:                return 4'd2;
      LSU_LW, LSU_LWU, LSU_SW, LSU_FLW, LSU_FSW: return 4'd4;
      LSU_LD, LSU_SD, LSU_FLD, LSU_FSD:       return 4'd8;
      LSU_AMO, LSU_LR, LSU_SC:                return op32 ? 4'd4 : 4'd8;
      default:                                return 4'd8;
    endcase
  endfunction

  function automatic logic op_signed(input logic [5:0] op);
    return (op == LSU_LB) || (op == LSU_LH) || (op == LSU_LW);
  endfunction

  // A single-precision load must set the upper 32 bits of the destination
  // floating-point register; otherwise the word is not a valid single-precision
  // value and every operation on it would read a NaN.
  function automatic logic op_nanbox(input logic [5:0] op);
    return (op == LSU_FLW);
  endfunction

  function automatic logic op_is_write(input logic [5:0] op);
    return (op == LSU_SB) || (op == LSU_SH) || (op == LSU_SW) || (op == LSU_SD) ||
           (op == LSU_FSW) || (op == LSU_FSD) || (op == LSU_SC) || (op == LSU_AMO);
  endfunction

  function automatic logic op_is_amo(input logic [5:0] op);
    return (op == LSU_AMO) || (op == LSU_LR) || (op == LSU_SC);
  endfunction

  function automatic logic op_needs_wb(input logic [5:0] op);
    return (op == LSU_LB) || (op == LSU_LH) || (op == LSU_LW) || (op == LSU_LD) ||
           (op == LSU_LBU) || (op == LSU_LHU) || (op == LSU_LWU) ||
           (op == LSU_FLW) || (op == LSU_FLD) ||
           (op == LSU_AMO) || (op == LSU_LR) || (op == LSU_SC);
  endfunction

  // -------------------------------------------------------------------------
  // coalescer
  // -------------------------------------------------------------------------
  logic [THREADS_PER_WARP-1:0] pending;
  logic [4:0]   leader;
  logic         leader_valid;
  logic [XLEN-1:0] leader_addr;
  logic [XLEN-1:0] beat_addr;
  logic         leader_local;
  logic [THREADS_PER_WARP-1:0] group;
  logic [MEM_BEAT_BYTES-1:0]   req_be;
  logic [MEM_DATA_WIDTH-1:0]   req_wdata;
  logic [XLEN-1:0]             req_data2;

  assign pending = valid_q & ~done_q;

  always_comb begin
    leader_valid = 1'b0;
    leader       = '0;
    for (int t = THREADS_PER_WARP-1; t >= 0; t--) begin
      if (pending[t]) begin
        leader_valid = 1'b1;
        leader       = 5'(t);
      end
    end
  end

  assign leader_addr  = t_addr_q[leader];
  // the beat address keeps the full XLEN so that apertures above 4 GiB
  // (the local-memory window at 0x1_FFFF_0000) are not truncated
  assign beat_addr    = leader_addr & ~(XLEN'(MEM_BEAT_BYTES) - XLEN'(1));
  assign leader_local = (leader_addr >= cta.lmem_base) &&
                        (leader_addr < (cta.lmem_base + XLEN'(SHARED_MEMORY_SIZE)));

  always_comb begin
    group = '0;
    for (int t = 0; t < THREADS_PER_WARP; t++) begin
      logic same_beat, same_space;
      same_beat  = ((t_addr_q[t] & ~(XLEN'(MEM_BEAT_BYTES) - XLEN'(1))) == beat_addr);
      same_space = ((t_addr_q[t] >= cta.lmem_base) &&
                    (t_addr_q[t] < (cta.lmem_base + XLEN'(SHARED_MEMORY_SIZE)))) == leader_local;
      if (pending[t] && same_beat && same_space) begin
        if (is_amo_q) group[t] = (5'(t) == leader);
        else          group[t] = 1'b1;
      end
    end
  end

  // build the byte enables and write data of the group
  always_comb begin
    req_be    = '0;
    req_wdata = '0;
    req_data2 = '0;
    for (int t = 0; t < THREADS_PER_WARP; t++) begin
      logic [BEAT_OFF_W-1:0] off;
      off = t_addr_q[t][BEAT_OFF_W-1:0];
      if (group[t]) begin
        for (int b = 0; b < 8; b++) begin
          if ((b < int'(size_q)) && (int'(off) + b < MEM_BEAT_BYTES)) begin
            if (!req_be[int'(off) + b]) begin
              req_be[int'(off) + b] = 1'b1;
              if (is_write_q)
                req_wdata[(int'(off) + b)*8 +: 8] = t_wdata_q[t][b*8 +: 8];
            end
          end
        end
        if (5'(t) == leader) req_data2 = t_rdata_q[t];  // amocas expected value
      end
    end
  end

  // -------------------------------------------------------------------------
  // request / response
  // -------------------------------------------------------------------------
  logic req_is_local;
  assign req_is_local = leader_local;

  // an SC without a matching reservation must not write and reports failure
  logic sc_fail;
  assign sc_fail = (op_q == LSU_SC) &&
                   (!resv_valid_q[leader] || (resv_addr_q[leader] != leader_addr));

  // this revision hosts one CTA per core, so the aperture bound is the whole
  // shared-memory array; a larger window is ordinary memory (the stack)
  //
  // This port is driven by the constant alone.  It used to be cleared in the
  // reset branch of the sequencing block as well, which made the net carry two
  // drivers -- the constant and a flip-flop that was never set.  Verilator and
  // Yosys both accepted that; Design Compiler rejected it (ELAB-368).
  assign err_local_range = 1'b0;

  always_comb begin
    // leader_valid gates the request: once every thread has been served the
    // coalescer must not present another (all-zero byte-enable) transaction
    mem_req.valid  = (state_q == ST_REQ) && leader_valid && !req_is_local;
    mem_req.addr   = beat_addr[MEM_ADDR_WIDTH-1:0];
    mem_req.write  = is_write_q && !sc_fail;
    mem_req.size   = 8'(MEM_BEAT_BYTES);
    mem_req.attr   = is_amo_q ? MEM_ATTR_AMO : MEM_ATTR_GLOBAL;
    mem_req.data   = req_wdata;
    mem_req.be     = req_be;
    mem_req.warp   = warp_q;
    mem_req.tag    = tag_q;
    mem_req.amo_op = amo_op_q;
    mem_req.data2  = req_data2;

    smem_req_valid = (state_q == ST_REQ) && leader_valid && req_is_local;
    smem_req_addr  = beat_addr[MEM_ADDR_WIDTH-1:0] - cta.lmem_base[MEM_ADDR_WIDTH-1:0];
    smem_req_write = is_write_q && !sc_fail;
    smem_req_be    = req_be;
    smem_req_wdata = req_wdata;
    // the shared memory performs the read-modify-write at the banks
    // (spec/memory_model.md 2.3), so it needs the operation and the window
    smem_req_amo    = (state_q == ST_REQ) && leader_valid && req_is_local &&
                      (op_q == LSU_AMO);
    smem_req_amo_op = amo_op_q;
    smem_req_size   = size_q;
    smem_req_data2  = req_data2;
    smem_req_off    = leader_addr[BEAT_OFF_W-1:0];
  end

  assign mem_rsp_ready = 1'b1;

  // response data for the group
  logic [MEM_DATA_WIDTH-1:0] rsp_data;
  logic                     rsp_fire;
  assign rsp_data = req_is_local ? smem_rsp_rdata : mem_rsp.data;
  assign rsp_fire = (state_q == ST_WAIT) &&
                    (req_is_local ? smem_rsp_valid : (mem_rsp.valid && (mem_rsp.warp == warp_q)));

  // -------------------------------------------------------------------------
  // sequencing
  // -------------------------------------------------------------------------
  assign in_ready = (state_q == ST_IDLE) || (state_q == ST_COLLECT);
  assign idle     = (state_q == ST_IDLE) && !out_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q      <= ST_IDLE;
      op_q         <= '0;
      size_q       <= '0;
      signed_q     <= 1'b0;
      nanbox_q     <= 1'b0;
      is_amo_q     <= 1'b0;
      is_write_q   <= 1'b0;
      need_wb_q    <= 1'b0;
      amo_op_q     <= '0;
      tag_q        <= '0;
      rd_q         <= '0;
      rdt_q        <= '0;
      warp_q       <= '0;
      tmask_q      <= '0;
      wb_slice_q   <= '0;
      valid_q      <= '0;
      done_q       <= '0;
      resv_valid_q <= '0;
      sc_fail_q    <= '0;
      err_misaligned  <= 1'b0;
      out_valid    <= 1'b0;
      out_wb       <= '0;
      for (int t = 0; t < THREADS_PER_WARP; t++) begin
        t_addr_q[t]   <= '0;
        t_wdata_q[t]  <= '0;
        t_rdata_q[t]  <= '0;
        resv_addr_q[t] <= '0;
      end
    end else begin
      if (out_valid && out_ready) out_valid <= 1'b0;

      case (state_q)
        ST_IDLE, ST_COLLECT: begin
          if (in_valid && in_ready) begin
            if (in_pkt.first) begin
              op_q       <= in_pkt.op;
              size_q     <= op_size(in_pkt.op, in_pkt.op32);
              // amo*.w and lr.w write the sign-extended old value, like lw
              signed_q   <= op_signed(in_pkt.op) ||
                            (op_is_amo(in_pkt.op) && in_pkt.op32);
              nanbox_q   <= op_nanbox(in_pkt.op);
              is_amo_q   <= op_is_amo(in_pkt.op);
              is_write_q <= op_is_write(in_pkt.op);
              need_wb_q  <= op_needs_wb(in_pkt.op);
              // a fresh instruction has no SC verdict yet: every lane that is
              // served writes its own, and the writeback reads it back
              sc_fail_q  <= '0;
              amo_op_q   <= in_pkt.imm[4:0];
              tag_q      <= in_pkt.tag;
              rd_q       <= in_pkt.rd;
              rdt_q      <= in_pkt.rd_type;
              warp_q     <= in_pkt.warp;
              tmask_q    <= in_pkt.tmask;
              valid_q    <= '0;
              done_q     <= '0;
            end
            for (int l = 0; l < NUM_LANES; l++) begin
              logic [4:0]    t;
              logic [XLEN-1:0] ea;
              t = 5'(int'(in_pkt.slice) * NUM_LANES + l);
              // an AMO carries its operation in imm[4:0], so the effective
              // address of an AMO/LR/SC is rs1 alone
              ea = op_is_amo(in_pkt.op)
                 ? in_pkt.src1[l*XLEN +: XLEN]
                 : (in_pkt.src1[l*XLEN +: XLEN] + in_pkt.imm);
              if (in_pkt.lmask[l]) begin
                valid_q[t]  <= 1'b1;
                t_addr_q[t] <= ea;
                // Zacas amocas: rd carries the expected value on input and
                // receives the old value on output, rs2 carries the new value
                t_wdata_q[t] <= in_pkt.src2[l*XLEN +: XLEN];
                t_rdata_q[t] <= ((in_pkt.op == LSU_AMO) && (in_pkt.imm[4:0] == AMO_CAS))
                             ? in_pkt.src3[l*XLEN +: XLEN]
                             : '0;
                if ((ea & XLEN'(op_size(in_pkt.op, in_pkt.op32) - 1)) != '0)
                  err_misaligned <= 1'b1;
              end
            end
            if (in_pkt.last) state_q <= ST_REQ;
            else             state_q <= ST_COLLECT;
          end
        end

        ST_REQ: begin
          if (leader_valid) begin
            if (req_is_local) begin
              if (smem_req_ready) state_q <= ST_WAIT;
            end else begin
              if (mem_req_ready) state_q <= ST_WAIT;
            end
          end else begin
            wb_slice_q <= '0;
            state_q    <= need_wb_q ? ST_WB : ST_IDLE;
          end
        end

        ST_WAIT: begin
          if (rsp_fire) begin
            for (int t = 0; t < THREADS_PER_WARP; t++) begin
              if (group[t]) begin
                logic [BEAT_OFF_W-1:0] off;
                logic [XLEN-1:0]       raw;
                off = t_addr_q[t][BEAT_OFF_W-1:0];
                raw = '0;
                for (int b = 0; b < 8; b++) begin
                  if ((b < int'(size_q)) && (int'(off) + b < MEM_BEAT_BYTES))
                    raw[b*8 +: 8] = rsp_data[(int'(off) + b)*8 +: 8];
                end
                if (signed_q && (size_q != 4'd8) && raw[size_q*8-1]) begin
                  // Constant trip count: the lower bound must not depend on
                  // size_q, because a synthesis frontend has to unroll the
                  // loop statically.
                  for (int b = 0; b < 8; b++) begin
                    if (b >= int'(size_q)) raw[b*8 +: 8] = 8'hFF;
                  end
                end
                if (nanbox_q) raw[63:32] = 32'hFFFF_FFFF;
                t_rdata_q[t] <= raw;
                done_q[t]    <= 1'b1;
                if (op_q == LSU_SC) sc_fail_q[t] <= sc_fail;
              end
            end
            // LR/SC reservation bookkeeping
            if (op_q == LSU_LR) begin
              resv_valid_q[leader] <= 1'b1;
              resv_addr_q[leader]  <= leader_addr;
            end else if (op_q == LSU_SC) begin
              // an SC consumes its own reservation, and a successful one is a
              // write, so every other reservation goes with it
              resv_valid_q <= sc_fail ? (resv_valid_q & ~(THREADS_PER_WARP'(1) << leader))
                                      : '0;
            end else if (is_write_q) begin
              resv_valid_q <= '0;   // any other store or AMO clears them all
            end
            state_q <= ST_REQ;
          end
        end

        ST_WB: begin
          if (!out_valid || out_ready) begin
            out_valid      <= 1'b1;
            out_wb.warp    <= warp_q;
            out_wb.slice   <= wb_slice_q;
            out_wb.rd      <= rd_q;
            out_wb.rd_type <= rdt_q;
            out_wb.tag     <= tag_q;
            out_wb.last    <= (wb_slice_q == SLICE_W'(SLICES-1));
            out_wb.lmask   <= '0;
            out_wb.data    <= '0;
            for (int l = 0; l < NUM_LANES; l++) begin
              logic [4:0] t;
              t = 5'(int'(wb_slice_q) * NUM_LANES + l);
              out_wb.lmask[l] <= valid_q[t];
              if (op_q == LSU_SC) out_wb.data[l*XLEN +: XLEN] <= sc_fail_q[t] ? XLEN'(1) : '0;
              else               out_wb.data[l*XLEN +: XLEN] <= t_rdata_q[t];
            end
            if (wb_slice_q == SLICE_W'(SLICES-1)) state_q <= ST_IDLE;
            else wb_slice_q <= wb_slice_q + 1'b1;
          end
        end

        default: state_q <= ST_IDLE;
      endcase
    end
  end

endmodule
