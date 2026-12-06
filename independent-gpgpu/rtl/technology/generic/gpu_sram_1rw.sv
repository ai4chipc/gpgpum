// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- single read/write port SRAM, technology-independent model.
//
// Contract (identical for every implementation in rtl/technology/*):
//   * synchronous read: rdata is valid one cycle after en && !we
//   * read-during-write to the same address returns the OLD contents
//   * byte write enables, active high
//   * no reset of the storage array (an SRAM macro has no reset); only the
//     rvalid output is reset
module gpu_sram_1rw #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              en,
  input  logic              we,
  input  logic [ADDR_W-1:0] addr,
  input  logic [BE_W-1:0]   be,
  input  logic [DATA_W-1:0] wdata,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rvalid <= 1'b0;
      rdata  <= '0;
    end else begin
      rvalid <= en & ~we;
      if (en) begin
        rdata <= mem[addr];
        if (we) begin
          for (int b = 0; b < BE_W; b++) begin
            if (be[b]) mem[addr][b*8 +: 8] <= wdata[b*8 +: 8];
          end
        end
      end
    end
  end

endmodule
