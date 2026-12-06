// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- operand collector and instruction dispatcher.
//
// Takes one issued instruction, walks its SLICES, reads the operands of every
// slice from the banked register file in a single cycle (three read ports are
// enough: rs1, rs2, rs3) and pushes one execution packet per slice into the
// queue of the functional unit the instruction targets. All slices of an
// instruction are pushed back to back, which is what lets the units keep
// per-instruction state across slices.
module gpu_operand_collector
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  // issue interface
  input  logic              iss_valid,
  output logic              iss_ready,
  input  logic [WARP_W-1:0] iss_warp,
  input  dec_t              iss_dec,
  input  logic [XLEN-1:0]   iss_pc,
  input  logic [THREADS_PER_WARP-1:0] iss_tmask,
  input  logic [7:0]        iss_tag,

  // register file read ports
  output logic [3:0]                  rf_ren,
  output logic [4*WARP_W-1:0]         rf_warp,
  output logic [4*SLICE_W-1:0]        rf_slice,
  output logic [4*5-1:0]              rf_reg,
  output logic [3:0]                  rf_fp,
  input  logic [4*NUM_LANES*XLEN-1:0] rf_data,

  // The read ports this instruction wants to use, before the register file has
  // decided whether it can serve them: a bank is a single 1RW array, so a read
  // whose register index equals the write index of the same file has to wait
  // one cycle.  rf_rd_req is derived from the instruction register only, which
  // is what keeps the arbitration free of a combinational loop.
  output logic [3:0]                  rf_rd_req,
  input  logic                        rf_rd_ready,

  // packet outputs, one per functional unit
  output logic [NFU-1:0]           pkt_valid,
  input  logic [NFU-1:0]           pkt_ready,
  output logic [NFU*PKT_W-1:0]     pkt_data
);

  // -------------------------------------------------------------------------
  // current instruction
  // -------------------------------------------------------------------------
  logic                        cur_valid;
  dec_t                        cur_dec;
  logic [WARP_W-1:0]           cur_warp;
  logic [XLEN-1:0]             cur_pc;
  logic [THREADS_PER_WARP-1:0] cur_tmask;
  logic [7:0]                  cur_tag;
  logic [SLICE_W-1:0]          cur_slice;

  // stage A: the slice whose operands were requested in the previous cycle
  logic                        a_valid;
  logic [SLICE_W-1:0]          a_slice;
  logic [WARP_W-1:0]           a_warp;
  logic [7:0]                  a_tag;
  logic                        a_first, a_last;

  // stage B: the assembled packet, held until the functional unit takes it.
  // The register-file read data is only valid in the cycle after the read
  // request, so the operands have to be captured into a register here.
  // Driving the packet output straight from rf_data would let a functional unit
  // that stalls the handshake (the divider, a busy LSU) latch whatever the
  // read ports happen to output while it waits, which is zero.
  logic                        b_valid;
  logic [2:0]                  b_fu_idx;
  pkt_t                        b_pkt;

  logic a_ready;
  logic issue_now;
  assign issue_now = cur_valid && (!a_valid || a_ready) && rf_rd_ready;
  assign iss_ready = !cur_valid && !a_valid && !b_valid;

  // functional unit index from the decode
  function automatic logic [2:0] fu_index(input logic [FU_W-1:0] fu);
    case (fu)
      FU_ALU:  return 3'd0;
      FU_MUL:  return 3'd1;
      FU_DIV:  return 3'd2;
      FU_FPU:  return 3'd3;
      FU_LSU:  return 3'd4;
      FU_SFU:  return 3'd5;
      FU_WARP: return 3'd6;
      FU_CSR:  return 3'd7;
      default: return 3'd0;
    endcase
  endfunction

  logic [2:0] cur_fu_idx;
  assign cur_fu_idx = fu_index(cur_dec.fu);
  // stage A advances when stage B is free or is being drained in this cycle
  assign a_ready    = !b_valid || pkt_ready[b_fu_idx];

  // -------------------------------------------------------------------------
  // register file read requests (combinational, in the issuing cycle)
  // -------------------------------------------------------------------------
  always_comb begin
    rf_ren    = 4'b0000;
    rf_rd_req = 4'b0000;
    rf_warp   = {4{cur_warp}};
    rf_slice  = {4{cur_slice}};
    rf_reg    = '0;
    rf_fp     = 4'b0000;
    // The register indices and the file select have to be valid whenever the
    // arbitration looks at them, not only in the issuing cycle, so they are
    // driven from the instruction register directly.
    if (cur_valid) begin
      if (cur_dec.rs1_used) begin
        rf_rd_req[0]     = 1'b1;
        rf_reg[0*5 +: 5] = cur_dec.rs1;
        rf_fp[0]         = (cur_dec.rs1_type == RT_FP);
      end
      if (cur_dec.rs2_used) begin
        rf_rd_req[1]     = 1'b1;
        rf_reg[1*5 +: 5] = cur_dec.rs2;
        rf_fp[1]         = (cur_dec.rs2_type == RT_FP);
      end
      if (cur_dec.rs3_used) begin
        rf_rd_req[2]     = 1'b1;
        rf_reg[2*5 +: 5] = cur_dec.rs3;
        rf_fp[2]         = (cur_dec.rs3_type == RT_FP);
      end
    end
    if (issue_now) rf_ren = rf_rd_req;
  end

  // -------------------------------------------------------------------------
  // packet assembly (stage A, one cycle after the read request)
  // -------------------------------------------------------------------------
  pkt_t pkt_n;
  always_comb begin
    pkt_n        = '0;
    pkt_n.warp   = a_warp;
    pkt_n.slice  = a_slice;
    pkt_n.tmask  = cur_tmask;
    pkt_n.fu     = cur_dec.fu;
    pkt_n.op     = cur_dec.op;
    pkt_n.rd     = cur_dec.rd;
    pkt_n.rd_type= cur_dec.rd_type;
    pkt_n.rd_used= cur_dec.rd_used;
    pkt_n.imm    = cur_dec.imm;
    pkt_n.pc     = cur_pc;
    pkt_n.first  = a_first;
    pkt_n.last   = a_last;
    pkt_n.eop    = a_last;
    pkt_n.tag    = a_tag;
    pkt_n.op32   = cur_dec.is_op32;
    pkt_n.fp_d    = cur_dec.is_fp_fmt_d;
    for (int l = 0; l < NUM_LANES; l++) begin
      pkt_n.lmask[l] = cur_tmask[int'(a_slice)*NUM_LANES + l];
    end
    // operand 1
    if (cur_dec.rs1_used) begin
      for (int l = 0; l < NUM_LANES; l++)
        pkt_n.src1[l*XLEN +: XLEN] = rf_data[(0*NUM_LANES + l)*XLEN +: XLEN];
    end else if (cur_dec.uimm_used) begin
      for (int l = 0; l < NUM_LANES; l++)
        pkt_n.src1[l*XLEN +: XLEN] = {{(XLEN-5){1'b0}}, cur_dec.uimm};
    end
    // operand 2: register or immediate
    if (cur_dec.rs2_used) begin
      for (int l = 0; l < NUM_LANES; l++)
        pkt_n.src2[l*XLEN +: XLEN] = rf_data[(1*NUM_LANES + l)*XLEN +: XLEN];
    end else begin
      for (int l = 0; l < NUM_LANES; l++)
        pkt_n.src2[l*XLEN +: XLEN] = cur_dec.imm;
    end
    // operand 3
    if (cur_dec.rs3_used) begin
      for (int l = 0; l < NUM_LANES; l++)
        pkt_n.src3[l*XLEN +: XLEN] = rf_data[(2*NUM_LANES + l)*XLEN +: XLEN];
    end
  end

  always_comb begin
    pkt_valid = '0;
    pkt_data  = '0;
    if (b_valid) begin
      pkt_valid[b_fu_idx] = 1'b1;
      pkt_data[b_fu_idx*PKT_W +: PKT_W] = b_pkt;
    end
  end

  // -------------------------------------------------------------------------
  // sequencing
  // -------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      cur_valid <= 1'b0;
      cur_dec   <= '0;
      cur_warp  <= '0;
      cur_pc    <= '0;
      cur_tmask <= '0;
      cur_tag   <= '0;
      cur_slice <= '0;
      a_valid   <= 1'b0;
      a_slice   <= '0;
      a_warp    <= '0;
      a_tag     <= '0;
      a_first   <= 1'b0;
      a_last    <= 1'b0;
      b_valid   <= 1'b0;
      b_fu_idx  <= '0;
      b_pkt     <= '0;
    end else begin
      // stage B drains when the functional unit takes the packet
      if (b_valid && pkt_ready[b_fu_idx]) b_valid <= 1'b0;

      // stage A captures the operands and hands the packet to stage B
      if (a_valid && a_ready) begin
        a_valid  <= 1'b0;
        b_valid  <= 1'b1;
        b_fu_idx <= cur_fu_idx;
        b_pkt    <= pkt_n;
      end

      if (issue_now) begin
        a_valid   <= 1'b1;
        a_slice   <= cur_slice;
        a_warp    <= cur_warp;
        a_tag     <= cur_tag;
        a_first   <= (cur_slice == '0);
        a_last    <= (cur_slice == SLICE_W'(SLICES-1));
        cur_slice <= cur_slice + 1'b1;
        if (cur_slice == SLICE_W'(SLICES-1)) cur_valid <= 1'b0;
      end

      if (iss_valid && iss_ready) begin
        cur_valid <= 1'b1;
        cur_dec   <= iss_dec;
        cur_warp  <= iss_warp;
        cur_pc    <= iss_pc;
        cur_tmask <= iss_tmask;
        cur_tag   <= iss_tag;
        cur_slice <= '0;
      end
    end
  end

endmodule
