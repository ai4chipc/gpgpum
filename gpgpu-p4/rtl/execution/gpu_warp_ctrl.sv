// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- warp control unit.
//
// Executes the custom-0 warp-control instructions (tmc, pred, split, join,
// wspawn, barrier, async barrier, wsync). All operands are warp-uniform by
// construction, so the unit picks the value of the lowest active lane of the
// first slice and emits one control record when the last slice arrives.
//
// Operand meaning per spec/isa.md and the pinned LLVM backend:
//   tmc      rs1 = thread mask (written directly)
//   pred     rs1 = per-thread condition, rs2 = restore mask, rd[0] = negate
//   split    rs1 = per-thread condition, rs2[0] = negate, rd = token
//   join     rs1 = token
//   wspawn   rs1 = warp count, rs2 = start address
//   barrier  rs1 = {id[31:8], cta_id[7:0]}, rs2 = warp count
//   bar_async rd != x0 -> arrive (rs1 = id, rs2 = count), else wait (rs2 = phase)
module gpu_warp_ctrl
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  pkt_t  in_pkt,
  input  logic  in_valid,
  output logic  in_ready,

  output ctrl_t out_ctrl,
  output logic  out_ctrl_valid,
  input  logic  out_ctrl_ready
);

  logic [XLEN-1:0]             a_q, b_q;
  logic                        have_a_q, have_b_q;
  logic [XLEN-1:0]             a_eff, b_eff;
  logic                        have_a_eff, have_b_eff;
  logic [THREADS_PER_WARP-1:0] pred_acc_q;
  logic [THREADS_PER_WARP-1:0] pred_acc_eff;
  logic [THREADS_PER_WARP-1:0] pred_bits;
  logic                        neg_eff;

  assign in_ready = !out_ctrl_valid || out_ctrl_ready;

  // per-lane predicate bits of the slice being collected
  always_comb begin
    pred_bits = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] v;
      v = in_pkt.src1[l*XLEN +: XLEN];
      pred_bits[int'(in_pkt.slice)*NUM_LANES + l] = (v != '0);
    end
  end

  // effective uniform operands: the lowest active lane of the first slice wins,
  // later slices reuse the captured value
  always_comb begin
    a_eff      = a_q;
    b_eff      = b_q;
    have_a_eff = in_pkt.first ? 1'b0 : have_a_q;
    have_b_eff = in_pkt.first ? 1'b0 : have_b_q;
    for (int l = 0; l < NUM_LANES; l++) begin
      if (in_pkt.lmask[l]) begin
        if (!have_a_eff) begin
          a_eff      = in_pkt.src1[l*XLEN +: XLEN];
          have_a_eff = 1'b1;
        end
        if (!have_b_eff) begin
          b_eff      = in_pkt.src2[l*XLEN +: XLEN];
          have_b_eff = 1'b1;
        end
        break;
      end
    end
  end

  assign pred_acc_eff = in_pkt.first ? pred_bits : (pred_acc_q | pred_bits);
  assign neg_eff      = in_pkt.imm[0];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      a_q        <= '0;
      b_q        <= '0;
      have_a_q   <= 1'b0;
      have_b_q   <= 1'b0;
      pred_acc_q <= '0;
      out_ctrl_valid <= 1'b0;
      out_ctrl  <= '0;
    end else begin
      if (out_ctrl_valid && out_ctrl_ready) out_ctrl_valid <= 1'b0;

      if (in_valid && in_ready) begin
        a_q        <= a_eff;
        b_q        <= b_eff;
        have_a_q   <= have_a_eff;
        have_b_q   <= have_b_eff;
        pred_acc_q <= pred_acc_eff;

        if (in_pkt.last) begin
          out_ctrl_valid <= 1'b1;
          out_ctrl.warp    <= in_pkt.warp;
          out_ctrl.tag     <= in_pkt.tag;
          out_ctrl.pc      <= in_pkt.pc + XLEN'(4);
          out_ctrl.val     <= a_eff;
          out_ctrl.val2    <= b_eff;
          out_ctrl.pred    <= '0;
          out_ctrl.mask    <= in_pkt.tmask;
          out_ctrl.cta     <= '0;
          out_ctrl.rd      <= in_pkt.rd;
          out_ctrl.rd_type <= in_pkt.rd_type;
          out_ctrl.rd_used <= 1'b0;
          // Every field has to be assigned here as well as in reset, otherwise
          // Yosys drops the driver of the bit during optimisation.
          out_ctrl.from_wspawn <= 1'b0;
          out_ctrl.src_warp    <= '0;
          case (in_pkt.op)
            WOP_TMC: begin
              out_ctrl.kind <= CTRL_TMC;
              out_ctrl.mask <= a_eff[THREADS_PER_WARP-1:0];
            end
            WOP_PRED: begin
              out_ctrl.kind <= CTRL_PRED;
              out_ctrl.pred <= neg_eff ? ~pred_acc_eff : pred_acc_eff;
              out_ctrl.mask <= b_eff[THREADS_PER_WARP-1:0];
            end
            WOP_SPLIT: begin
              out_ctrl.kind    <= CTRL_SPLIT;
              out_ctrl.mask    <= neg_eff ? (in_pkt.tmask & ~pred_acc_eff)
                                          : (in_pkt.tmask &  pred_acc_eff);
              out_ctrl.rd_used <= 1'b1;
            end
            WOP_JOIN:      out_ctrl.kind <= CTRL_JOIN;
            WOP_WSPAWN:    out_ctrl.kind <= CTRL_WSPAWN;
            WOP_BARRIER:   out_ctrl.kind <= CTRL_BARRIER;
            WOP_WSYNC:     out_ctrl.kind <= CTRL_WSYNC;
            WOP_BAR_ASYNC: out_ctrl.kind <= in_pkt.rd_used ? CTRL_BAR_ARRIVE : CTRL_BAR_WAIT;
            default:       out_ctrl.kind <= CTRL_NONE;
          endcase
        end
      end
    end
  end

endmodule
