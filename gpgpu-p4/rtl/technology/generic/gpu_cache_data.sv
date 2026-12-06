// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- cache data array wrapper.
//
// A cache data array is a wide 1R1W SRAM addressed by {set, way} with a byte
// enable per byte. It is deliberately separate from the tag array so that the
// two can be mapped to different SRAM macros (different aspect ratios).
module gpu_cache_data #(
  parameter int DATA_W = 512,
  parameter int DEPTH  = 256,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              ren,
  input  logic [ADDR_W-1:0] raddr,
  output logic [DATA_W-1:0] rdata,
  output logic              rvalid,
  input  logic              wen,
  input  logic [ADDR_W-1:0] waddr,
  input  logic [DATA_W/8-1:0] wbe,
  input  logic [DATA_W-1:0] wdata
);

  gpu_sram_1r1w #(
    .DATA_W (DATA_W),
    .DEPTH  (DEPTH)
  ) u_sram (
    .clk    (clk),
    .rst_n  (rst_n),
    .ren    (ren),
    .raddr  (raddr),
    .rdata  (rdata),
    .rvalid (rvalid),
    .wen    (wen),
    .waddr  (waddr),
    .wbe    (wbe),
    .wdata  (wdata)
  );

endmodule
