// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- per-warp thread state: active mask, per-thread predicates,
// divergence (IPDOM) stack and CTA identity.
//
// Semantics follow spec/isa.md sections 4.2-4.5:
//   tmc    : the active-thread mask is written directly from rs1.
//   pred   : per-thread predicate bits are updated under a restore mask.
//   split  : pushes {M, A, pc+4, phase} where M is the mask at the split and
//            A the path selected by the split's own rs1 operand; the warp
//            continues on path A. The new stack depth is returned as the token
//            for the matching join. The predicate state that pred/pred_n
//            install is a separate register and is *not* consulted here.
//            When A is empty the path must not consume issue slots or produce
//            side effects (spec/isa.md 4.3). No thread of an empty path can
//            ever reach its own vx_join, so the split applies that join itself:
//            the entry is pushed with phase=1 ("path A finished") and the warp
//            continues on path B = M & ~A with an unchanged mask at the
//            fall-through PC. The token is still returned to every thread of M
//            so the surviving path B can pair its vx_join with this entry.
//   join   : with the token on top of the stack:
//              phase 0 -> the parked path B = M & ~A resumes at the saved PC
//                         (or, when B is empty, the warp reconverges to M),
//              phase 1 -> the warp reconverges to M and continues after join.
//            A token that is not on top of the stack is a fatal usage error.
// The PC itself is owned by the fetch unit; this block only stores the PC of
// a parked path.
module gpu_thread_state
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic                          clk,
  input  logic                          rst_n,

  output logic [NUM_WARPS-1:0]          warp_active,
  output logic [NUM_WARPS-1:0]          warp_waiting,
  output logic [NUM_WARPS*WCTA_BITS-1:0] warp_cta,

  // read port 0 (issue)
  input  logic [WARP_W-1:0]             rsel,
  output logic [THREADS_PER_WARP-1:0]   rmask,
  output logic [THREADS_PER_WARP-1:0]   rpred,
  output logic [DIV_W-1:0]              rsp,

  // read port 1 (control apply path)
  input  logic [WARP_W-1:0]             rsel1,
  output logic [THREADS_PER_WARP-1:0]   rmask1,
  output logic [WCTA_BITS-1:0]          rcta1,

  // read port 2 (CSR unit): the CSR unit serves an arbitrary warp, so it must
  // not share the control-queue read port
  input  logic [WARP_W-1:0]             rsel2,
  output logic [THREADS_PER_WARP-1:0]   rmask2,
  output logic [WCTA_BITS-1:0]          rcta2,

  // update port (control queue)
  input  logic                          upd_valid,
  input  logic [WARP_W-1:0]             upd_warp,
  input  logic [3:0]                    upd_op,
  input  logic [THREADS_PER_WARP-1:0]   upd_mask,
  input  logic [THREADS_PER_WARP-1:0]   upd_pred,
  input  logic [WCTA_BITS-1:0]          upd_cta,
  input  logic [DIV_W-1:0]              upd_sp,
  input  logic [XLEN-1:0]               upd_pc,
  output logic [XLEN-1:0]               upd_result,
  output logic                          upd_switch,
  output logic                          upd_error
);

  localparam logic [3:0] UOP_NOP      = 4'd0;
  localparam logic [3:0] UOP_ACTIVATE = 4'd1;
  localparam logic [3:0] UOP_RETIRE   = 4'd2;
  localparam logic [3:0] UOP_SET_MASK = 4'd3;
  localparam logic [3:0] UOP_PRED     = 4'd4;
  localparam logic [3:0] UOP_SPLIT    = 4'd5;
  localparam logic [3:0] UOP_JOIN     = 4'd6;
  localparam logic [3:0] UOP_WAIT     = 4'd7;
  localparam logic [3:0] UOP_RESUME   = 4'd8;

  logic [THREADS_PER_WARP-1:0] mask_q [0:NUM_WARPS-1];
  logic [THREADS_PER_WARP-1:0] pred_q [0:NUM_WARPS-1];
  logic [DIV_W-1:0]            sp_q   [0:NUM_WARPS-1];
  logic [WCTA_BITS-1:0]        cta_q  [0:NUM_WARPS-1];
  logic [NUM_WARPS-1:0]        active_q;
  logic [NUM_WARPS-1:0]        waiting_q;

  // divergence stack entries
  logic [THREADS_PER_WARP-1:0] d_m_q  [0:NUM_WARPS*DIV_DEPTH-1];
  logic [THREADS_PER_WARP-1:0] d_a_q  [0:NUM_WARPS*DIV_DEPTH-1];
  logic [XLEN-1:0]             d_pc_q [0:NUM_WARPS*DIV_DEPTH-1];
  logic                        d_ph_q [0:NUM_WARPS*DIV_DEPTH-1];

  function automatic int dindex(input logic [WARP_W-1:0] w, input logic [DIV_W-1:0] s);
    return (int'(w) * DIV_DEPTH) + int'(s);
  endfunction

  assign warp_active  = active_q;
  assign warp_waiting = waiting_q;
  assign rmask  = mask_q[rsel];
  assign rpred  = pred_q[rsel];
  assign rsp    = sp_q[rsel];
  assign rmask1 = mask_q[rsel1];
  assign rcta1  = cta_q[rsel1];
  assign rmask2 = mask_q[rsel2];
  assign rcta2  = cta_q[rsel2];

  genvar gw;
  generate
    for (gw = 0; gw < NUM_WARPS; gw++) begin : g_cta
      assign warp_cta[gw*WCTA_BITS +: WCTA_BITS] = cta_q[gw];
    end
  endgenerate

  // combinational results of the update
  logic [DIV_W-1:0]            cur_sp;
  logic [THREADS_PER_WARP-1:0] cur_m, cur_a;
  logic [XLEN-1:0]             cur_pc;
  logic                        cur_ph;
  logic [THREADS_PER_WARP-1:0] path_b;

  always_comb begin
    cur_sp = sp_q[upd_warp];
    if (cur_sp != '0) begin
      cur_m  = d_m_q[dindex(upd_warp, cur_sp - 1'b1)];
      cur_a  = d_a_q[dindex(upd_warp, cur_sp - 1'b1)];
      cur_pc = d_pc_q[dindex(upd_warp, cur_sp - 1'b1)];
      cur_ph = d_ph_q[dindex(upd_warp, cur_sp - 1'b1)];
    end else begin
      cur_m  = '0;
      cur_a  = '0;
      cur_pc = '0;
      cur_ph = 1'b0;
    end
    path_b = cur_m & ~cur_a;
  end

  always_comb begin
    upd_result = '0;
    upd_switch = 1'b0;
    upd_error  = 1'b0;
    if (upd_valid) begin
      case (upd_op)
        UOP_SPLIT: begin
          if (cur_sp == DIV_W'(DIV_DEPTH)) upd_error = 1'b1;
          upd_result = {{(XLEN-DIV_W){1'b0}}, cur_sp} + XLEN'(1);
        end
        UOP_JOIN: begin
          if ((cur_sp == '0) || (upd_sp == '0) || (upd_sp != cur_sp)) begin
            upd_error = 1'b1;
          end else if (!cur_ph && (path_b != '0)) begin
            upd_switch = 1'b1;
            upd_result = cur_pc;
          end
        end
        default: ;
      endcase
    end
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      active_q  <= '0;
      waiting_q <= '0;
      for (int w = 0; w < NUM_WARPS; w++) begin
        mask_q[w] <= '0;
        pred_q[w] <= '0;
        sp_q[w]   <= '0;
        cta_q[w]  <= '0;
      end
      for (int i = 0; i < NUM_WARPS*DIV_DEPTH; i++) begin
        d_m_q[i]  <= '0;
        d_a_q[i]  <= '0;
        d_pc_q[i] <= '0;
        d_ph_q[i] <= 1'b0;
      end
    end else if (upd_valid) begin
      case (upd_op)
        UOP_ACTIVATE: begin
          active_q[upd_warp]  <= 1'b1;
          waiting_q[upd_warp] <= 1'b0;
          mask_q[upd_warp]    <= upd_mask;
          pred_q[upd_warp]    <= '1;   // predicate state starts all-true
          sp_q[upd_warp]      <= '0;
          cta_q[upd_warp]     <= upd_cta;
        end
        UOP_RETIRE: begin
          active_q[upd_warp]  <= 1'b0;
          waiting_q[upd_warp] <= 1'b0;
          mask_q[upd_warp]    <= '0;
          pred_q[upd_warp]    <= '0;
          sp_q[upd_warp]      <= '0;
        end
        UOP_SET_MASK: mask_q[upd_warp] <= upd_mask;
        UOP_PRED:     pred_q[upd_warp] <= (pred_q[upd_warp] & ~upd_mask) | (upd_pred & upd_mask);
        UOP_SPLIT: begin
          // path A is selected by the split's own rs1 operand, which the warp
          // control unit has already combined with the active-thread mask and
          // with the negate flag (spec/isa.md 4.3). The predicate state written
          // by vx_pred/vx_pred_n must not narrow it: the pinned compiler emits
          // vx_pred and vx_split independently, never as a pair.
          if (cur_sp != DIV_W'(DIV_DEPTH)) begin
            d_m_q[dindex(upd_warp, cur_sp)]  <= mask_q[upd_warp];
            d_a_q[dindex(upd_warp, cur_sp)]  <= upd_mask;
            d_pc_q[dindex(upd_warp, cur_sp)] <= upd_pc;
            sp_q[upd_warp]   <= cur_sp + 1'b1;
            if (upd_mask == '0) begin
              // Path A is empty. It must not consume issue slots or produce side
              // effects, and nothing can reach its vx_join, so the split applies
              // that join immediately: phase=1 means "path A finished" and the
              // warp carries on with path B = M & ~A. For A == 0 that is M itself,
              // so no thread changes state and the PC is already the
              // fall-through PC (the same PC the join would have resumed at).
              d_ph_q[dindex(upd_warp, cur_sp)] <= 1'b1;
              mask_q[upd_warp] <= mask_q[upd_warp] & ~upd_mask;
            end else begin
              d_ph_q[dindex(upd_warp, cur_sp)] <= 1'b0;
              mask_q[upd_warp] <= upd_mask;
            end
            pred_q[upd_warp] <= '1;
          end
        end
        UOP_JOIN: begin
          if ((cur_sp != '0) && (upd_sp == cur_sp)) begin
            if (!cur_ph && (path_b != '0)) begin
              d_ph_q[dindex(upd_warp, cur_sp - 1'b1)] <= 1'b1;
              mask_q[upd_warp] <= path_b;
            end else begin
              mask_q[upd_warp] <= cur_m;
              sp_q[upd_warp]   <= cur_sp - 1'b1;
            end
          end
        end
        UOP_WAIT:   waiting_q[upd_warp] <= 1'b1;
        UOP_RESUME: waiting_q[upd_warp] <= 1'b0;
        default: ;
      endcase
    end
  end

endmodule
