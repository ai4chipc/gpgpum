// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- two read ports plus one write port SRAM.
//
// This is the register-file building block: two reads and one write to the
// same bank in one cycle, which is what lets a two-operand instruction collect
// both operands in a single cycle regardless of register parity.
//
// Contract:
//   * rdata is valid one cycle after ren
//   * rdata holds its value while ren is low, so a stalled consumer can still
//     sample the result of the last read
//   * simultaneous read and write to the same address returns the OLD contents
//   * the storage array has no reset (SRAM macro behaviour)
module gpu_sram_2r1w #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  // read port 0
  input  logic              ren0,
  input  logic [ADDR_W-1:0] raddr0,
  output logic [DATA_W-1:0] rdata0,
  output logic              rvalid0,
  // read port 1
  input  logic              ren1,
  input  logic [ADDR_W-1:0] raddr1,
  output logic [DATA_W-1:0] rdata1,
  output logic              rvalid1,
  // write port
  input  logic              wen,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [BE_W-1:0]   wbe,
  input  logic [DATA_W-1:0] wdata
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rvalid0 <= 1'b0;
      rvalid1 <= 1'b0;
      rdata0  <= '0;
      rdata1  <= '0;
    end else begin
      rvalid0 <= ren0;
      rvalid1 <= ren1;
      if (ren0) rdata0 <= mem[raddr0];
      if (ren1) rdata1 <= mem[raddr1];
    end
  end

  always_ff @(posedge clk) begin
    if (wen) begin
      for (int b = 0; b < BE_W; b++) begin
        if (wbe[b]) mem[waddr][b*8 +: 8] <= wdata[b*8 +: 8];
      end
    end
  end

endmodule
