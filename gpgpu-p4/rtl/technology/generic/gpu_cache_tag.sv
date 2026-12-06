// Copyright (c) 2026 Independent GPGPU Project
// Original RTL -- cache tag array wrapper.
//
// Tags and valid bits live in the same array: the low bits of each entry hold
// the valid / dirty state, the upper bits the tag. The array has no reset (an
// SRAM macro cannot be reset in one cycle); the cache clears valid bits with a
// hardware reset walk instead, which is why VALID_RESET_WALK is exposed.
module gpu_cache_tag #(
  parameter int TAG_W  = 20,
  parameter int STATE_W = 2,
  parameter int DEPTH  = 256,
  parameter int ADDR_W = (DEPTH > 1) ? $clog2(DEPTH) : 1
) (
  input  logic                clk,
  input  logic                rst_n,
  input  logic                ren,
  input  logic [ADDR_W-1:0]   raddr,
  output logic [TAG_W+STATE_W-1:0] rdata,
  output logic                rvalid,
  input  logic                wen,
  input  logic [ADDR_W-1:0]   waddr,
  input  logic [TAG_W+STATE_W-1:0] wdata
);

  gpu_sram_1r1w #(
    .DATA_W (TAG_W + STATE_W),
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
    .wbe    ({(TAG_W+STATE_W)/8{1'b1}}),
    .wdata  (wdata)
  );

endmodule
