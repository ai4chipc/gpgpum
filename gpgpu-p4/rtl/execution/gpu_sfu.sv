// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- warp-level special function unit: vote, shuffle and wgather.
//
// All three need the whole warp's operand values, so the unit collects every
// slice of the instruction first, evaluates the result for all 32 lanes, and
// then emits one writeback beat per slice. Only one instruction is in flight at
// a time, which is why a single warp-wide buffer is enough.
//
// wgather (spec/isa.md 4.6): with source lane S = funct2, lane t receives
//   (t - S) mod 4 == 0 : keeps its own rd (the lane is not written)
//   (t - S) mod 4 == 1 : v1[S]   (src1)
//   (t - S) mod 4 == 2 : v2[S]   (src2)
//   (t - S) mod 4 == 3 : v3[S]   (src3)
module gpu_sfu
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  pkt_t in_pkt,
  input  logic in_valid,
  output logic in_ready,

  output wb_t  out_wb,
  output logic out_valid,
  input  logic out_ready
);

  localparam logic [1:0] ST_IDLE    = 2'd0;
  localparam logic [1:0] ST_COLLECT = 2'd1;
  localparam logic [1:0] ST_EMIT    = 2'd2;

  logic [1:0]   state_q;
  logic [5:0]   op_q;
  logic [WARP_W-1:0] warp_q;
  logic [THREADS_PER_WARP-1:0] tmask_q;
  logic [4:0]   rd_q;
  logic [RT_W-1:0] rdt_q;
  logic [7:0]   tag_q;
  logic [SLICE_W-1:0] emit_slice_q;
  logic [XLEN-1:0] bc_q;
  logic [XLEN-1:0] imm_q;

  logic [XLEN-1:0] val_q [0:THREADS_PER_WARP-1];
  logic [XLEN-1:0] res_q [0:THREADS_PER_WARP-1];
  logic [XLEN-1:0] v2_q  [0:3];
  logic [XLEN-1:0] v3_q  [0:3];

  // effective operand view: lanes of the slice being collected come from the
  // incoming packet, everything else from the buffer
  function automatic logic [XLEN-1:0] lane_val(input int t);
    if (in_valid && ((t / NUM_LANES) == int'(in_pkt.slice)))
      return in_pkt.src1[(t % NUM_LANES)*XLEN +: XLEN];
    else
      return val_q[t];
  endfunction

  // uniform bc operand: the lowest active lane of the whole warp. It has to be
  // accumulated over the slices of one instruction, because a warp whose mask has
  // no thread in the first slice must still see a real operand instead of the
  // stale value left by the previous instruction.
  logic [XLEN-1:0] bc_slice;
  logic            bc_slice_v;
  logic            bc_have_q;
  logic [XLEN-1:0] bc_eff;
  always_comb begin
    bc_slice   = '0;
    bc_slice_v = 1'b0;
    for (int l = 0; l < NUM_LANES; l++) begin
      if (in_pkt.lmask[l]) begin
        bc_slice   = in_pkt.src2[l*XLEN +: XLEN];
        bc_slice_v = 1'b1;
        break;
      end
    end
    bc_eff = bc_q;
    if (in_pkt.first ? bc_slice_v : (!bc_have_q && bc_slice_v)) bc_eff = bc_slice;
  end

  // Warp-wide vote reduction.  None of the four results depends on the lane
  // being evaluated, so they are computed once here.  Evaluating them inside
  // eval_lane, which is instantiated once per lane, made the unit roughly 32
  // times larger than it needs to be: the minimal configuration synthesised
  // 178940 cells for this module, 75% of the whole GPU.
  logic                        vote_any;
  logic                        vote_all;
  logic                        vote_uni;
  logic [THREADS_PER_WARP-1:0] vote_ballot;
  logic                        vote_first_p;
  logic                        vote_p;
  logic                        vote_p_prev;

  always_comb begin
    vote_any     = 1'b0;
    vote_all     = 1'b1;
    vote_uni     = 1'b1;
    vote_ballot  = '0;
    vote_first_p = 1'b0;
    vote_p       = 1'b0;
    vote_p_prev  = 1'b0;
    for (int i = 0; i < THREADS_PER_WARP; i++) begin
      vote_p      = (lane_val(i) != '0);
      // lane_val is pure, so reading lane i-1 unconditionally is harmless;
      // i == 0 is guarded because vote_first_p is still 0 there.
      vote_p_prev = (i > 0) ? (lane_val(i - 1) != '0) : 1'b0;
      if (tmask_q[i]) begin
        vote_ballot[i] = vote_p;
        if (vote_p) vote_any = 1'b1;
        else       vote_all = 1'b0;
        if (!vote_first_p) vote_first_p = 1'b1;
        else if (vote_p != vote_p_prev) vote_uni = 1'b0;
      end
    end
  end
  // per-lane evaluation
  function automatic logic [XLEN-1:0] eval_lane(
    input int t,
    input logic [XLEN-1:0] bc,
    input logic [XLEN-1:0] imm
  );
    logic [XLEN-1:0] r, own;
    logic [4:0]      b5, c5, m5, base5, src5;
    logic            ok;
    own   = lane_val(t);
    r     = own;
    b5    = bc[4:0];
    c5    = bc[10:6];
    m5    = bc[16:12];
    base5 = 5'(t) & m5;
    src5  = '0;
    ok    = 1'b0;
    case (op_q)
      SFU_VOTE_ALL, SFU_VOTE_ANY, SFU_VOTE_UNI, SFU_VOTE_BALLOT: begin
        case (op_q)
          SFU_VOTE_ALL:    r = vote_all ? XLEN'(1) : '0;
          SFU_VOTE_ANY:    r = vote_any ? XLEN'(1) : '0;
          SFU_VOTE_UNI:    r = vote_uni ? XLEN'(1) : '0;
          default:         r = {{(XLEN-THREADS_PER_WARP){1'b0}}, vote_ballot};
        endcase
      end
      SFU_SHFL_UP: begin
        src5 = 5'(t) - b5;
        ok   = (int'(5'(t)) - int'(b5) >= int'(base5));
      end
      SFU_SHFL_DOWN: begin
        src5 = 5'(t) + b5;
        ok   = (int'(5'(t)) + int'(b5) <= int'(base5) + int'(c5));
      end
      SFU_SHFL_BFLY: begin
        src5 = 5'(t) ^ b5;
        ok   = 1'b1;
      end
      SFU_SHFL_IDX: begin
        src5 = base5 + b5;
        ok   = (int'(b5) <= int'(c5));
      end
      SFU_WGATHER: begin
        logic [1:0] s;
        logic [5:0] diff;
        logic [1:0] o;
        s    = imm[1:0];
        diff = 6'(t) - {4'b0, s};
        o    = diff[1:0];
        case (o)
          2'd1:    r = val_q[int'(s)];
          2'd2:    r = v2_q[int'(s)];
          2'd3:    r = v3_q[int'(s)];
          default: r = own;   // source lanes keep rd; the write is masked off
        endcase
        ok = 1'b0;
      end
      default: ;
    endcase
    if (ok && (int'(src5) < THREADS_PER_WARP) && (int'(src5) >= int'(base5)) &&
        (int'(src5) <= int'(base5) + int'(c5)) && tmask_q[src5])
      r = lane_val(int'(src5));
    return r;
  endfunction

  // lanes that must not be written (wgather source lanes)
  function automatic logic lane_write_en(input int t);
    if (op_q != SFU_WGATHER) return tmask_q[t];
    return tmask_q[t] && ((6'(t) - {4'b0, imm_q[1:0]}) % 6'd4 != 6'd0);
  endfunction

  assign in_ready = (state_q == ST_IDLE) || (state_q == ST_COLLECT);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      state_q      <= ST_IDLE;
      op_q         <= '0;
      warp_q       <= '0;
      tmask_q      <= '0;
      rd_q         <= '0;
      rdt_q        <= '0;
      tag_q        <= '0;
      emit_slice_q <= '0;
      bc_q         <= '0;
      bc_have_q    <= 1'b0;
      imm_q        <= '0;
      for (int i = 0; i < THREADS_PER_WARP; i++) begin
        val_q[i] <= '0;
        res_q[i] <= '0;
      end
      for (int i = 0; i < 4; i++) begin
        v2_q[i] <= '0;
        v3_q[i] <= '0;
      end
    end else begin
      case (state_q)
        ST_IDLE, ST_COLLECT: begin
          if (in_valid && in_ready) begin
            for (int l = 0; l < NUM_LANES; l++) begin
              val_q[int'(in_pkt.slice)*NUM_LANES + l] <= in_pkt.src1[l*XLEN +: XLEN];
            end
            if (in_pkt.first) begin
              op_q    <= in_pkt.op;
              warp_q  <= in_pkt.warp;
              rd_q    <= in_pkt.rd;
              rdt_q   <= in_pkt.rd_type;
              tag_q   <= in_pkt.tag;
              tmask_q <= in_pkt.tmask;
              bc_q    <= bc_eff;
              bc_have_q <= bc_slice_v;
              imm_q   <= in_pkt.imm;
              for (int i = 0; i < 4; i++) begin
                if (i < NUM_LANES) begin
                  v2_q[i] <= in_pkt.src2[i*XLEN +: XLEN];
                  v3_q[i] <= in_pkt.src3[i*XLEN +: XLEN];
                end
              end
            end else if (!bc_have_q && bc_slice_v) begin
              bc_q      <= bc_eff;
              bc_have_q <= 1'b1;
            end
            if (in_pkt.last) begin
              state_q      <= ST_EMIT;
              emit_slice_q <= '0;
              for (int t = 0; t < THREADS_PER_WARP; t++) res_q[t] <= eval_lane(t, bc_eff, in_pkt.imm);
            end else begin
              state_q <= ST_COLLECT;
            end
          end
        end
        ST_EMIT: begin
          if (out_valid && out_ready) begin
            if (emit_slice_q == SLICE_W'(SLICES-1)) state_q <= ST_IDLE;
            else emit_slice_q <= emit_slice_q + 1'b1;
          end
        end
        default: state_q <= ST_IDLE;
      endcase
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      out_valid <= 1'b0;
      out_wb    <= '0;
    end else begin
      if (out_valid && out_ready) out_valid <= 1'b0;
      if ((state_q == ST_EMIT) && (!out_valid || out_ready)) begin
        out_valid      <= 1'b1;
        out_wb.warp    <= warp_q;
        out_wb.slice   <= emit_slice_q;
        out_wb.rd      <= rd_q;
        out_wb.rd_type <= rdt_q;
        out_wb.tag     <= tag_q;
        out_wb.last    <= (emit_slice_q == SLICE_W'(SLICES-1));
        out_wb.lmask   <= '0;
        out_wb.data    <= '0;
        for (int l = 0; l < NUM_LANES; l++) begin
          out_wb.lmask[l]             <= lane_write_en(int'(emit_slice_q)*NUM_LANES + l);
          out_wb.data[l*XLEN +: XLEN] <= res_q[int'(emit_slice_q)*NUM_LANES + l];
        end
      end
    end
  end

endmodule
