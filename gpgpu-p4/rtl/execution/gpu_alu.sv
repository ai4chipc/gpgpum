// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- integer ALU with branch resolution.
//
// One packet (NUM_LANES threads of one instruction) per cycle. The unit keeps
// the small amount of cross-slice state a branch needs (which threads took it)
// because an instruction's slices arrive back to back and in order.
module gpu_alu
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic        clk,
  input  logic        rst_n,

  input  pkt_t        in_pkt,
  input  logic        in_valid,
  output logic        in_ready,

  output wb_t         out_wb,
  output logic        out_valid,
  input  logic        out_ready,

  output ctrl_t       out_ctrl,
  output logic        out_ctrl_valid,
  input  logic        out_ctrl_ready,

  output logic        divergent_branch
);

  // -------------------------------------------------------------------------
  // per-lane datapath
  // -------------------------------------------------------------------------
  logic [NUM_LANES*XLEN-1:0] res;
  logic [NUM_LANES-1:0]      taken;
  logic [XLEN-1:0]           jalr_target;
  logic                      jalr_have;

  always_comb begin
    res         = '0;
    taken       = '0;
    jalr_target = '0;
    jalr_have   = 1'b0;
    for (int l = 0; l < NUM_LANES; l++) begin
      logic [XLEN-1:0] a, b, r;
      logic [5:0]      shamt;
      a     = in_pkt.src1[l*XLEN +: XLEN];
      b     = in_pkt.src2[l*XLEN +: XLEN];
      r     = '0;
      shamt = in_pkt.op32 ? {1'b0, b[4:0]} : b[5:0];
      case (in_pkt.op)
        ALU_ADD:   r = a + b;
        ALU_SUB:   r = a - b;
        ALU_SLL:   r = a << shamt;
        // The 32-bit shifts work on a[31:0]: SRLW zero-extends it and SRAW
        // sign-extends it before shifting. Shifting the whole 64-bit operand
        // would let its upper half leak into the sign-extended result.
        ALU_SRL:   r = in_pkt.op32 ? ({32'b0, a[31:0]} >> shamt) : (a >> shamt);
        ALU_SRA:   r = in_pkt.op32 ? $unsigned($signed({{32{a[31]}}, a[31:0]}) >>> shamt)
                                   : $unsigned($signed(a) >>> shamt);
        ALU_AND:   r = a & b;
        ALU_OR:    r = a | b;
        ALU_XOR:   r = a ^ b;
        ALU_SLT:   r = ($signed(a) < $signed(b)) ? 1 : 0;
        ALU_SLTU:  r = (a < b) ? 1 : 0;
        ALU_LUI:   r = in_pkt.imm;
        ALU_AUIPC: r = in_pkt.pc + in_pkt.imm;
        ALU_CZERO_EQZ: r = (b == '0) ? '0 : a;
        ALU_CZERO_NEZ: r = (b != '0) ? '0 : a;
        ALU_JAL:   r = in_pkt.pc + XLEN'(4);
        ALU_JALR:  r = in_pkt.pc + XLEN'(4);
        ALU_BEQ:   begin r = '0; taken[l] = (a == b); end
        ALU_BNE:   begin r = '0; taken[l] = (a != b); end
        ALU_BLT:   begin r = '0; taken[l] = ($signed(a) <  $signed(b)); end
        ALU_BGE:   begin r = '0; taken[l] = ($signed(a) >= $signed(b)); end
        ALU_BLTU:  begin r = '0; taken[l] = (a <  b); end
        ALU_BGEU:  begin r = '0; taken[l] = (a >= b); end
        default:   r = '0;
      endcase
      if (in_pkt.op32) r = sext32(r[31:0]);
      res[l*XLEN +: XLEN] = r;
      if (in_pkt.op == ALU_JALR) begin
        if (!jalr_have && in_pkt.lmask[l]) begin
          jalr_target = (a + in_pkt.imm) & ~XLEN'(1);
          jalr_have   = 1'b1;
        end
      end
    end
  end

  // -------------------------------------------------------------------------
  // cross-slice branch accumulation
  // -------------------------------------------------------------------------
  logic [THREADS_PER_WARP-1:0] taken_acc_q;
  logic                        any_taken_q;
  logic                        all_taken_q;
  logic [XLEN-1:0]             jalr_target_q;
  logic                        jalr_have_q;
  logic                        is_branch_op;
  logic                        is_jalr_op;

  assign is_branch_op = (in_pkt.op == ALU_BEQ) || (in_pkt.op == ALU_BNE) ||
                        (in_pkt.op == ALU_BLT) || (in_pkt.op == ALU_BGE) ||
                        (in_pkt.op == ALU_BLTU) || (in_pkt.op == ALU_BGEU);
  assign is_jalr_op   = (in_pkt.op == ALU_JALR);

  logic [THREADS_PER_WARP-1:0] slice_taken_full;
  always_comb begin
    slice_taken_full = '0;
    for (int l = 0; l < NUM_LANES; l++) begin
      slice_taken_full[int'(in_pkt.slice)*NUM_LANES + l] = taken[l];
    end
  end

  logic [THREADS_PER_WARP-1:0] taken_acc_n;
  logic                        any_n, all_n;
  logic [XLEN-1:0]             jalr_target_n;
  logic                        jalr_have_n;

  always_comb begin
    taken_acc_n   = in_pkt.first ? '0 : taken_acc_q;
    any_n         = in_pkt.first ? 1'b0 : any_taken_q;
    all_n         = in_pkt.first ? 1'b1 : all_taken_q;
    jalr_target_n = in_pkt.first ? '0 : jalr_target_q;
    jalr_have_n   = in_pkt.first ? 1'b0 : jalr_have_q;

    if (is_branch_op) begin
      taken_acc_n = taken_acc_n | slice_taken_full;
      if ((slice_taken_full & in_pkt.tmask & slice_mask(in_pkt.slice)) != '0) any_n = 1'b1;
      if ((~slice_taken_full & in_pkt.tmask & slice_mask(in_pkt.slice)) != '0) all_n = 1'b0;
    end
    if (is_jalr_op && jalr_have) begin
      jalr_target_n = jalr_target;
      jalr_have_n   = 1'b1;
    end
  end

  function automatic logic [THREADS_PER_WARP-1:0] slice_mask(input logic [SLICE_W-1:0] s);
    logic [THREADS_PER_WARP-1:0] m;
    m = '0;
    for (int l = 0; l < NUM_LANES; l++) m[int'(s)*NUM_LANES + l] = 1'b1;
    return m;
  endfunction

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      taken_acc_q   <= '0;
      any_taken_q   <= 1'b0;
      all_taken_q   <= 1'b0;
      jalr_target_q <= '0;
      jalr_have_q   <= 1'b0;
    end else if (in_valid && in_ready) begin
      taken_acc_q   <= taken_acc_n;
      any_taken_q   <= any_n;
      all_taken_q   <= all_n;
      jalr_target_q <= jalr_target_n;
      jalr_have_q   <= jalr_have_n;
    end
  end

  // -------------------------------------------------------------------------
  // output registers
  // -------------------------------------------------------------------------
  wb_t   wb_q;
  logic  wb_valid_q;
  ctrl_t ctrl_q;
  logic  ctrl_valid_q;

  assign in_ready  = (!wb_valid_q || out_ready) && (!ctrl_valid_q || out_ctrl_ready);
  assign out_valid = wb_valid_q;
  assign out_wb    = wb_q;
  assign out_ctrl_valid = ctrl_valid_q;
  assign out_ctrl  = ctrl_q;

  logic want_ctrl;
  assign want_ctrl = in_pkt.last && (is_branch_op || (in_pkt.op == ALU_JAL) || is_jalr_op);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wb_q          <= '0;
      wb_valid_q    <= 1'b0;
      ctrl_q        <= '0;
      ctrl_valid_q  <= 1'b0;
      divergent_branch <= 1'b0;
    end else begin
      if (wb_valid_q && out_ready) wb_valid_q <= 1'b0;
      if (ctrl_valid_q && out_ctrl_ready) ctrl_valid_q <= 1'b0;

      if (in_valid && in_ready) begin
        // writeback (branches have no destination)
        if (!is_branch_op) begin
          wb_q.warp    <= in_pkt.warp;
          wb_q.slice   <= in_pkt.slice;
          wb_q.lmask   <= in_pkt.lmask;
          wb_q.rd      <= in_pkt.rd;
          wb_q.rd_type <= in_pkt.rd_type;
          wb_q.data    <= res;
          wb_q.last    <= in_pkt.last;
          wb_q.tag     <= in_pkt.tag;
          wb_valid_q   <= 1'b1;
        end

        // control
        if (want_ctrl) begin
          // Start from a fully defined record.  Every field has to be assigned
          // in the synchronous branch as well as in reset: a bit that is only
          // written by the asynchronous reset loses its driver during Yosys
          // optimisation and is then reported by "check -assert".
          ctrl_q <= '0;
          ctrl_q.warp <= in_pkt.warp;
          ctrl_q.kind <= CTRL_BRANCH;
          ctrl_q.tag  <= in_pkt.tag;
          ctrl_q.val  <= '0;
          ctrl_q.val2 <= '0;
          ctrl_q.pred <= '0;
          // a branch writes no register and carries no CTA identity
          ctrl_q.cta         <= '0;
          ctrl_q.rd          <= '0;
          ctrl_q.rd_type     <= '0;
          ctrl_q.rd_used     <= 1'b0;
          ctrl_q.from_wspawn <= 1'b0;
          ctrl_q.src_warp    <= '0;
          if (in_pkt.op == ALU_JAL) begin
            ctrl_q.pc   <= in_pkt.pc + in_pkt.imm;
            ctrl_q.mask <= in_pkt.tmask;
          end else if (is_jalr_op) begin
            ctrl_q.pc   <= jalr_have_n ? jalr_target_n : in_pkt.pc + XLEN'(4);
            ctrl_q.mask <= in_pkt.tmask;
          end else begin
            ctrl_q.pc   <= any_n ? (in_pkt.pc + in_pkt.imm) : (in_pkt.pc + XLEN'(4));
            ctrl_q.mask <= any_n ? (in_pkt.tmask & taken_acc_n) : in_pkt.tmask;
            ctrl_q.val2 <= {{(XLEN-1){1'b0}}, (any_n && !all_n)};   // divergent branch flag
            divergent_branch <= any_n && !all_n;
          end
          ctrl_valid_q <= 1'b1;
        end
      end
    end
  end

endmodule
