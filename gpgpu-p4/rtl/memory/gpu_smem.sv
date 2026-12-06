// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- banked shared (local) memory.
//
// The array is organised as SMEM_BANKS banks that are word-interleaved exactly
// as spec/memory_model.md 2.3 requires: beat word w lives in bank
// (w mod SMEM_BANKS) at position (w / SMEM_BANKS) of that bank's row. One beat
// is therefore one access to every bank in a single cycle, so a warp access
// that covers all banks with distinct words is conflict free, and byte enables
// give sub-word writes without a read-modify-write race.
//
// Responses: every accepted request produces exactly one response. A write
// answers as well, so the LSU never waits for a response that cannot come.
//
// Atomics: spec/memory_model.md 2.3 requires the A-extension atomics on
// shared-memory addresses to be performed at the banks themselves. An AMO
// therefore takes one read cycle followed by one write cycle while req_ready
// is low, so no other request can interleave between the read and the write.
module gpu_smem
  import gpu_pkg::*;
  import gpu_config_pkg::*;
(
  input  logic clk,
  input  logic rst_n,

  input  logic                      req_valid,
  output logic                      req_ready,
  input  logic [MEM_ADDR_WIDTH-1:0] req_addr,     // beat address inside the window
  input  logic                      req_write,
  input  logic [MEM_BEAT_BYTES-1:0] req_be,
  input  logic [MEM_DATA_WIDTH-1:0] req_wdata,

  // atomic read-modify-write; req_amo implies req_write
  input  logic                      req_amo,
  input  logic [4:0]                req_amo_op,
  input  logic [3:0]                req_size,     // access size in bytes (4 or 8)
  input  logic [XLEN-1:0]           req_data2,    // amocas expected value
  input  logic [$clog2(MEM_BEAT_BYTES)-1:0] req_off, // offset of the access in the beat

  output logic [MEM_DATA_WIDTH-1:0] rsp_rdata,
  output logic                      rsp_valid
);

  localparam int WORDS_PER_BEAT = MEM_DATA_WIDTH / 32;
  localparam int BANK_W         = (SMEM_BANKS > 1) ? $clog2(SMEM_BANKS) : 1;
  localparam int W_PER_BANK     = WORDS_PER_BEAT / SMEM_BANKS;
  localparam int BANK_DATA_W    = 32 * W_PER_BANK;
  localparam int BANK_BE_W      = BANK_DATA_W / 8;
  localparam int BEAT_OFF_W     = $clog2(MEM_BEAT_BYTES);

  // row = word index / SMEM_BANKS; the request address is beat aligned, so the
  // low BEAT_OFF_W bits are zero and the row is a plain bit slice
  logic [SMEM_DEPTH_W-1:0] row_addr;
  assign row_addr = req_addr[SMEM_DEPTH_W+BANK_W+1:BANK_W+2];

  // --------------------------------------------------------------------------
  // atomic operation
  // --------------------------------------------------------------------------
  function automatic logic [63:0] amo_apply(
    input logic [4:0]  op,
    input logic [63:0] oldv,
    input logic [63:0] newv,
    input logic [63:0] expv,
    input logic        is64);
    logic [63:0] res;
    logic [31:0] o32, n32, r32;
    if (is64) begin
      case (op)
        AMO_ADD:  res = oldv + newv;
        AMO_SWAP: res = newv;
        AMO_XOR:  res = oldv ^ newv;
        AMO_AND:  res = oldv & newv;
        AMO_OR:   res = oldv | newv;
        AMO_MIN:  res = ($signed(oldv) < $signed(newv)) ? oldv : newv;
        AMO_MAX:  res = ($signed(oldv) > $signed(newv)) ? oldv : newv;
        AMO_MINU: res = (oldv < newv) ? oldv : newv;
        AMO_MAXU: res = (oldv > newv) ? oldv : newv;
        AMO_CAS:  res = (oldv == expv) ? newv : oldv;
        default:  res = oldv;
      endcase
    end else begin
      o32 = oldv[31:0];
      n32 = newv[31:0];
      case (op)
        AMO_ADD:  r32 = o32 + n32;
        AMO_SWAP: r32 = n32;
        AMO_XOR:  r32 = o32 ^ n32;
        AMO_AND:  r32 = o32 & n32;
        AMO_OR:   r32 = o32 | n32;
        AMO_MIN:  r32 = ($signed(o32) < $signed(n32)) ? o32 : n32;
        AMO_MAX:  r32 = ($signed(o32) > $signed(n32)) ? o32 : n32;
        AMO_MINU: r32 = (o32 < n32) ? o32 : n32;
        AMO_MAXU: r32 = (o32 > n32) ? o32 : n32;
        AMO_CAS:  r32 = (o32 == expv[31:0]) ? n32 : o32;
        default:  r32 = o32;
      endcase
      res = {32'b0, r32};
    end
    return res;
  endfunction

  // --------------------------------------------------------------------------
  // AMO sequencing state
  // --------------------------------------------------------------------------
  logic                      amo_phase_q;    // second cycle of an AMO
  logic [MEM_BEAT_BYTES-1:0] amo_be_q;
  logic [MEM_DATA_WIDTH-1:0] amo_wdata_q;
  logic [4:0]                amo_op_q;
  logic [3:0]                amo_size_q;
  logic [XLEN-1:0]           amo_data2_q;
  logic [BEAT_OFF_W-1:0]     amo_off_q;
  logic [MEM_DATA_WIDTH-1:0] rsp_hold_q;
  logic                      rsp_hold_sel_q;
  logic                      rvalid_q;

  // --------------------------------------------------------------------------
  // banks
  // --------------------------------------------------------------------------
  logic [SMEM_BANKS-1:0]     b_en, b_we;
  logic [SMEM_DEPTH_W-1:0]   b_addr  [0:SMEM_BANKS-1];
  logic [BANK_DATA_W-1:0]    b_wdata [0:SMEM_BANKS-1];
  logic [BANK_BE_W-1:0]      b_be    [0:SMEM_BANKS-1];
  logic [BANK_DATA_W-1:0]    b_rdata [0:SMEM_BANKS-1];

  // the request the banks see this cycle
  logic                      cur_valid, cur_write;
  logic [MEM_BEAT_BYTES-1:0] cur_be;
  logic [MEM_DATA_WIDTH-1:0] cur_wdata;

  // the beat the banks read in the previous cycle
  logic [MEM_DATA_WIDTH-1:0] beat_rdata;

  logic [63:0]               amo_old_win, amo_new_win;
  logic [63:0]               amo_res;
  logic [MEM_DATA_WIDTH-1:0] amo_new_beat;

  always_comb begin
    if (amo_phase_q) begin
      cur_valid = 1'b1;
      cur_write = 1'b1;
      cur_be    = amo_be_q;
      cur_wdata = amo_new_beat;
    end else begin
      cur_valid = req_valid && req_ready;
      cur_write = req_write && !req_amo;
      cur_be    = req_be;
      cur_wdata = req_wdata;
    end
  end

  always_comb begin
    for (int b = 0; b < SMEM_BANKS; b++) begin
      logic any_be;
      any_be     = 1'b0;
      b_addr[b]  = row_addr;
      b_wdata[b] = '0;
      b_be[b]    = '0;
      for (int p = 0; p < W_PER_BANK; p++) begin
        int w;
        w = b + p * SMEM_BANKS;
        b_wdata[b][p*32 +: 32] = cur_wdata[w*32 +: 32];
        b_be[b][p*4 +: 4]      = cur_be[w*4 +: 4];
        if (cur_be[w*4 +: 4] != '0) any_be = 1'b1;
      end
      b_en[b] = cur_valid && (any_be || !cur_write);
      b_we[b] = cur_write;
    end
  end

  always_comb begin
    for (int w = 0; w < WORDS_PER_BEAT; w++)
      beat_rdata[w*32 +: 32] = b_rdata[w % SMEM_BANKS][(w / SMEM_BANKS)*32 +: 32];
  end

  // the AMO window inside the beat; a 4-byte access may sit at the last word,
  // so the 64-bit window is only taken for an 8-byte access
  always_comb begin
    if (amo_size_q == 4'd8) begin
      amo_old_win = beat_rdata[amo_off_q*8 +: 64];
      amo_new_win = amo_wdata_q[amo_off_q*8 +: 64];
    end else begin
      amo_old_win = {32'b0, beat_rdata[amo_off_q*8 +: 32]};
      amo_new_win = {32'b0, amo_wdata_q[amo_off_q*8 +: 32]};
    end
    amo_res = amo_apply(amo_op_q, amo_old_win, amo_new_win, amo_data2_q,
                        (amo_size_q == 4'd8));
    amo_new_beat = amo_wdata_q;
    if (amo_size_q == 4'd8) amo_new_beat[amo_off_q*8 +: 64] = amo_res;
    else                    amo_new_beat[amo_off_q*8 +: 32] = amo_res[31:0];
  end

  genvar gi;
  generate
    for (gi = 0; gi < SMEM_BANKS; gi++) begin : g_bank
      gpu_sram_1rw #(
        .DATA_W (BANK_DATA_W),
        .DEPTH  (SMEM_DEPTH)
      ) u_bank (
        .clk    (clk),
        .rst_n  (rst_n),
        .en     (b_en[gi]),
        .we     (b_we[gi]),
        .addr   (b_addr[gi]),
        .be     (b_be[gi]),
        .wdata  (b_wdata[gi]),
        .rdata  (b_rdata[gi]),
        .rvalid ()
      );
    end
  endgenerate

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      amo_phase_q    <= 1'b0;
      amo_be_q       <= '0;
      amo_wdata_q    <= '0;
      amo_op_q       <= '0;
      amo_size_q     <= '0;
      amo_data2_q    <= '0;
      amo_off_q      <= '0;
      rsp_hold_q     <= '0;
      rsp_hold_sel_q <= 1'b0;
      rvalid_q       <= 1'b0;
    end else begin
      rvalid_q <= 1'b0;
      if (amo_phase_q) begin
        // second cycle of an AMO: the banks write the computed value back and
        // the response carries the old contents
        amo_phase_q    <= 1'b0;
        rsp_hold_q     <= beat_rdata;
        rsp_hold_sel_q <= 1'b1;
        rvalid_q       <= 1'b1;
      end else if (req_valid && req_ready) begin
        rsp_hold_sel_q <= 1'b0;
        if (req_amo) begin
          amo_phase_q <= 1'b1;
          amo_be_q    <= req_be;
          amo_wdata_q <= req_wdata;
          amo_op_q    <= req_amo_op;
          amo_size_q  <= req_size;
          amo_data2_q <= req_data2;
          amo_off_q   <= req_off;
        end else begin
          rvalid_q <= 1'b1;
        end
      end
    end
  end

  assign req_ready = !amo_phase_q;
  assign rsp_valid = rvalid_q;
  assign rsp_rdata = rsp_hold_sel_q ? rsp_hold_q : beat_rdata;

endmodule
