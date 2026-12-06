// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- two independent read/write ports.
//
// Contract:
//   * both ports may read or write in the same cycle
//   * write collision (both ports write the same address): port 0 wins and
//     port 1's write is dropped; collision is reported on wcollision
//   * read-during-write to the same address returns the OLD contents
module gpu_sram_2rw #(
  parameter int DATA_W = 64,
  parameter int DEPTH  = 1024,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1,
  parameter int BE_W   = (DATA_W > 8) ? DATA_W / 8 : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  // port 0
  input  logic              p0_en,
  input  logic              p0_we,
  input  logic [ADDR_W-1:0] p0_addr,
  input  logic [BE_W-1:0]   p0_be,
  input  logic [DATA_W-1:0] p0_wdata,
  output logic [DATA_W-1:0] p0_rdata,
  output logic              p0_rvalid,
  // port 1
  input  logic              p1_en,
  input  logic              p1_we,
  input  logic [ADDR_W-1:0] p1_addr,
  input  logic [BE_W-1:0]   p1_be,
  input  logic [DATA_W-1:0] p1_wdata,
  output logic [DATA_W-1:0] p1_rdata,
  output logic              p1_rvalid,
  // status
  output logic              wcollision
);

  logic [DATA_W-1:0] mem [0:DEPTH-1];

  assign wcollision = p0_en & p0_we & p1_en & p1_we & (p0_addr == p1_addr);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      p0_rvalid <= 1'b0;
      p1_rvalid <= 1'b0;
      p0_rdata  <= '0;
      p1_rdata  <= '0;
    end else begin
      p0_rvalid <= p0_en & ~p0_we;
      p1_rvalid <= p1_en & ~p1_we;
      if (p0_en) p0_rdata <= mem[p0_addr];
      if (p1_en) p1_rdata <= mem[p1_addr];
    end
  end

  always_ff @(posedge clk) begin
    if (p0_en && p0_we) begin
      for (int b = 0; b < BE_W; b++)
        if (p0_be[b]) mem[p0_addr][b*8 +: 8] <= p0_wdata[b*8 +: 8];
    end
    if (p1_en && p1_we && !(p0_en && p0_we && (p0_addr == p1_addr))) begin
      for (int b = 0; b < BE_W; b++)
        if (p1_be[b]) mem[p1_addr][b*8 +: 8] <= p1_wdata[b*8 +: 8];
    end
  end

endmodule
