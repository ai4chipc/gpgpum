// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- one read port plus one independent write port SRAM.
//
// Contract:
//   * read port: rdata valid one cycle after ren
//   * write port: independent, byte enables, active high
//   * simultaneous read and write to the same address returns the OLD contents
//   * the storage array has no reset (SRAM macro behaviour)
module gpu_sram_1r1w #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  // read port
  input  logic              ren,
  input  logic [ADDR_W-1:0] raddr,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid,
  // write port
  input  logic              wen,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [BE_W-1:0]   wbe,
  input  logic [DATA_W-1:0] wdata
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rvalid <= 1'b0;
      rdata  <= '0;
    end else begin
      rvalid <= ren;
      if (ren) rdata <= mem[raddr];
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
