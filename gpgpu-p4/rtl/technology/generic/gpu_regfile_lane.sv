// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- one lane of the register file.
//
// The array is organised as NUM_REGS banks of NUM_WARPS*SLICES rows, one bank
// per architectural register index.  A bank is a single 1RW array, which is
// what allows the whole file to be mapped onto 1RW SRAM macros: the operand
// reads of one instruction always use different register indices, so they land
// on different banks, and the single write port is held off for a cycle
// whenever its bank is being read.  gpu_regfile reports that condition through
// w_ready and the writeback arbiter stalls instead of dropping the write, so
// no access is ever lost.
//
// This replaces the earlier two-copy 2R1W organisation.  The old shape needed
// a macro with two read ports and one write port, which no open source PDK in
// the flow ships (see asic/macros/README.md); the banked shape needs only 1RW
// macros and stores each register exactly once, so it is also half the area.
//
// Read data is held in an explicit per-port register.  The array output is
// only forwarded in the cycle after a read, so the mapping does not depend on
// an SRAM macro holding its output while the chip enable is low -- a property
// that the shipped FakeRAM liberty does not specify.
module gpu_regfile_lane #(
  parameter int XLEN      = 64,
  parameter int NUM_WARPS = 4,
  parameter int SLICES    = 8,
  parameter int NUM_REGS  = 32,
  parameter bit IS_FP     = 1'b0,
  parameter int WARP_W    = (NUM_WARPS > 1) ? $clog2(NUM_WARPS) : 1,
  parameter int SLICE_W   = (SLICES > 1) ? $clog2(SLICES) : 1,
  parameter int REG_W     = (NUM_REGS > 1) ? $clog2(NUM_REGS) : 1,
  parameter int BANK_ROWS = NUM_WARPS * SLICES,
  parameter int ROW_W     = (BANK_ROWS > 1) ? $clog2(BANK_ROWS) : 1
) (
  input  logic                  clk,
  input  logic                  rst_n,

  input  logic [3:0]            rd_en,
  input  logic [4*WARP_W-1:0]   rd_warp,
  input  logic [4*SLICE_W-1:0]  rd_slice,
  input  logic [4*5-1:0]        rd_reg,
  output logic [4*XLEN-1:0]     rd_data,
  output logic [3:0]            rd_valid,

  input  logic                  w_en,
  input  logic [WARP_W-1:0]     w_warp,
  input  logic [SLICE_W-1:0]    w_slice,
  input  logic [4:0]            w_reg,
  input  logic [XLEN-1:0]       w_data
);

  // -------------------------------------------------------------------------
  // request decode
  // -------------------------------------------------------------------------
  logic [REG_W-1:0] r_bank [0:3];
  logic [ROW_W-1:0] r_row  [0:3];
  logic [3:0]       rx0;

  always_comb begin
    for (int p = 0; p < 4; p++) begin
      logic [4:0] r;
      r         = rd_reg[p*5 +: 5];
      r_bank[p] = r[REG_W-1:0];
      r_row[p]  = {rd_warp[p*WARP_W +: WARP_W], rd_slice[p*SLICE_W +: SLICE_W]};
      // Only force zero for an actual read of x0. When the port is idle the
      // request defaults to register 0, and masking on that would wipe the
      // read data the array is still holding while a functional unit stalls
      // the packet handshake.
      rx0[p]    = (!IS_FP) && rd_en[p] && (r == 5'd0);
    end
  end

  logic             w_is_x0;
  logic [REG_W-1:0] w_bank;
  logic [ROW_W-1:0] w_row;
  assign w_is_x0 = (!IS_FP) && (w_reg == 5'd0);
  assign w_bank  = w_reg[REG_W-1:0];
  assign w_row   = {w_warp, w_slice};

  // -------------------------------------------------------------------------
  // bank access
  //
  // A read request always wins the bank.  gpu_regfile guarantees through
  // w_ready that a write is never presented in a cycle in which a read port
  // is reading the same bank, so the write is not actually dropped here; the
  // ordering only keeps the read correct if that guarantee were ever broken.
  // -------------------------------------------------------------------------
  logic [NUM_REGS-1:0] bank_ce, bank_we;
  logic [ROW_W-1:0]    bank_addr [0:NUM_REGS-1];
  logic [XLEN-1:0]     bank_rdata [0:NUM_REGS-1];

  always_comb begin
    for (int b = 0; b < NUM_REGS; b++) begin
      bank_ce[b]   = 1'b0;
      bank_we[b]   = 1'b0;
      bank_addr[b] = w_row;
    end
    for (int p = 0; p < 4; p++) begin
      if (rd_en[p]) begin
        bank_ce[int'(r_bank[p])]   = 1'b1;
        bank_addr[int'(r_bank[p])] = r_row[p];
      end
    end
    if (w_en && !w_is_x0 && !bank_ce[int'(w_bank)]) begin
      bank_ce[int'(w_bank)]   = 1'b1;
      bank_we[int'(w_bank)]   = 1'b1;
      bank_addr[int'(w_bank)] = w_row;
    end
  end

  genvar gb;
  generate
    for (gb = 0; gb < NUM_REGS; gb++) begin : g_bank
      gpu_sram_1rw #(
        .DATA_W (XLEN),
        .DEPTH  (BANK_ROWS)
      ) u_bank (
        .clk    (clk),
        .rst_n  (rst_n),
        .en     (bank_ce[gb]),
        .we     (bank_we[gb]),
        .addr   (bank_addr[gb]),
        .be     ({XLEN/8{1'b1}}),
        .wdata  (w_data),
        .rdata  (bank_rdata[gb]),
        .rvalid ()
      );
    end
  endgenerate

  // -------------------------------------------------------------------------
  // read data path
  //
  // The bank output is only valid in the cycle after the read request, so the
  // bank select is registered alongside the enable.  hold_q keeps the value of
  // the last read for as long as the port stays idle, which is what lets the
  // operand collector capture operands late when a functional unit stalls the
  // packet handshake.
  // -------------------------------------------------------------------------
  logic [3:0]       ren_q, rx0_q;
  logic [REG_W-1:0] bank_q [0:3];
  logic [XLEN-1:0]  hold_q [0:3];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      ren_q <= '0;
      rx0_q <= '0;
      for (int p = 0; p < 4; p++) begin
        bank_q[p] <= '0;
        hold_q[p] <= '0;
      end
    end else begin
      ren_q <= rd_en;
      rx0_q <= rx0;
      for (int p = 0; p < 4; p++) begin
        bank_q[p] <= r_bank[p];
        if (ren_q[p]) hold_q[p] <= bank_rdata[int'(bank_q[p])];
      end
    end
  end

  always_comb begin
    for (int p = 0; p < 4; p++) begin
      rd_data[p*XLEN +: XLEN] = rx0_q[p] ? '0
                               : (ren_q[p] ? bank_rdata[int'(bank_q[p])] : hold_q[p]);
    end
    rd_valid = ren_q;
  end

endmodule
